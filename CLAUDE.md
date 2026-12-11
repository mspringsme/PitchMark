# PitchMark

Two iOS apps in one Xcode project: **PitchMark** (the tracker the coach uses) and
**Pitchmark Display** (a second device that shows the called pitch to the player).
They share a Firebase project and most of the model layer.

## Building

Schemes are `PitchMark` and `Pitchmark Display` — note the lowercase `m` in the
Display scheme name, which does not match the `PitchMarkDisplay/` folder or the
`Pitchmark-Display-Info.plist` file. All three spellings are load-bearing; don't
"fix" them.

Command-line builds need code signing off, because signing the CocoaPods resource
bundles fails in a non-interactive shell (keychain access, not a code problem):

```
xcodebuild -scheme PitchMark -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO build
```

Build both schemes after changing anything under `PitchMark/` — most of those
files are compiled into the Display target too (see below).

### Adding a shared file to the Display target

`PitchMark/` is a `PBXFileSystemSynchronizedRootGroup`, so new files land in the
PitchMark target automatically. They do **not** reach the Display target
automatically. `membershipExceptions` in `project.pbxproj` means "differs from
this target's default", which inverts depending on the target:

- Exceptions listed for the **PitchMark** target are *excluded* (currently just
  `Info.plist`).
- Exceptions listed for the **Pitchmark Display** target are *included*.

So a new shared file must be added by hand to the Display target's
`membershipExceptions` list, or Display fails to compile with "cannot find X in
scope". This is what `AtBatCount.swift` needed.

Conversely, a file that exists in both folders and is *also* listed there will
produce a duplicate-declaration error. This bit us once on `LearnPitchMarkView.swift`
during a merge — the resolution is to leave it out of the exception list.

## Verification constraints

**There are test targets now (2026-10-31) - see TESTING.md for the exact
commands and what's covered.** `PitchMarkTests` (unit, hosted in the app),
`PitchMarkUITests` (XCUITest, launches the demo game with `-UITestDemo`),
`PitchmarkDisplayTests`, and `rules-tests/` (Firestore emulator, needs
JDK 21+). The user's testing policy applies to every feature: tests before
"done", rules tests before any rules deploy, list the rules being tested
and get approval before writing tests, and break high-risk logic on
purpose to prove a test catches it.

- Logic buried in a view gets moved to a plain type so it can be unit
  tested (`GameProgress`, `PlayDraft`, `StatsEventFilter` are examples).
- New test files in a test folder join their target automatically (the
  folders are file-system-synchronized).
- Still manual: real two-device live sessions, real-device performance,
  and visual/feel checks. Ask the user for those; don't claim them.
- Screenshots of the running simulator do work and are worth taking for
  layout changes.

## The count (balls/strikes)

`AtBatCount.swift` is the single source of truth. Before it, five places computed
the count independently and disagreed — the main screen, the pitch result sheet's
live preview, the sheet's save path, scout mode, and the progress-adjustment path.
Symptoms were counts that changed depending on which screen you used.

Two rules that are easy to violate by accident:

1. **`PitchEvent.applyCount` is the only writer** of `atBatBalls`, `atBatStrikes`,
   and `atBatCount`. Never set those fields directly; the numeric pair and the
   display label must not be able to disagree.
2. **`atBatCount` is display-only and is never parsed back into a count.** On a
   terminal pitch it holds text like `"Ball 4"` or `"Strikeout"`, not `"3-2"`.
   The review step (`buildSavedPlayReviewedEvent`) goes through
   `applyCount` too (`PitchEventEdit.stampReviewedCount`); it used to write
   `"b-s"` by hand and turned every walk/strikeout label into `"0-0"`.
3. **A hand change to the count on the tracker wins for that batter's
   next pitch (2026-11-28)** - `CountCorrection` (CountDraft.swift), set by
   the ball/strike bindings, applies only while that batter has no newer
   saved pitch; otherwise the saved pitch still beats the live count. Each
   pitch now stores the count it was thrown at (`countBeforeBalls/Strikes`,
   stamped by `applyCount(..., before:)`), which the replay reads first.
4. **The result sheet shows the count reached (2026-11-28)**
   (`CountDraft.shown`): a walk/strikeout/hit keeps the count it was
   thrown at on the circles ("3-1 · Ball 4"), the review sheet opens on it
   (`ReviewCount.initial`), the saved pitch still stores 0-0. Closing
   unsaved puts the main screen's count back, only if it still shows the
   sheet's own preview (`CountDraft.restoreOnClose`). Refresh clears the
   picks, never the count. A Ball spot starts with Ball on
   (`PitchResultToggle.startsAsBall`; a field tap turns it off), and
   Swinging / Looking / Ball never lock each other out.
5. **Editing a saved pitch counts from the pitch before it**
   (`PitchEventEdit.countBefore`, passed as `countSeedOverride`), not the
   batter's latest pitch, and only an edit of the game's latest pitch moves
   the tracker's count. Later pitches keep their labels (user's choice).

In `PitchResultsSheetView`, the count is *derived* (`countSeed` + current
selection) rather than stored. The `.onChange(of: resolvedCount)` publisher is
gated on `isPresented` — without that guard, `resetSelections()` during sheet
teardown publishes the stale pre-pitch seed over the count that was just saved.
That regression is subtle and reproduced as a sequence like `["1-0","0-1","1-0"]`
with the main screen stuck at `0-0`.

## Stats

One rule per number, shared by every screen (batch 6, 2026-11-01):
whether a pitch ended an at-bat is `PitchEvent.atBatEnd`
(`AtBatCountRules.endOfAtBat`) for pitcher *and* hitter stats - don't
count strikeouts or walks by their K/ꓘ/Walk label alone, older pitches
carry none. Percentages go through `statPercent` (rounded, user's
choice). Strike/ball is `inferredPitchResultType`; hit-by-pitch is a ball.

**2026-11-28 omissions fixed (`AllStatsTests` is the whole-game check -
run it after any stats change):** pitching numbers carry HBP and
strikeouts (`PitchStatsSnapshot.hitByPitchCount/strikeoutCount`, same
`atBatEnd` rule) and every pitching sheet shows them; the game summary's
Walks/Hits come from the pitches, never the scoreboard counters; the team
batting sheet reads running from the team's own games
(`RunnerEventStore.loadForGames`) and credits each play to the team
batting on that game's latest pitch before it
(`TeamBatting.teamRunnerEvents`) - it used to read only linked players'
/hitters copies, so jersey-only runners never counted.

## Firestore: things that will hang or clobber

**Never call `Firestore.terminate()` or `clearPersistence()`.** They block the
calling thread inside `FirestoreClient::Dispose`, and the C++ SDK reschedules
disposal onto the main queue regardless of which queue you call from — so moving
the call to a background queue does not help. This deadlocked the "Deleting
Account…" screen permanently; two thread dumps were needed to prove it. If
account-deletion cleanup ever needs re-doing, tear down listeners instead.

**Live progress uses `progressRevision`, a monotonic counter**, not a timestamp.
Comparing a Firestore `serverTimestamp` against a local `Date()` compares two
different clocks and lets a stale snapshot overwrite newer local state. Snapshots
are applied only when `remoteRevision > progressRevision`; the old timestamp
comparison is kept solely as a fallback for documents written before the counter
existed.

**`progressRevision` is server-assigned only — never increment it locally, and
never persist it across live rooms.** The number is minted inside
`commitLiveProgress`'s transaction, so a locally-invented counter compared
against it is comparing two different number spaces. The local guess runs ahead
in three ordinary ways: recording one pitch calls `markLocalProgressChange()`
three or four times in a single run-loop turn but those coalesce into **one**
publish (+N local, +1 server); any progress change made with no live room open
has no server counterpart at all; and a freshly created room has no
`progressRevision` field, so its first commit lands at 1 no matter how high the
old room got. Once local runs ahead, `remoteRevision > progressRevision` rejects
the partner's next N snapshots outright — ball/strike circles that fail to fill
in or fail to clear on the owner's device after a partner records a pitch.
Protecting a local change that hasn't reached the room yet is
`hasUnpublishedLocalProgress`'s job (a token pair, with a 5s grace window so a
publish that never reports back can't deafen the device permanently); it stays
out of the revision comparison. `progressRevision` resets when
`startListeningToLiveGame` sees a different `liveId`, and `LocalProgressSnapshot`
still writes the field but no longer restores it.

**Every live progress write must go through `markLocalProgressChange()`**, which
is what triggers the publish that earns a new revision. A write that lands in
`/liveGames` carrying no new
revision is ignored by the other device and then overwritten by the next write
that *does* carry one — so the change appears to stick and then silently reverts.
`updateCount`, `updateOuts` and `commitLiveProgressChange` are the three entry
points; nothing else should write balls/strikes/outs/inning/hits/walks/us/them.
`commitLiveProgressChange` defers the call precisely so it still runs on the
participant's early return.

**Never put an event's copies in one `WriteBatch`.** A pitch lives in up to three
places — `/liveGames/{id}/pitchEvents`, `users/{owner}/games/{gid}/pitchEvents`
and `/pitchers/{pid}/pitchEvents` — governed by three different rules. A
participant has *create-only* access to the owner's copy and cannot touch the
pitcher's. Batches are atomic, so one denial rejected the whole commit and the
edit/delete/undo landed nowhere, while the optimistic UI had already shown it as
applied. Use the `updateEventCopies` / `overwriteEventCopies` /
`deleteEventCopies` helpers in `CalledPitchRecord.swift`.

**The owner's device is the only bridge to the permanent record.** The live
pitchEvents listener mirrors `/liveGames` into the owner's game *and* the
pitcher's career collection, and it keys off `documentChanges` so `.modified`
and `.removed` propagate too — not just `.added`. Reverting that to "mirror each
id once" silently freezes the owner's copy at each event's first-written state.

`mirroredLivePitchEventIds` must be cleared in **`startListeningToLivePitchEvents`**,
not just in `startListeningToLiveGame` — that function restarts independently from
several call sites, a fresh listener replays the collection as `.added`, and a
surviving seen-set would skip exactly the edits made while it was detached.
Re-mirroring an unchanged event is an idempotent `setData`; losing an edit is not.

A `.removed` also has to be pruned from `seededGamePitchEventsForLive`, or
`mergeLiveAndSeededEvents` re-adds the deleted pitch from the stale seed array
and the card reappears on the next snapshot.

**A change to a saved pitch reaches the career records directly
(2026-11-01).** Edits, deletes, undo, pitcher moves and batter changes
plan their writes with `EventCopyTargets` / `EventCopyPlan`
(EventCopies.swift), which include `pitchers/{pid}/pitchEvents` and
`hitters/{hid}/pitchEvents`. Career stats read those, and the owner's
mirror only carries changes while a live room is open - so before this an
edit made after the game never reached them, and a pitch moved to another
pitcher vanished from both. An edit starts from the saved pitch and takes
only what the sheet answers (`PitchEventEdit.applying`); rebuilding it
field by field is how tracking mode, catcher's estimate, hitter link,
author, count and markers were lost.

**Knowing a document's id is never a credential (2026-10-31).** Joining a
live room (`participants/{uid}`) and joining a team (`members/{uid}`)
each require the write to name a code or invite the rules can check:
`joinCode`/`inviteToken` (or `displayInviteToken`) for this room,
unexpired; a team invite for this team that you redeemed, granting the
roles you write. (Pitcher invites were removed with pitcher sharing.) Invites are burned first, then
named. A partner's credential is remembered per room
(`LiveJoinCredential`) and in the joined-session bookmark, because
presence is deleted and recreated in ordinary use. App Store builds from
before this don't send it - **the rules can't be deployed until the new
build is out**, or partners on old builds can't join.

**Never put join codes or invite tokens on `/liveGames/{liveId}`.** That document
is readable by display participants and display-only sessions, which are meant to
render a called pitch and nothing else — a credential there lets a display device
rejoin as a full participant with write access to pitch events. They live in
`users/{uid}/liveSessions/{liveId}`, which is owner-only.

## Fielding stats (2026-11-03)

- **Each game pitch carries a copy of the defense** (`PitchEvent.defense`,
  stamped in `persistPitchEvent` from the pitching team's lineup cells and
  `Game.fieldPositionByBatterId`) plus `fieldingTeamId`. Credit goes to
  whoever held the position on *that* pitch - never read the game's
  current positions for stats, they change mid-game.
- Who fielded is `fieldingOuts` (one entry per out, fielders in order,
  last = putout) and `errorPositions`, answered on the result sheet's
  Fielded by row (`FieldedByView`). A strikeout is the catcher's putout
  and is never asked. Rules: `FieldingPlay` (shared with Display) and
  `FieldingLedger` (FieldingStats.swift, PitchMark only).
- Every rebuild of a pitch keeps them through
  `FieldingPlay.consistentOuts/consistentErrors` (review step, edit,
  save). The edit sheet starts from the saved fielders and its saved play.
- **Picking FC on the bases diamond puts the lead forced runner out**
  (`PlayDraft.fieldersChoiceRunner` / `batterCreditChanged`), unless a
  runner is already out; leaving FC puts them back. That out is what the
  Fielded by row asks about (6-4). One fielder = unassisted (6U / F8).
- The player sheet is "Player Stats" with Hitting and Fielding headers;
  every fielding table shows `FieldingStatsKey`. Its buttons say
  "Hitting & Fielding (Stats)" on Home and the roster, "Hit & Field" in
  the gear sheet's batter rows (the long label overflows that row).
- **RBI and R (2026-11-05)** come from each pitch's saved play
  (`HittingStatLine.runsBattedIn(for:)`). No RBI on ROE, on a play with
  2+ outs, or for a run tagged E/WP/PB; runner moves on a hit carry no
  reason, so a run an error helped still counts. R as a runner reads the
  game pitches' `basesBefore[from].hitterId` - hand-added runners credit
  nobody. Only a HR counts on a pitch saved before plays existed.
- Stats read the **owner's game pitchEvents** (fielding is on the other
  team's pitches, not in `/hitters`), so another coach's games don't
  count. No rules change was needed.

## Result sheet field (2026-11-04)

**There is one field.** The hit-location field (`FieldOverlayView`) is
never swapped out; the batter, runners, bags, credit chips and prompt are
`BasesFieldLayer`, drawn over it through its `overlay` hook at the bag
positions measured on FieldImage2 (`BasesFieldLayer.normalizedPoint`).
User's call - the separate diamond hid the hit marker, and a tap meant
for the field landed on a bag and made an Out batter safe. `fieldStage`
now only says whether the bags/prompt are live; with Out selected a bag
tap never places the batter.
The batter is always drawn (`batterToken`): dark, in their box at home
with "AT BAT" until placed, red "OUT" when out; runners are white. Runner
tokens take taps only once the batter's result is known, and the picked
runner lives in the sheet (`selectedRunnerBase`) so Refresh clears it.

## Team batting and the gear sheet (2026-11-05)

- **Team Batting Stats** (roster screen, beside Team Fielding) is
  `TeamBattingStatsView` / `TeamBatting` (TeamBattingStats.swift). It reads
  the team's games, not /hitters: the batting team is whoever wasn't
  `fieldingTeamId`; a pitch without one counts only for a linked roster
  batter. The Team row includes jersey-only batters and every run scored.
- **The lineup gear sheet never changes the game's batter.** Its
  highlight is its own (`viewedBatterId`, starting on the game's
  batter); notes, pitch cards, Order arrows and the action row follow it.
  User's call - looking at a player isn't picking them to bat. Don't wire
  a sheet tap back to `syncSelectedBatterFromDetail`.

## Home calendar, number-only players, result sheet (2026-11-05)

- **A number-only player is saved with the name "#12"** - no flag
  (`NumberOnlyName`, Utilities.swift). Every screen already reads it, and
  avatars show the whole number (`NumberOnlyName.avatarText`). The roster
  add form, Player Details and the in-game quick add all have the toggle.
  Changing a number-only player's jersey renames them to the new number,
  through the normal rename path.
- Home's Games header has a calendar button (`GamesCalendarView`); a game
  tapped there opens like its row.
- **The Safe/Out + Save Result row is sticky** (`StickyActionBar`): it
  stays in place until it reaches the top of whatever scrolls, then stays
  there while the field scrolls under it. The tracker wraps the card and
  the sheet in an *outer* ScrollView, so a pinned LazyVStack header inside
  the sheet never pins - the bar measures the divider above it in both
  named coordinate spaces (`outerScrollSpace`, set on the tracker's two
  wrappers, and `ownScrollSpace`) and offsets itself. A bottom
  `.safeAreaInset` was tried first and landed under the field.
  The catcher's pop-up button is "Skip".
- **The card's result box says each thing once** (`outcomeSummaryLines`):
  the play line is `BaseRunnerRules.cardSummary` ("2B", "1B + E · Safe at
  2nd · 1 run"), the stored outcome isn't repeated under it, and ball type
  + region share one line ("Line · Deep Right", "Hit" dropped on a hit).
  The box is ~3 lines tall; the spray chart reads these lines for color
  ("safe"/"1b".../"out"), so keep those words in them.
- **The review sheet's Save opens where Save Result was** (user's call:
  two quick taps in one spot). Save Result's global frame rides in the
  review draft (`saveAnchor`); `ReviewSaveLayout` puts Back + Save at
  that height, the title/count above only if they fit, the rest
  scrolling below. Track Game's Save Event passes no anchor, so its
  review keeps Back/Save at the bottom.
- **Home's Players + is `HomeAddPlayerSheet`**: team (teams you created,
  or No team = a bare player record), number only, name, jersey,
  positions, batting side. The old name-only sheet is Edit only.

## Scan Opponent Lineup (2026-11-06)

- **Home only, three places:** the new-game card (once an opponent team
  is picked; the reviewed lineup waits and is written when Save creates
  the game), an own game's ⋯ menu, and a joined live game's ⋯ menu (a
  partner). Rules: `LineupScan.swift` (parser, roster match, plan,
  route); reading: `LineupScanReader` (Vision, on device, image never
  saved); UI: `LineupScanSheet`; writes: `OpponentPartnerAccess.swift`.
- **Where it's written (`LineupScanRoute`):** no live room = the saved
  game, in one transaction, after quietly closing the game if it's open
  in the tracker (the tracker only reloads its lineup when empty, so it
  would save its older one back). An open room = the room, and the
  coach's phone also writes the saved game with the same spot ids.
- **Partners get the room's opponent roster** (rules: OPPONENT ACCESS FOR
  LIVE PARTNERS). The claim is `teams/{teamId}/partnerAccess/{uid}`
  naming the room; the rules re-check room open, partner in it, team
  still `awayTeamId` on every use. Read, add, edit name/jersey/positions/
  batting side; never archive or delete. The game's own team is
  **read-only** for partners (H1-H4, 2026-11-07) - claimed with
  `canEdit: false`, which never records a grant.
  A partner's new opponent player's Pitcher/Hitter/Player records are
  **the coach's** (`createdViaLiveId`), or the coach's phone couldn't
  save that batter's pitches (hitters are ownerUid-only). A partner
  rename names the row (`renamedVia`). Both live in
  `addTeamPlayerCreatingNewPlayer` / `PlayerDetailsSheet` behind
  `OpponentPartnerAccess.shared.grant(for:)` - don't add a third path
  that skips it. Partners never run `backfillRosterLinks`.
- **Real screenshots are mostly not lineup** (box scores: tabs, team
  names, stat columns, TB:/SB: footers). The parser marks
  `likelyBatter`; the review starts with only those kept and puts the
  rest under "Other text found" (`LineupReviewList`). Numbers right of a
  name are stat columns. The GameChanger fixture test is the check -
  run it after any parser change.
- **A partner loads the owner's game itself** (`loadGameForPartner`,
  once per room, off the room's `ownerGameId`): Home's rejoin and other
  join paths pass no game id, and without the Game a partner has no team
  ids - no rosters, no opponent claim, an empty gear sheet. The lineup
  cells stay the room's. Field positions ride the room too
  (`fieldPositionByBatterId`, whole map); a partner has every control
  except calling pitches.
- **Leaving a live game (2026-11-07):** the tracker's top menus have
  End Live Session… (coach's Key menu, opens the old dialog) and
  Disconnect (partner's mode menu); Home's ⋯ menus have the same
  (`HomeLiveLeave`, confirmed by `homeLiveLeaveDialog` at Home's root).
  Home's End looks the room up (`findOpenLiveRoom`) and only sets
  `status: "ended"` - every phone, the coach's own tracker included,
  acts on that. Home's Disconnect posts `activeGameShouldClose` only
  with a game id; without one it would close whatever game is open.
- **Lineup links ride the room** (`hitterIdByBatterId` on
  `/liveGames`, one dotted field per spot). `persistHitterLinks`
  publishes them; the coach's phone merges them in `applyRoomLineup`
  and saves links and the room's lineup to the game - only for
  server-confirmed snapshots. Before this a partner's Bench / Put In Game
  never reached the saved game.

## Tracker naming and memory (2026-11-02)

- **Coach/Scout are shown as "Call Pitches" / "Track Game"** and live in
  the Key menu (the assistant gets a mode menu of its own). The stored
  `TrackingMode` raw values stay `coach`/`scout` - every saved pitch
  carries them.
- **The tracker's top is two cards (2026-11-03)**, built in
  `pitchSelectionStrip`: who's pitching and what's thrown (Key menu - or
  the assistant's mode menu - and pitch chips). There is no separate top
  bar any more. The pitching card hugs its contents; the Key card gets
  the rest.
- **The pitching card (2026-12-07) became the left column (2026-12-08)** -
  see "Game screen layout". **Switch** runs the old chips'
  `handleSelectAwaySide/HomeSide`, so a side with no team still asks for
  one. UI tests switch sides with `app.setPitchingSide("home"/"away")`
  (PitchingSide.swift), which reads `pitching.side`'s value.
- **The lineup sheet's per-team Position / Order row is tight on
  purpose** (32 pt buttons, 4 pt gaps, DP/Flex drops to ⓘ when narrow):
  two sit side by side and must fit an iPhone SE. Nothing else goes in
  that row - the Guide's ? is once at the top beside Select
  (`LineupFitUITests`, L1).
- **Gear sheet: Order arrows and field positions (2026-11-03).** Drag
  to reorder is gone; the Order arrows move the selected batter within
  their team. Each row's position button sets this game's position
  (`Game.fieldPositionByBatterId`, plain strings because the sheet is in
  the Display target; one per position per team, `LineupFieldPositions`).
  The field icon beside Order opens `FieldPositionsView`, which sets the
  same map through the same `assign` - don't give it a separate store.
- **Leaving a game remembers who was pitching and who was up, per side**
  (`TrackerSelectionMemory`, device-local). A partner in a live room
  follows the owner's room instead.
- **A player's name on Home is their oldest roster row's**
  (`PlayerProfile.name`), the same one the Edit sheet changes; a rename
  reaches every record the Player doc links (`PlayerLinks.renameTargets`).
  Picking the alphabetically-first Pitcher made Juju show as her old
  record's "Jug".

- **The tracker's `.onAppear` fires on every return to the Game tab**,
  not once - the boot flow (`handleInitialAppear`) runs only on the first
  (`LaunchHomeGate.claimFirstAppear`). Rerunning it re-applied the
  15-minute "start on Home" rule mid-session and bounced every trip back
  to the game straight to Home.

## Primary-device session (two devices, one account)

`users/{uid}/meta/activeSession` holds `deviceId` — whoever's id is there owns
primary. Three rules, each learned from the same multi-device bug report:

- **`ensurePrimarySessionOrPrompt` is asynchronous.** It is a Firestore read.
  Callers must use its completion, never test `showSessionConflictAlert` on the
  next line — that can't be true yet. Both the boot flow
  (`continueBootAfterSessionCheck`) and the scene-`.active` resume now hang off
  that completion. Getting this wrong let the boot sheets present first and the
  "Account In Use" blocker arrive underneath them.
- **Only `claimPrimarySession` may write `deviceId`.** `updateActiveSessionLiveId`
  used to stamp its own id in alongside `liveId`, which silently re-claimed
  primary as a side effect of publishing a live room — two devices then traded
  primary back and forth forever, each bouncing the other to Home.
- **The blocker is a root `.overlay`, so any sheet renders above it.**
  `requestGameConfirmation` bails while `showSessionConflictAlert` is set;
  anything else that presents a sheet needs the same guard, or it hides the only
  control that can resolve the conflict.

Concurrent callers of the check are queued (`pendingPrimarySessionChecks`), not
dropped — at launch `.onAppear` and the `isSignedIn`/`uid` `onChange` handlers
all fire within a frame, and dropping them would strand the boot flow.

## Live session lifetime

A room, its join code and its invite token all carry a 4h `expiresAt`
(`LiveGameService.sessionLifetime`). Past that mark the participant's listener
stops treating the room as active and called pitches silently stop arriving, so
the owner renews all three once inside `renewalWindow` (45 min), driven off the
live snapshot already in hand rather than a polling read. Renewing the *code*
matters as much as the room: `cleanupExpiredJoinArtifacts` deletes expired code
documents and `isActiveParticipantForThisGame` requires one to exist.

`endLiveSession` is the only writer of `status: "ended"`, and the participant's
live listener is what acts on it. The "End Live Session" button deliberately does
**not** clear `didAutoCreateLiveSessionForGameId` — clearing it let
`ensureAutoLiveSessionIfNeeded` spin up a new room on the very next called pitch,
silently undoing a destructive action. Re-inviting has its own path:
`CodeShareSheet`'s Generate button calls `createLiveGameAndJoinCode` directly.

**Top / bottom of the inning syncs (2026-12-09)** -
`ScoreboardValues.inningBottom`: in the room's progress (`inningBottom`),
on the game (`Game.inningBottom`, optional - older games are the top) and
in `LocalProgressSnapshot`. An older build's snapshot carries none and
keeps ours. Set only through `inningBottomBinding` (which calls
`markLocalProgressChange`). The inning circles: a new inning's circle =
its top (top half filled), the current one's circle toggles bottom (bottom
half filled) / top (`InningHalfTap`); only innings already played are
filled all the way. Changing halves never switches the pitching side.

**`outs` syncs through the live room only.** `Game` has no `outs` column and one
was not added — outs are inning-scoped. But because `outs` rides in the published
progress snapshot it must also stay in `LocalProgressSnapshot`, or a relaunched
device restores its old revision, skips the room snapshot as not-newer, keeps
outs at 0, and republishes that 0 over the other device's real count.

## Archive, never delete

Games, teams and players are never deleted from the app - stat history is the
product. Each has an archive instead:

- **Game:** `Game.archivedAt` on the owner's game. Archiving asks whether the
  game still counts in *this viewer's* stats (both teams, that game only);
  the answer lives in `users/{uid}/meta/statsPreferences` and stays
  changeable. Every stats screen goes through `AuthManager.gameCountsInStats`.
- **Team / player:** per user, in `users/{uid}/meta/archive` (`teamIds`,
  `pitcherIds` - players are keyed by Pitcher id). Hide-only; never touches
  stats. Per user because teams are shared between coaches.
- **Roster row:** `TeamPlayer.archivedAt` - team-level, creator-only, shown
  under the roster's Show Removed with Restore.

Real deletes remain only for account deletion (server-side), individual pitch
events (undo/corrections), a bare jersey number in a lineup, and Merge
Duplicates' cleanup of rows/records it has folded into another profile.
`firestore.rules` denies deleting a team document outright.

**Nothing on the open game's teams can be archived.** While a game is open in
the tracker, `OpenGameLock` (SettingsView.swift) refuses player archive,
roster Remove and Archive Team for either side's team, and offers Close Game.
Merge Duplicates (and Link when it combines profiles) is locked the same way,
because it removes the extra roster row (batch 7, user's choice).
Unarchive and Restore are never locked. Every new archive path needs the same
check.

**Merge cleanup deletes only on certainty (batch 7, 2026-11-01).** The
decisions live in `ProfileMerge` (ProfileMerge.swift); the AuthManager code
carries them out. Nothing is deleted if any team's roster read fails
(`loadTeamPlayersResult` - plain `loadTeamPlayers` turns a failure into
`[]`, which made that team's references invisible). A Hitter's history is
its pitches *and* its runner events (a pinch runner's steals). A `Player`
doc's `linkedPitcherIds`/`linkedHitterIds` move onto the kept player before
the doc is deleted, or it stays.

**A player archive hides them from games, so it must never be silent.**
Every archive confirms with the names `ArchiveScope` reads off the roster
rows - more than one name means kids share records. The team roster marks
archived players (swipe right to unarchive) and the lineup sheet names who
it left off the bench. Do not migrate the old device-local `hiddenPitcherIds`
into the account archive: it meant "hide from the pitcher picker", and
converting it (2026-10-26) silently pulled five kids out of a roster's games.

## Dialogs

Use `appConfirmationDialog` (in `SupportExtensions.swift`), not SwiftUI's
`.alert()`. `dynamicTypeSize()` has **no effect** on `.alert()` because it is
backed by `UIAlertController`, so alerts get horizontally squeezed at large
accessibility text sizes. There are ~24 call sites; keep new ones consistent.

**Attach it at the root of the sheet or screen, never to a small subview.**
SwiftUI clips an overlay's hit-testing to its parent's frame, so a dialog
attached to a button row renders full-screen but only accepts taps inside that
row — every other tap falls through to whatever is underneath. The Sign Out
dialog had exactly this bug: confirming it opened the Delete Account sheet.

## Sheets (2026-11-20)

**Every sheet is `.appSheet(...)`, never `.sheet(`** (SupportExtensions.swift;
`SheetChromeTests` reads the source and fails on a plain `.sheet(`). Same
arguments as `.sheet`, plus `chrome:` -
- default `.closeButton`: drag handle, 14 pt top margin and a ✕ floating
  top-right (48 pt tap area - iOS draws partial-height sheets ~0.96 scale,
  which took 44 to 42). It's an overlay, not a row: a row pushed fixed-height
  sheets' content past the top edge.
- `.handle`: content with its own navigation bar (its Cancel/Done is the
  button) and the Pro paywall.
- `.none`: Apple's share sheet / pickers, and any `interactiveDismissDisabled`
  sheet - the review sheet's Save is placed at an exact screen height.
Full-screen covers aren't sheets and keep their own top bars.

## SwiftUI gotchas hit in this codebase

- **`Menu` loses scroll position.** Its contents are a transient `UIMenu`,
  regenerated whenever the parent re-renders — and the cards sheet re-renders
  constantly from Firestore listeners. The filter UI is a sheet-hosted `List`
  for this reason; `List` keeps its offset across body updates.
- **`.fixedSize(horizontal: true)` on the tracker's control buttons pushes
  content off-screen** by forcing full intrinsic width. Use
  `.frame(maxWidth:)` + `.layoutPriority(1)` instead.
- **The game screen no longer scrolls (2026-12-08)** - see "Game screen
  layout" below. (It used to sit in an unconditional `ScrollView`; gating
  that on height left iPhone 17 bleeding past the safe area.)
- **Launch crash in `swift_getTypeByMangledName` / `resolveOpaqueType` /
  `_findExtendedTypeContextDescriptor` / `buildDescriptorPath`.** Hit **eight
  times** across `undoButtonOverlay`, `resetButtonOverlay` and
  `batterSideOverlay` — all members of `PitchTrackerView` consumed deep inside
  `strikeZoneArea`.

  **What does not work** (five failed attempts, don't repeat them): wrapping
  the chain in `AnyView` once; declaring the member's type `AnyView` instead of
  `some View`; wrapping at the call site; erasing to `AnyView` after *every*
  modifier; pre-warming the member at the top of `body` with `_ = foo`. The
  decisive evidence against all of it: `batterSideOverlay` was **already**
  returning `AnyView`, already fully erased internally, and crashed anyway.

  **What works: make it a top-level `View` struct.** The runtime is not
  choking on chain length — it is walking the *enclosing type's* descriptor
  path, and the enclosing type is a 14,500-line view with a huge generic/opaque
  context that every `some View` member declared inside it inherits. A
  top-level struct's body is a small concrete type with none of
  `PitchTrackerView` in its mangled name. `StrikeZoneCard` — the card these
  five decorate — was always a struct, and never once crashed.

  The five strike-zone overlays are now `ZoneOpponentLabel`, `ZoneResetButton`,
  `ZoneUndoButton`, `ZoneGameStatsButtons` and `BatterSideOverlay`, declared at
  file scope. Keep new strike-zone decorations structs too, and don't move
  them back — but read the next entry before wiring one up.
- **Launch crash at `___chkstk_darwin`, naming a different function every
  build** (`strikeZoneArea`, then `confirmSheetBinding.getter`, …). This is
  stack *exhaustion* across the whole render path, **not** one oversized
  function — which is why "fixing" the named function only moves the crash to
  the next one. Do not chase the named frame.

  Measured on the arm64 device object (`otool -tV`, `sub sp, sp, #imm` in each
  prologue) rather than guessed:

  | | at HEAD | after a big feature session |
  |---|---|---|
  | `assignWithCopy value witness for PitchTrackerView` (≈ the struct's size) | 3136 B | 3232 B |
  | `PitchTrackerView.body.getter` frame | 2032 B | 2208 B |
  | functions emitting a stack probe | **0** | **0** |

  So: **no single frame in this file exceeds 4 KB in Debug or Release**, and
  `confirmSheetBinding.getter` — which one crash report named — is a *160-byte*
  frame. The cost is spread across a ~150-frame AttributeGraph chain, and every
  copy of the view costs ~3 KB because `PitchTrackerView` is a ~3 KB value.

  Useful commands for the next person:
  ```
  xcodebuild -scheme PitchMark -destination 'generic/platform=iOS' \
    -derivedDataPath DD CODE_SIGNING_ALLOWED=NO build
  xcrun otool -tV DD/.../arm64/PitchTrackerView.o | grep -E 'sub\s+sp, sp, #0x'
  ```

  **Confirmed 2026-10-21 by the exception type**, which is the one piece of
  evidence that settles it: `EXC_BAD_ACCESS (code=2, address=0x16b40bff8)` —
  code 2 is a protection failure and the address is in the stack region, i.e.
  the guard page. It is a stack overflow, and it is **intermittent** (same
  build sometimes launches, sometimes dies) because the app sits right at the
  limit. Ask for the exception type before theorising; a bare backtrace names
  a different innocent function every run.

  **The cause is the size of `PitchTrackerView` itself.** It declares **267
  `@State` properties** (273 property wrappers total), which is what makes the
  struct a ~3.2 KB value — and the crashing frame is always `outlined init
  with copy of PitchTrackerView`, i.e. that 3.2 KB being copied onto the stack
  again. The render path copies it many times over.

  Things that measurably do **not** help: AnyView erasure, pre-warming at the
  top of `body`, and moving `self`-capturing closures out of a parent's frame.
  The lever that does work is making `PitchTrackerView` smaller.

  **Step 1 done (2026-10-21):** 153 presentation-state properties (Bool flags,
  `String = ""` text entry, `String? = nil` ids) moved out of `@State` into
  `TrackerUIState`, an `ObservableObject`. Measured on the device object:

  | | before | after |
  |---|---|---|
  | struct size (`assignWithCopy` witness) | 3232 B | **1120 B** (−65 %) |
  | `body.getter` frame | 2208 B | 3808 B (+1600) |
  | largest frame in file | 3408 B | 3808 B (still < 4096 probe) |

  Net win: every copy on the render path is 2112 B cheaper, against a one-time
  +1600 B in `body`. `PitchTrackerView` keeps a same-named forwarding computed
  property for each moved value (`get { ui.x } nonmutating set { … }`), so the
  ~1050 plain `foo` references needed no edit — only the 94 `$foo` binding
  sites became `$ui.foo`. Invalidation granularity is unchanged: `@State` on
  this view already invalidated all of it, and one `@Published` object does the
  same. Note `@Published` must be written on the main thread, same as `@State`.

  **Still owed if headroom is short:** `body` is a 766-line chain with 31
  presentation modifiers — splitting it into segment properties would move its
  3808 B into separate frames. Remaining `@State` on the view: ~110 (arrays,
  dictionaries, model types).

- **Home (SettingsView) has its own depth limit: generic type nesting.**
  `EXC_BAD_ACCESS code=2` inside `decodeMangledType` / `decodeGenericArgs`
  (dozens of alternating frames), raised from a `SettingsView` section getter,
  is the runtime recursing through one enormous concrete view type until the
  stack runs out. Unlike the PitchTrackerView entry above, `AnyView` *does* fix
  this one, because the problem is the depth of the type itself. `gameRow` and
  `gamesOverviewSection` return `AnyView` for this reason (2026-10-27, crashed
  tapping Home from a game). A row helper reused by several `ForEach`es is the
  first thing to erase.

## Grid key printing (2026-11-08)

- **One place owns print size:** `GridKeyPrintSize.swift` (the size
  type, `GridKeyProduct` sizes and custom limits, a key's own size -
  shared with Display, because AuthManager saves and loads it),
  `GridKeyPrint.swift` (`fitScale`/`writePDF`, PitchMark only) and the
  server twin `functions/src/gridKeyPrintSize.ts`. The store preview, the
  free PDF and the fulfillment PDF all go through it - keep the two files'
  sizes and limits identical. A PDF page is 72 pt per inch, so a page
  `size.points` big prints at exactly that size.
- **A custom size rides the order:** checkout sends
  `printWidthInches`/`printHeightInches`, the server validates them (3-7 x
  2-5 in, quarter inches), puts them in Stripe metadata and saves them on
  `retailOrders`. Never fall back to a standard size - every Custom order
  used to print at 5 x 3. The server refuses a Custom order with no size
  (user's call), so deploy functions before the app that sends it.
- **Fit is measured, not just estimated:** `fitScale` starts from
  `baseContentSize` and shrinks until the real render fits. Spacing inside
  `PrintableEncryptedGridsView` must go through `s()`; an unscaled 8 pt
  gap ran cards 2-5% past their edge.
- **A pitching key has its own size (2026-11-10)**, picked in its
  editor (Width/Height, the same 3-7 x 2-5 in quarter-inch choices as a
  Batting card), saved as `printWidthInches`/`printHeightInches` on the
  template (optional - older keys print at the 5 x 3 default). The store
  sells **one** "Pitching Key" item ($14, `grid_custom`) at the key's
  size (`RetailCheckoutRequest.gridKey`) - no size pickers. `grid_5x3`
  and `grid_3_5x2_75` stay on the server for older app builds.
- The 8.5 x 11 sheet shrinks rows once pitches would overrun a block (8+
  pitches ran off the page). No cut guide is drawn on fulfillment PDFs.
- `functions/lib` is checked in and deploy ships it as-is: run
  `npm test` (or `npm run build`) in `functions/` after any `src` change.

## Batting Bases & Fielding grids (2026-11-08, several grids 2026-11-09; was Batter & Runner Grids)

- **A sign card the coach builds from scratch** (`SignGrid.swift` = model,
  layout, PDF, store; `SignGridViews.swift` = Home section, editor). A card
  is 1-9 grids pieced together (like a wristband card), all sharing the
  card's 1-12 rows and columns, free text per cell (24 chars). Print size
  is the **whole card**, with the custom grid key limits (3-7 x 2-5 in,
  quarter inches). The arrangement (across x down) is picked
  automatically from the card size (`SignGridArrangement.bestFit`); the
  editor's wireframe and the PDF use the same `SignGridCardLayout`.
- **Styles are B (bold) and F (fill), N clears both.** Each grid has its
  own fill color (2026-11-10; the picker sits between the Row and Col
  styles). A grid with none - every grid on a card saved before then -
  uses the card's `fillColorHex`, which is also new grids' default.
- **New cells come numbered** (`SignGrid.headerLabel`): the top row is
  the grid's digit + column ("01 02" on grid 1, "11 12" on grid 2), the
  first column 1, 2, 3, the corner blank; columns past 9 get none (user's
  call). Only new cells (new card, grid, row, column) are numbered -
  loading never renumbers, and a grid holding only its numbers removes
  without asking.
  A cell's own style overrides its row and column (user's call); with
  none, it's row + column together. Styling a row or column again
  resets its cells' own styles - the latest change wins.
- Saved at `users/{uid}/signGrids/{id}` (the users/** catch-all rule; no
  rules change). `grids` is an array of maps; cells are flat row-major
  arrays and styles arrays of maps - Firestore crashes on nested arrays.
  Docs saved before 2026-11-09 (one grid, `boldRows`/`boldColumns`/
  `boldCells`) load as a one-grid card. Archived, never deleted.
- Styles are `[Int: SignGridStyle]` so the JSON snapshot (checkout
  fingerprint) encodes them in a fixed order - don't key them by a struct.
- **The PDF is vector** (`ImageRenderer.render` into a PDF context), one
  page exactly the chosen size. Tests read text, bold and fill back off it.
- **Store product `sign_grid_custom`**, $20 for 14 cards (user's call),
  priced in code (`price_data`, no Stripe price object). It's sized like
  `grid_custom` on the server and in `GridKeyProduct.isCustom`; itemKind
  `signGrid`; fulfillment decodes the snapshot as a `SignGrid`.
- **The checkout fingerprint includes a hash of the design**, so an edited
  key or grid ordered again in the same session gets a new Stripe session
  instead of the first one's saved copy (that used to print the old key).
- **Quick Fill** (under the cell text box) puts a common call's short
  label in the selected cell (`SignGridQuickFill`, the user's list); the
  cell stays selected. It's a List in a sheet, not a Menu (scroll loss).
- **My Calls (2026-11-10):** while a cell is being typed in, a bar on
  top of the keyboard has **Add to Quick Fill** - a bottom
  `.safeAreaInset`, not a keyboard toolbar (that floats over the B F N).
  Added calls are the account's (`users/{uid}/meta/signGridQuickFill`,
  the meta rule; `SignGridMyCalls`/`SignGridMyCallsStore`,
  SignGridMyCalls.swift), shown first in Quick Fill and swiped away
  there. No repeats of a built-in or own call, ignoring case.
- **Randomize** (Whole Card section) fills only the **empty** call cells
  on every grid (user's call) with the Quick Fill calls the coach picks,
  spread evenly (each within one use of the others) in random cells
  (`SignGrid.randomFill`). Typed cells and the numbers are kept; the
  picks stay while the editor is open.
- The keyboard's hide button is in the top bar: a keyboard toolbar button
  floats over the cell's B F N. UI tests open the list and editor alone
  with `-UITestSignGrids`.

## Coach's calling card (2026-11-10)

- **Each Batting Bases & Fielding card has a calling card**
  (`SignGridCallingCard`, SignGridCallingCard.swift): every call on the
  armband card, A to Z (user's call), with the number of every cell it's
  in. A number is the cell's **column header + row header** from its own
  grid ("13" + "2" = "132"), read from the cells, so edited headers
  carry through; a cell with no header number isn't listed (columns past
  9 have none) and the card says how many.
- The list row's numbered-list button opens it (`SignGridCallingCardSheet`)
  with Share/Print: one US letter page, shrunk to fit. **Store orders
  print it as page 2** of the fulfillment PDF (`writeOrderPDF` →
  `includingCallingCard`); the free card PDF stays one page. No server
  change - it's built from the same snapshot.
- **Two sizes (2026-11-10):** Share asks Full Page (8 1/2 x 11) or
  Pocket (4 1/4 x 5 1/2, a quarter sheet) - `SignGridCallingCardPrint.Format`.
  **The store preview is drawn the way it prints**
  (`SignGridCallingCardPagePreview`, same margins and `layout(for:format:)`)
  - laying the card out freely let a big card run past its box.
  **A card too tall for its page is laid out wider and shrunk back to
  the page's width** (`SignGridCallingCardPrint.Layout`: columns, layout
  width, fit), so it always fills the width; it may also take up to 2
  more columns. **Every box is the same height**: numbers in even lines
  (`codesPerLine`), every box padded to the most lines any box needs,
  every label one size on a band of one height. The height is worked
  out (`SignGridCallingCardView.height`), not rendered - rendering to
  measure inside the search took minutes on a big card; a test checks
  it against a real render.
- **Store: Waterproof Calling Cards**, `calling_card_waterproof`, $8 for
  4 pocket cards the user cuts from one letter sheet (user's call),
  priced in code. Same snapshot as a grid order (itemKind `signGrid`), no
  size. Fulfillment prints one letter page with the pocket card in each
  quarter (`sheetQuarters`), no cut guides (user's call). New catalog
  entry in `functions/src/retailCatalog.ts` - deploy functions first.
- **Return in the cell box skips the numbered top row and first column**
  (`SignGrid.cellAfter`); typing a call into a number broke that row's
  codes. Tapping a number cell still edits it.

## Home's row of three (2026-11-10)

- **Team Supplies, Join a Game, Account** sit side by side, pinned at
  the bottom of Home just above the signed-in line (`HomeBottomBar`, a
  `.safeAreaInset`; the cards scroll under it), each with
  the `SoftballAndBaseball` art. Team Supplies is the store; Join a Game
  is the old top-bar button's flow (`startJoinFlow`, Pro only); Account
  opens the account sheet. Home has no toolbar items now. The header is
  the PitchMark logo, centered (`SettingsView.logoImageName`), not text.
- **Armband keys live in Team Supplies (2026-11-18), not on Home**
  (user's call: mostly coaches use them). "Your Armband Keys" - **Pitching**
  (was Code Grid Keys; the tracker's button says "Open Pitching Keys") and
  **Batting Bases & Fielding** - is the top of the screen, above the
  Team Supplies card and the products
  (`StorefrontView(armbandKeys:)`, built in `SettingsView.teamSuppliesScreen`).
  The Pitching key editor, share, Call and game-open prompts hang off
  that pushed screen's root, not Home's (Home isn't on screen while it's
  pushed). The tracker's Create a Key / Open Pitching Keys pushes Team
  Supplies (`showTeamSupplies`, the bottom bar's `isSuppliesActive`) and
  opens the editor after the push lands.
- The bottom of Home is plain text, "Signed in as {email}"
  (`HomeSignedInFooter`), read from `authManager.user` so it follows
  sign-in and sign-out. It is not a button.

## Home slideshow (2026-11-18)

- **Under Home's three cards is a slideshow** (`HomeSlideshowView`,
  HomeSlideshow.swift): the coach's Moments (up to 3 attached photos
  each, else a frame of the clip; newest first, 24 max, only what's on
  this device) mixed with stills shipped in the app, one after every 3.
  Order is `HomeSlideshowPlaylist.build`. Swipe, or it advances every 5s
  while Home is on screen; tapping a Moment's still plays the clip.
- **Shipped stills are found by name:** imagesets `home-slide-01`,
  `-02`, ... in `Assets 2.xcassets/Home Slideshow/`, read in order up to
  the first missing number. Adding one needs no code.
- It reads `PlayerMomentsIndex.shared`, which Home already refreshes;
  it's its own struct so Home's type doesn't grow.
- **Every still has exactly one ♥ (`HomeFavorites`, user's call):** a
  clip's frame and a photo Moment's picture (photo 1) use the Moment's own
  Favorite (`isFavorite`, the library's ♥ and Favorites chip); every other
  photo - a still saved from a video, say - has its own
  (`HomeSlideshowPrefs.favoritePhotos`). With any ♥ still on this phone,
  Home plays only those (newest Moment first, hidden ones out); otherwise
  the newest Moments (3 photos each). The ♥ is an always-visible toggle
  (`PhotoCornerToggle`) on library tiles (Moment), slideshow stills, the
  Manage screen and each photo in a Moment's Photos row. Save a Still has
  a Favorite switch (on by default). ♥ and hidden exclude each other.
- **Hidden** stills are slide ids (`HomeSlide.id` / `init(id:)`) on the
  account, `users/{uid}/meta/homeSlideshow` (meta rule, no rules change):
  `HomeSlideshowPrefs` + `HomeSlideshowPrefsStore`. Hide from a long
  press on a slideshow still, a library tile (whole Moment) or a Moment's
  photo, or the eye on Manage (the slideshow's corner button).
- **Save a Still** (`MomentStillGrabberView`, MomentStillGrabber.swift):
  the clip screen's Photos menu ("Still from This Video") and ⋯ menu.
  Exact-frame pick like Freeze Frame, from the clip as it plays (edits and
  overlays included), appended to the Moment's photos. Not offered on a
  photo Moment (`.photoCreation`): its video is one picture held still,
  so every frame duplicated the photo.
- **Edit Photo** (`MomentPhotoEditorView`, MomentPhotoEditor.swift): long
  press a Moment's photo, or Edit in the full-screen viewer. Crop
  (aspects, drag + pinch), rotate, the clip Filters' presets. The first
  edit keeps `-photo-N-original.jpg` and the settings in
  `-photo-N-edit.json`; every edit renders again from the original, and
  Reset + Save puts the original back. Math in `PhotoEdit`.
- **Remove Photo** (same long press): photos are numbered files, so the
  later ones - with their original and edit files - move down one
  (`MomentPhotoRemoval`, `localMomentPhotoFileURLs`), and Combine Photos
  + Video's order and Home's hidden ids are renumbered the same way.
  Never remove a photo without those.

## Home Players edit and list (2026-11-14)

- **Edit on a Players row picks its editor by who owns the roster rows**
  (`PlayerDirectory.editableEntries`, HomePlayerEditSheet.swift): rows on
  your teams = Player Details (a "Which team?" list first when there are
  several); no team at all = name + Add to Team (`adoptAndLinkPlayer`,
  keeps their Pitcher so history comes along); only on other coaches'
  teams = no Edit, a disabled "Only {team}'s coach can edit" line, and a
  lock badge on the row (`isOnlyOnOtherCoachesTeams`).
- **Home's pitcher listeners replace, never upsert** - one map per
  listener. The old shared upsert map never dropped a deleted Pitcher, so
  Merge Duplicates' cleaned-up duplicate stayed listed until relaunch.
- Home opens with every section collapsed and collapses them on every
  switch to the Home tab (`isHomeTabActive`, not `.onAppear`, which also
  fires on popping back inside Home). Players starts on All, filtered to
  My Teams (2026-12-03, `PlayerDirectoryFilter.myTeams`: your teams under
  My Teams + joined ones, no opponents) until the coach changes the
  filter (`playerFilterTouched`). Joined teams are in the filter's list.

## Call Sheet (2026-11-14)

- **Coaches call armband signs from the phone.** Batting Bases &
  Fielding: a card row's Call (`SignGridCallSheet`, SignGridCaller.swift),
  numbers from `SignGridCallingCard`. Pitching: a key's Call on Home
  (`PitchKeyCallSheet`, PitchKeyCaller.swift), codes from
  `EncryptedCodeGenerator` on a cleaned copy like the print; the pad is
  the key's Strikes/Balls grids by position. Classic keys map spots by the
  tracker's right-handed labels.
- **Rotation is `CodeRotation`, shared** (user's picks): never the same
  code twice in a row for a call, every code used evenly. Nothing is
  recorded and nothing goes to Display.
- **With a game open, pitch calling belongs to the game screen** (it
  records). Home's Call asks: Go to Game / Codes Only / Cancel. The
  dialog sets isPresented false *before* running an action - give a
  dialog its own Bool, never a binding derived from the pending value.
- **One Call Sheet, two tabs (step 3):** `CallSheetView` (CallSheet.swift)
  holds every caller keyed by key/card id, so rotation and recent calls
  survive tab and key switches; the panels are `PitchKeyCallPanel` and
  `SignGridCallPanel`. Ways in: Home key Call (Pitching tab), Home card
  Call (Batting tab), the coach's Key menu → Open Call Sheet (Batting tab,
  `CallSheetPresenter` - a modifier struct so the tracker's body stays
  small; flag is `ui.showCallSheet`). With a game open the Pitching tab
  says its codes aren't recorded. Not in the assistant's menu yet.
- Planned next: logging called signs to a game (step 4).

## Moments (2026-11-15)

- **The idea log is `docs/MOMENTS_ROADMAP.md`** - update it as items
  ship. Moments is a main competitive edge (user).
- **Clip actions live in `MomentActions`** (MomentActions.swift), shared
  by the library's long-press menu (`MomentQuickActionMenu`, given to
  every grid through the `momentQuickAction` environment value) and the
  clip screen's ⋯ menu. Tapping a clip opens it; there is no action list.
- **Photos backup is on by default** (`momentsAutoBackupToPhotosEnabled`,
  missing key = on). Add-only access can't see albums, so the save must
  not require the "PitchMark" album - requiring it made backup a no-op.
  Only camera captures are backed up (`fromCamera`); imports came from
  Photos.
- **Game caption = a text overlay** with assetID `GameCaption.overlayAssetID`,
  baked through the overlay frozen base (`GameCaptionApplier`), so it
  shows and can be edited in the Overlays editor. The game state comes
  from the tracker through `MomentsLibraryView.currentGameContext`
  (`momentGameContextSnapshot`); a capture saves it on the Moment
  (`gameContext`) with `playerTags` (Hitter/Pitcher ids).
- **A player's clips** match on `playerTags` hitter/pitcher ids
  (`PlayerMoments.matches`) - the same ids stats read. They're reached by
  a button on the player's row (`PlayerMomentsButton`, Home Players and
  team rosters), not on the stats sheets (user's call). The rows share
  one load (`PlayerMomentsIndex.shared`); the button is its own view
  with its own sheet so Home's type doesn't grow.
- **Compare saves** through `MomentCompareExporter` (custom compositor,
  Core Image). Preview panes use the saved video's pane shape
  (`CompareLayout.paneAspect`) and the same framing math
  (`ComparePaneMath.placement`), so what's framed is what's saved.
  **Upright frames with `CIImage.oriented(CompareOrientation...)`, never
  by applying `preferredTransform` in Core Image** - CI's y axis points
  up, which turns a portrait clip's 90° the wrong way (saved upside
  down). Compare and Filters both had it; both fixed.
- **Compare's loop guards its restart** (`isRestartingLoop`): the time
  observer keeps firing during the jump back to Start, and each tick
  started another seek + play until the players wedged.
- **Built-in overlay images are Phosphor icons** (2026-11-15, MIT,
  `PHOSPHOR-LICENSE.txt` shipped and shown under Account → Credits).
  The list is `overlayIcons` (OverlayIcons.swift); the SVGs are template
  imagesets in `Assets 2.xcassets/Overlay Icons/` (`ph-<name>-<weight>`).
  Each icon is bundled in all six weights; an overlay's color and weight
  (`OverlayItem.tintHex`, `iconWeight`) apply in the editor preview and
  the export alike (`OverlayIconImages.image(forAssetId:weight:)`). The old Circle/Arrow are gone. SF Symbols
  were passed over: Apple's license may not cover symbols burned into
  exported videos.
- **Built-in sounds (2026-11-15)** are `PitchMark/Sounds/` + `sounds.json`;
  a sound's `category` is its library group (`BundledSoundGroup.order`:
  Hits & Impacts, Crowd & Stadium, Reactions, Stingers, Whooshes &
  Transitions, Music). 45 Kenney effects (CC0), 5 kept Freesound CC0
  originals (crowd, airhorn, bat swoosh), 17 Kevin MacLeod tracks (CC BY
  4.0 - the credit and the "shortened to 60s" change note are required;
  they show in Credits). Adding one = file + manifest row, no code.
  Kenney's site only gives download links to a browser - the user
  downloads packs; don't script around it.
- **Every Moment editor uses one frame (2026-11-16, MomentEditorChrome.swift):**
  `MomentEditorTopBar` (Cancel · name · Save, inside the safe area) and
  `EditorScrubBar` (big play button, 44pt-tall scrub strip, thick track,
  big thumb; no play button for frame pickers like Freeze/Markup). Editors
  are no longer presented with `.ignoresSafeArea()` - only their black
  background extends; that's what put controls on the home bar. Panels
  below the video need `Color(.systemBackground)` or they show black.
  `-UITestMomentEditors` opens a Moment's details on a generated test
  video, for screenshots/UI tests of every editor.
- **Overlays are the top layer (2026-11-16, OverlayLayer.swift).** Every
  other editor (and Trim) opens on `videoBelowOverlays` - the overlay
  "before" copy when the Moment has overlays - and after it saves,
  `MomentDetailView.afterEdit` redraws the overlays on top
  (`OverlayLayer.redraw`). Overlay saves (editor, game caption) no longer
  invalidate other editors' copies, and other editors no longer drop the
  overlay copy (`invalidateOtherFrozenBases` skips `.overlay`; only
  Revert/Delete remove it) - so a missing copy at save time means the
  overlays are baked in, and the redraw is skipped rather than doubling
  them. Game Info refuses to change a baked-in caption
  (`GameCaptionApplier.bakedInErrorCode`) and offers Revert instead of
  reporting a false success. Crop asks to remove game info first
  (user's call). Before this, any other save threw
  the overlay copy away and the next overlay edit doubled every overlay
  (a doubled caption after Crop). Clips already flattened that way stay
  doubled until Revert to Original.
  `videoBelowOverlays` goes by the files (overlay copy exists → use it),
  never the on-screen overlay list, which lags right after a capture.
  After another editor saves, `OverlayLayer.afterOtherEdit` reads the
  saved overlay list: redraw on top if there's a copy, drop the copy if
  there are no overlays, leave it if overlays exist without a copy
  (baked in). Each editor's "before" copy lasts the life of the clip, so
  copies made by older builds could hold the caption - Crop then brought
  it back after a removal. `OverlayLayerMigration` drops the other
  editors' copies once per clip (marker `<id>-layers-v2`).
- **Linked players are opt-in (2026-11-16, user's call):** a capture
  links nobody; the Add Game Info sheet and the clip's Players chips
  offer the game's batter/pitcher as toggles, off by default.
- **Highlight Reel is "Mixtape" to users.** The code, the folder flag
  (`isHighlightReelsFolder`) and old folder names keep "Highlight Reel";
  `MomentFolder.displayName` shows "Mixtapes".

## Round Robin / Tourney Info (2026-11-16, reworked 2026-11-17)

- **Home's Games row is +, calendar, then Tourney Info** (`TourneyInfoButton`:
  calendar + mappin + trophy in a rounded rectangle; `collapsibleSectionHeader`'s
  `trailingFirst`/`accessory`). It opens `TourneysView` (TourneyViews.swift),
  titled "Round Robin / Tourney Info", with two tabs: **Our Tourneys** (own
  pages + Shared with Me) and **Scouting** (`TourneyProspect`, the staff's
  list of tourneys they might enter - per account, not team-shared).
- Page order: Tourney, Games (`TourneyGame`, Scheduled or Bracket, added
  as brackets are set; optional arrive-at; the field shows as "Field 7"
  via `fieldLabel`), Game Day (field/complex, notes, meet spots - meet
  time, first game and parking were removed), Uniforms (by day number, one blank row
  always, + adds a day), General Info (metal cleats toggle + plain items,
  no bullets or common-items list), Gate Fee (toggle, notes, cash only),
  Tournament Food (family, food, green check), Hotels, Links, Notes. Costs
  and Tourney Tips were removed (user's call); an old single game-day
  Uniform loads as Day 1's.
- **Track (was a bare +, which read as "add") runs Home's Games-row +
  flow.** On your own tourney it's a small Track button on each game row.
  On a shared tourney (families) rows have no Track: tapping a game opens
  `TourneyGameCardSheet` - when, arrive, field, directions - with Track
  This Game last (user's call, 2026-11-17). Mechanics: Home
  passes `onStartGame` (environment `tourneyStartGame`), closes the sheet,
  and its onDismiss calls `openInlineNewGame(opponentName:date:ourTeamId:
  opponentTeamId:)` - the same card, filled in. No Home (UI tests) = no
  button. Teams are picked in the tourney game with **`GameTeamPickers`**
  (PitchTrackerView.swift), the pickers + New Team form lifted out of
  `AddGameCard` - one component for both, don't fork it. Home hands in
  its teams and `createTeamFromNewGame` (`TourneyTeamContext`). A team id
  reaches the card only if it's one of this user's teams
  (`TourneyGame.newGameSeed`) - a shared tourney carries the owner's ids.
- **The coach's General Info items are shared; a follower's own items are
  theirs only** (`myItems` on `users/{uid}/followedTourneys/{shareId}`,
  never on the shared copy).
- Saved at `users/{uid}/tourneys`, `followedTourneys`, `tourneyProspects`
  (users/** catch-all), archived never deleted. Model + rules: Tourney.swift.
- **Sharing in the app:** `TourneyStore.save` also writes the read-only copy
  `sharedTourneys/{shareId}` while `shareId` is set (own rule: get by anyone
  signed in, never list, owner-only writes, id 32-64 hex). Recipients open
  `https://pitchmark-fb9f8.web.app/tourney/{id}` (AASA path + `tourney.html`
  fallback) or paste it in Add a Shared Tourney; it shows live in
  `TourneyReadView`. Stop Sharing deletes the copy; sharing again is a new
  link. Rules and hosting deployed 2026-11-17 (rules tests:
  `rules-tests/tests/sharedTourneys.test.mjs`). Pasting a link works on
  any build with the feature; tapping one opens the app only once iOS
  re-reads the AASA file (install/update).
- **Directions are plain https links** (`TourneyMapApp`) - no
  `LSApplicationQueriesSchemes`.
- **A meet spot saves only its map region and marks**, never the image
  (TourneyMeetSpot.swift). `TourneySnapshotter` caches the satellite image in
  Caches/TourneyMeetSpots for no-signal fields. Marks are 0...1 of the 4:5
  image, drawn by one `TourneyMarkLayer` for editor and export, placed with
  `.position()` inside a full-size frame (alignment guides put them in the
  corner).
- `-UITestTourneys` (+ `-UITestTourneysOpen`, `-UITestTourneysDetail`,
  `-UITestTourneysSpot`, `-UITestTourneysRead`, `-UITestTourneysScouting`)
  opens the screens in memory with sample data.

## Season Books and Team Sponsors (2026-11-19)

Revenue that keeps families free (founding vision, Section 13 - the doc
link is in memory). Both are store items through the existing Stripe
Checkout; the server twins are `functions/src/seasonBook.ts` and
`sponsorSlot.ts` - keep limits and prices identical to the Swift.

- **Season Book** (`SeasonBook.swift` / `SeasonBookViews.swift`, Team
  Supplies → Keepsakes): a hardcover of the family's Moments, ♥ first,
  hidden stills never (`SeasonBookSuggestion`, built on
  `HomeSlideshowPlaylist`). The layout is saved at `users/{uid}/seasonBooks`;
  **photos leave the phone only for an order**: one `interior.pdf` (20 cm
  square + 1/8 in bleed, 30-200 pages in pairs, blanks pad the end) goes to
  `bookUploads/{uid}/{orderKey}/` in Cloud Storage, then checkout. The
  server prices it from the page count, never the app.
- **Printing happens once.** The webhook claims the order
  (`printSubmission`) in a transaction *before* calling the print partner
  (Gelato, `GELATO_API_KEY` / `GELATO_BOOK_PRODUCT_UID` /
  `GELATO_ORDER_URL`); a failed call is marked `failed` and never retried
  automatically. Without the partner configured, paid orders wait as
  `awaiting_manual`. Don't loosen `planPrintSubmission`.
- **Team Sponsors** (`SponsorSlot.swift`, the team roster's Team Sponsors
  section): the team sells the sponsorship itself; the coach buys a
  $25 / 183-day slot (digital - checkout asks no address). Only the
  webhook creates `teams/{teamId}/sponsors/{orderId}`; the paying coach
  may edit name, link, logo (base64 in the doc, no Storage).
- **Every sponsor is drawn by `SponsorBadge`**, which refuses any surface
  not in `SponsorPlacement.allowed` (roster, tourney pages, shared tourney,
  season book). Clips, editors, the slideshow, the tracker and Display are
  protected; `SponsorSlotTests` reads the source and fails if a badge
  appears in a protected file or names a protected surface. A new
  protected screen goes in `protectedSourceFiles`.
- Not built yet: the book's stats page and cover; sponsors on tourney
  pages / shared pages / in the book; deleting uploads after shipping (set
  a bucket lifecycle rule meanwhile).
- **Deploy order:** functions + Firestore rules + `storage.rules`
  (firebase.json now has a `storage` entry), then the app.

## Trading cards (2026-11-19)

- **A family's player card, front and back** (`TradingCard.swift` rules +
  rendering, `TradingCardViews.swift` screens). Made from a roster row
  (team roster → Team Trading Cards → Make a Trading Card); five original
  templates (`TradingCardTemplate` - never copy a card company's look).
  Sides render at 825 x 1125 px (2.5 x 3.5 in + 1/8 in bleed, 300 dpi);
  every text box goes through `TradingCardText.fit` (shrink, then "…") -
  a new template or field must pass the U2 fit test. Back stats are
  `TradingCardStats.lines` - the stats screens' own numbers, career ("All").
  No birthdate, school or hometown fields: these are kids.
- **Family Pack** 12 ($14.99) / 24 ($19.99): the two sides upload to
  `bookUploads/{uid}/{key}/card-front|back.png` (the book upload rule), then
  checkout. **Team Set** ($12.99 per family set): organizer = whoever
  starts it (coach or any member, user's call), each family adds its entry
  with consent (`teams/{t}/cardSets/{s}/entries/{uid}`, art in
  `cardArt/...`), the organizer locks, then pays for every set (user's
  call: organizer pays all) - shipped to the organizer. Checkout copies the
  locked art to `cardOrders/{key}/` (what prints). One entry per *card*
  (entry id = the design id, `ownerUid` = the family), so siblings each
  get a card (2026-11-20, user's call); art is
  `cardArt/{t}/{s}/{ownerUid}/{entryId}-front|back.png`.
- No print partner wired yet (QPMN has an API, unverified): paid card
  orders claim `printSubmission: awaiting_manual` once (same guard as the
  books) and a team set becomes `ordered`. No sponsors on cards (user's call).
- Storage rules for `cardArt/` read Firestore (`firestore.get`): the first
  deploy asks to let Storage read Firestore.

## Track Game uses the Call Pitches screen (2026-11-20)

- **One screen for both modes** (user's call, for continuity): the same
  chips, zone and result sheet. The difference is `PitchEntryFlow`
  (PitchEntryFlow.swift): in Track Game a zone tap IS where the pitch went
  - no code panel, nothing announced to the Display or the room's pending
  call - and the result sheet opens at once (`handleSetCalledPitch`).
  The old Track Game screen (`scoutTrackingArea` and ~480 lines of scout
  state) is gone.
- `persistPitchEvent` stamps `trackingMode` with the current mode (the
  result sheet left the default, Call Pitches) and clears `calledPitch` on
  a Track Game pitch, so it never counts toward hitting the spot.
- **Unknown chip** (Track Game only, replaces Catcher there):
  `PitchEvent.unknownPitch`. It counts as a pitch everywhere but every
  by-pitch-type breakdown filters it out (`hasKnownPitchType`).
- **HBP saves on its own** (`PitchResultSaveGate`, PitchResultsSheetView
  .swift) - was a known open item, and Track Game needed it.

## Practice sessions (2026-11-20)

- **New Game card → Practice** (Home): skips teams/opponent/date, then
  `PracticeSetupView` - the player from the shared player list
  (`PlayerPickerButton`, opens on Pitchers; anyone may practice) and every
  pitch type (`allPitches`), unchecked. Only the checked ones are chips.
- **No key, no batter (user's calls):** practice is never linked to a key -
  the zone gets no template, codes or encrypted mode, so no spot greys out
  and any pitch can be thrown anywhere (a key without the pitch used to
  make the whole zone untappable). A pitch is two taps - the target, then
  where it went - and saves on the second (`onResultLocationPicked` →
  `savePracticePitch`); no composer, no Swinging/Looking/Foul/Ball. Undo
  Last takes back the latest (`PracticeStore.removeLast`).
- **What's measured is accuracy against the target** (`PracticeGrid`: every
  spot on a 5 x 5 grid, strike zone the middle 3 x 3; `PracticeSummary`):
  thrown, on target, within one spot, in the zone, miss direction
  (high/low/in/out), accuracy by target - per pitch and for the session.
- **Tracker in practice** (`ui.practiceSession`): `trackerScrollOrPractice`
  swaps the scrolling game screen for a non-scrolling one - header (prompt,
  Undo Last, End), chips, zone without matchup label/Reset/Undo. End opens
  the review; the tracker leaves practice when the review closes.
- **Stored apart from games:** `users/{uid}/practiceSessions/{id}` (label
  "Practice") and its own `pitchEvents`. `persistPitchEvent` refuses while
  a session is open. Signed out (demo/UI tests) it's in memory.
- **Running log under the zone** (`PracticeLiveLog`, reads
  `PracticeStore.liveEvents`): session line, each pitch with its most common
  miss, "Practice more" (`PracticeSuggestion`: 5 of a pitch / 3 at a spot
  before judging, weakest pitch - tie → thrown more, a miss pattern only at
  60%+ of its misses, hardest spot, or "strong session" at 60%+ everywhere),
  and the latest 5 (`PracticeLog.recent`). The review shows the suggestion too.
- Reviewed on Home (`HomePracticeList`) → `PracticeReviewView`. Each row's
  ⋯: **Archive** (`archivedAt`, Show Archived → Restore, pitches kept) and
  **Delete…** - a real delete (user's call; practice isn't game/career
  history): every pitch, then the session (`PracticeRules.deletePaths`). Its
  confirmation is `practiceDeleteDialog` at Home's root, not on the list.
- Not done: practice from the tracker's own game picker, a link from the
  pitcher's stats, history across sessions.

## Game screen round (2026-11-21)

- **Every pitcher starts on No Key** (user's call): at game start and on
  every pitching change (`TrackerKeyRules`, TrackerKeys.swift), with a
  reminder offering the pitcher's own key (`KeyReminderPresenter`). No Key
  = every pitch type as chips (Unknown last in Track Game), no code panel,
  no greyed spots, `templateId` nil on the saved pitch.
- **The catcher's estimate is a panel, not a sheet** (`CatcherEstimatePanel`):
  the main zone and chips pick the estimate while it's open; Reset / Skip /
  Done are equal width.
- **Switching the pitching side keeps each batting team's half-inning**
  (`HalfInningMemory`, device-local per game + side). The board starts
  fresh for the new team; if that team was mid-half-inning, a card (not a
  sheet, `HalfInningPromptCard`) asks Keep or Reset (user's call: always
  ask). Every user side switch goes through `switchPitchingSide(to:)`;
  Keep goes back through `updateCount` + `commitGameProgress`.
- **No Key survives automatic key restores** (`TrackerKeyRules.applyingKeyEndsNoKey`):
  `applyStoredSelections` reruns whenever templates/pitchers load and used
  to put the game's last key back right after "Keep No Key". Only a key
  the coach picks ends No Key; a live partner follows the coach's key and
  doesn't start on No Key.
- **A Catcher call has no estimate (2026-11-28, user's call: guessing
  where the catcher meant it to go is subjective).** Its one zone tap is
  where the pitch went and the result sheet opens straight away;
  `PitchEntryFlow.showsEstimate` is Track Game only.
- **The review sheet's frame is settled** (`ReviewSaveLayout.settled`,
  written on the next run-loop turn): writing it inside the sheet's
  presentation layout hung the main thread when Save Result was near the
  top (watchdog kill, 2026-11-28).
- **Track Game always asks for an estimate** (`PitchEntryFlow.showsEstimate`):
  zone tap = where it went, then the short panel (pitch type + called
  spot), Skip/Done open the result. Done sets the pitch's type; a spot
  rides as `catcherEstimate`. A tap with no chip is **Unknown, never
  Catcher** (`trackedPitch`) - a Catcher pick carried into Track Game made
  a hidden Catcher call whose estimate filled the screen over the zone and
  whose next zone tap cleared the result (the "nothing recorded" bug).
  Spots lose their Strike/Ball word (`bareLocation`). Track Game clears
  the chip after each pitch and on entry; tapping the picked chip
  deselects it in both modes (UI tests use `pickChip()`). Chips carry the
  `.isSelected` trait.
- **Track Game uses no key** (`TrackerKeyRules.keyIsOff`, user's call):
  the Key menu has no key picker and reads "Track Game", chips are every
  pitch type + Unknown, nothing greyed, no `templateId` saved, no key
  reminder. Read `keyIsOff`, not `noKey`, for "is a key in use"; `noKey`
  is the coach's Call Pitches choice and survives the trip.
- The estimate panel's **Reset starts the pitch over** (`resetPitchSelection`,
  same as the zone's Reset) and closes the panel.
- The full cards sheet's top row leaves room for the ✕
  (`topControlsTrailingInset`).
- **No Key in Call Pitches still shows the called-pitch card** (`CalledPitchView`
  `noCode`): pitch name, "Tap Location", "No key – tap where the pitch
  went", no code. Hiding it left only the blurred result sheet.
- An App Store link in a share becomes iMessage's preview card, drawn
  from the App Store listing's first screenshot - not from the app.
- **Card header is "pitcher vs. batting team #jersey"** (`CardHeader`): the
  batting team is the side not in `fieldingTeamId`.
- **Base-running events are cards** between the pitches (`GameTimeline`,
  `RunnerEventCard`), loaded from the owner's game
  (`startListeningToGameRunnerEvents`). New events carry the board:
  `outsBefore`, `balls`, `strikes`, `batterJersey`. Not yet in the
  per-batter popover's Pitch cards strip.
- **A shared Moment is ONE file** (2026-11-24, user's call): a video
  Moment its video, a photo Moment its photo (`MomentShare.sourceFiles`) -
  video + still arrived as two copies. **No "Get PitchMark" line for now**
  (user's call); remind the user to bring it back a different way
  (`pitchmark.app/get` with its own preview is the plan). The "Video Not on This Phone" dialog
  covers reinstalls as well as other devices.
- Sheets whose content has its own navigation bar get `chrome: .handle` -
  the ✕ landed on top of their Cancel ("Set My Team").
- UI-test flags: `-UITestTwoSides` (demo game with Lightning vs. Hawks),
  `-UITestRoster`.

## Team schedule and members (2026-11-22)

- **Teams have members** (`teams/{id}/members/{uid}`): the creator, a
  **Scheduler** (role `assistant`, invited with a single-use 7-day link)
  and **Families** (role `parent`, one reusable family code per team, 180
  days, `Team.familyInviteToken`; Reset deletes the old token). Team
  Members is on the roster (`TeamMembers.swift`, creator only: invite,
  list, Remove). Members join from a link (`/team/{code}`, `team.html`
  fallback, AASA path) or Tourney Info → Join a Team; they leave from
  Tourney Info's Your Teams.
- **`loadMyTeams` is coach-only** (creator or Coach role,
  `TeamAccessRules.coaches`). 17 places read it - rosters, pickers, the
  Players list, Merge Duplicates - and a family's Home must not fill with
  the coach's roster. `loadMyTeams(includeJoined: true)` is only for the
  schedule.
- **A tourney can be put on a team** (`Tourney.teamId`): it moves to
  `teams/{teamId}/tourneys/{id}` and leaves the coach's own list; the
  creator and Schedulers edit it, every member sees it live
  (`TourneyStore.startTeams`, `TeamTourneyReadView` for Families). It stays
  on the team (no un-teaming - nobody can delete a team tourney). Two
  Schedulers editing at once: last save wins, like any tourney.
- **A tourney game can be Canceled** (`TourneyGame.canceled`): it stays on
  the schedule, struck through, and the game card says so.
- A team tourney's link copy keeps its first sharer as `ownerUid`
  (`Tourney.shareOwnerUid`); any Scheduler may update it (rules).
- **Rules fixed**: before this, anyone signed in could create a team
  invite token for any team and redeem it themselves (any role). Only the
  team's creator makes invites now, Scheduler/Family only. Rules tests:
  `rules-tests/tests/teamSchedule.test.mjs`.
- No push alerts; single Home games aren't on the team schedule yet.
- Deployed 2026-11-23: Firestore rules, functions, hosting. **There are
  two AASA files** - `public/apple-app-site-association` and
  `public/.well-known/apple-app-site-association` (iOS reads this one
  first). The .well-known copy had gone stale without `/tourney/*`, so
  tourney links never opened the app. Keep them identical.
- **Cloud Storage** was set up 2026-11-23 (`pitchmark-fb9f8.firebasestorage.app`,
  us-central1, beside the functions); `storage.rules` deployed and Storage
  granted access to read Firestore (the console's "Fix issue" - the
  cardArt rules use `firestore.get`). A `--non-interactive` deploy skips
  that prompt silently; check Storage → Rules for the banner.

## Team Schedule, single games, game types (2026-11-24)

- **Single games** (`TeamScheduledGame`, TeamSchedule.swift) live with the
  team at `teams/{id}/games`: Game / Friendly / Scrimmage, time, arrive,
  opponent, venue (place search), field, notes, Canceled. Creator and
  Schedulers write; members read; a mistaken entry can be deleted (no
  stats yet - user's call); a called-off one is Canceled. Rules tests R11-12.
- **The Team Schedule** (`TeamSchedule.entries/split`) merges the team's
  tourney games and single games by date; past folded away. It's on the
  members' **team page** (`TeamPageView`, Tourney Info → Your Teams: every
  team you're on) with the team's sponsors and, for families, Team
  Trading Cards - and on the coach's roster (Team Schedule →
  `TeamScheduleHost`, schedule only).
- **Home's calendar shows scheduled games** (`HomeGamesCalendar`): an
  outlined dot, a dashed row under the day, the game card with Track.
  A tracked game names its entry (`Game.scheduledGameId`) and replaces
  it (`TeamSchedule.calendarEntries`).
- **Tracked games have a Type** (`Game.kind`, nil = Game; Home's new-game
  card has the picker). Starting a Friendly or Scrimmage asks "Count this
  in stats?" (`gameStatsQuestionDialog`, user's call); Leave Out sets
  `Game.leftOutOfStats`, which `Game.countsInStats` honours on every stats
  screen. No way to change it later yet.
- **Sponsors show on team tourney pages** (`TourneyReadView(sponsors:)`,
  surface `.tourneyPage`) and the team page, so members see them.

## A team you joined, seen as your own (2026-12-01)

- **Families are approved by the coach (2026-12-02, user's call)** -
  JoinRequests.swift. The Family link makes `teams/{t}/joinRequests/{uid}`
  (roles parent, only the fields the rules list); the creator approves
  (writes the member doc - rules allow it only for someone who asked,
  with no more than the role asked for) or declines; the family can
  cancel. A request opens nothing. The Scheduler's single-use link still
  joins directly. Coach: Team Members shows "Asking to join" with
  Approve/Decline, Home's team row an "N asking" badge
  (`JoinRequestBadges`). Family: Home's My Teams shows "Waiting for the
  coach" with Cancel (collection-group `joinRequests.uid`, index in
  firestore.indexes.json). New family codes carry `teamName`. The
  family's phone reacts at once (`JoinRequestWatcher`, 2026-12-03): it
  watches its own member doc and request per waiting team - approved =
  Home reloads its teams, declined = the row goes. Rules
  tests J1-J9 (joinRequests.test.mjs); teamSchedule R3/R4 now expect a
  request. Rules + the `joinRequests.uid` index DEPLOYED 2026-12-03;
  older builds' Family join now fails (intended).

- **Every invited member (Scheduler or Family) sees the team like their
  own, view only** (user's calls): listed under Home's My Teams marked
  "Joined · Family/Scheduler" (`joinedTeamRow`, even with no team of
  their own - it used to say "not on any teams"), opening the same
  `TeamRosterView` with no edit controls, per-player Pitching / Hit &
  Field buttons, Team Batting / Fielding, and a **Games** section: the
  creator's tracked games for the team (either side), each opening
  `JoinedGameView` - pitch cards with Replay. Their players are in
  Home's Players list (`JoinedPlayerStatsHub`, no edit actions).
- **Only the creator's games, and stats from this team's games only**
  (JoinedTeam.swift: `JoinedTeamRules`, `TeamGamesSource`,
  `loadJoinedTeamGames`). The stats screens take `gamesSource:` and then
  read `users/{creator}/games/{id}/pitchEvents` (+ runnerEvents), never
  /pitchers or /hitters, which stay owner-only.
- **Rules: JOINED TEAM VIEW** in `users/{ownerUid}/games/{gameId}` - a
  member of the game's `teamId` or `awayTeamId` reads it (and its
  pitchEvents / runnerEvents) when the game's owner created that team.
  Read only. Rules tests: `rules-tests/tests/joinedTeam.test.mjs`.
  Rules DEPLOYED 2026-12-02 (R10-R11 needed no rules change).
- A member never runs the roster backfill (`ensureTeamPlayerHasPitcherAndHitter`).
- **The coach's tracked games are on the member's Home Games list too
  (2026-12-10)** - before, only the team page had them, so a coach game
  with no schedule entry (W 14-5 vs. Hawks) never reached Home. Rows are
  `HomeGameList.Item.coach`, loaded by `loadJoinedCoachGames`
  (SettingsView) and filtered by `HomeGameList.coachOnly`: once each, no
  archived, and none whose `scheduledGameId` is already a listed entry or
  a game this user tracked (the entry / your own game is the row then -
  never matched by date). A tap opens `JoinedGameView`; no Add final, no
  Start Tracking. Not on the Next tile. Tests: HomeCoachGamesTests C1-C5,
  HomeCoachGamesUITests C6.
- **A parent's own games blend in, on their phone only (2026-12-02,
  user's choice C)** - TeamStatsBlend.swift. In a game both tracked
  (paired by `scheduledGameId`, never by date) the child's batting,
  pitching, running and own fielding line come from the parent's game,
  everyone else's from the coach's; team fielding totals stay the coach's
  (`FieldingLedger(childOnly:)`). A game only the parent tracked counts
  whole. The child = **My Players** (`MyPlayersStore`,
  `users/{uid}/meta/myPlayers`, team -> roster row ids); none picked =
  the coach's game wins. Stats say "Includes N games you tracked"; the
  roster's Games marks the parent's "Yours". It all rides
  `TeamGamesSource.mine` (`TeamGamesSource.joined`).
- **Tracking a joined team's game uses THAT team (2026-12-02, device
  video: a Reds game showed "Knights 16U vs. Sycos" with the parent's own
  Knights pitcher)** - JoinedTracking.swift. The tracker looks team names
  up with `loadMyTeams(includeJoined: true)` and never keeps the last
  game's name; `pitchers` is `ownPitchers` + the joined team's roster
  pitchers (`joinedTeamPitchers`, records the coach owns - picking only);
  our side's pitcher must be on that roster (`pitcherBelongs`); no "New
  Pitcher on Reds" and no roster backfill (the coach's roster). A game
  from an older build gets `teamOwnerUid` filled in on load. Home's rows
  read "Reds vs. Sycos" (`JoinedTracking.matchupTitle`, joined teams too).
- **Quick lineup** (Set Opponent's top button, any game): a real opponent
  team named from the game, our designation (else the game's season),
  number-only batters #1-#9, all in the lineup - so each side shows only
  its own batters (a bare number shows on both). Start Tracking on a
  joined team copies the coach's lineup when he started the same
  scheduled game (`seedFromCoachLineup`: our order + positions; his
  opponent numbers become the quick opponent). Matched by schedule entry,
  never date. `-UITestJoinedGame` seeds Reds (coach's) vs. Sycos.
- **A family's joined-team game is Track Game only** (user's call,
  2026-12-02): created as `.scout`, opened as Track Game
  (`JoinedTracking.trackingMode`), no Call Pitches in the Key menu, and
  never the key question (`TrackerKeyRules.showsKeyReminder(joinedTeamGame:)`).
  The opponent's roster always counts as pitchers in the picker
  (`gameRosterPitchers`), so a quick lineup's batters can pitch.
- **Start Tracking on a joined team keeps the team** (it used to clear
  `teamId`) and sets `Game.teamOwnerUid`; the tracker then never writes
  the coach's /pitchers or /hitters copies
  (`TeamStatsBlend.writesCareerCopies`). Rules tests R10-R11. Planned
  next: My scoring (per-play + where my child played), a live position
  heads-up to the scorer, My Circle.
- `-UITestJoinedTeam` opens a Family's view of a coach's team in memory;
  with `-UITestHomeSchedule` it's on Home's Teams list instead.

## Home's Games and Teams (2026-11-24, second pass)

- **Games + offers Game / Tournament / Pitching Practice Session**
  (`AddGameCard.NewKind`, segmented `newGame.kindOfNew`). A Game asks for
  everything (type, teams, time, arrive by, where, field, notes -
  `NewGameDetailsFields`); for one of your teams you schedule for it also
  writes the team-schedule entry with the same id-link
  (`NewGamePlan.make`, `Game.scheduledGameId`). Tournament opens the
  Tournaments screen on a new tournament for the picked team.
- **One Games list** (`HomeGameList.items`): tracked games and scheduled
  ones (team single games, own, team AND followed/shared-link tourney
  games - `TourneyStore.followedTourneys`) together -
  upcoming soonest first, then past. Third line = the tourney's name or
  Friendly/Scrimmage. An upcoming game opens `UpcomingGameCard` (Start
  Tracking / Edit / Open Tournament); Start Tracking on a scheduled game
  makes the Game (`NewGamePlan.game(from:)`, stats question first for
  Friendly/Scrimmage) and opens it. Game now has optional `arriveAt`,
  `venue*`, `field`, `notes`.
- **The Tourney Info button is gone**: a trophy (`TournamentsButton`) opens
  the Tournaments screen (Our Tournaments, Scouting, Shared with Me).
  Your Teams / Join a Team moved to Home's Teams: joined teams list under
  My Teams and open their team page (Leave Team is there); Join a Team is
  in the new-team card.
- **Teams: My Teams on top, Opponents below** (`TeamSides`): your move
  wins (long press → Move to …, `users/{uid}/meta/teamSides`); else picked
  as Our team → yours; made from the Opponent picker
  (`markMadeAsOpponent`) or only ever an opponent → Opponents; else yours.
- `-UITestHomeSchedule` seeds Home (signed out) with teams and games;
  `-UITestTeamPage[Edit]` opens a team page in memory.

## Each pitcher's key, remembered (2026-11-22)

- `TrackerSelectionMemory.keyChoices` (per game, this phone): "nokey" or
  "key:<id>" per pitcher. A side switch clears the pitcher and puts the
  other side's back with no "previous" - that used to count as a pitching
  change and bring the No Key pop-up back every half inning. Now
  `TrackerKeyRules.planForPitcher` restores a remembered choice silently
  and asks only a pitcher with none; a same-side replacement forgets the
  replaced pitcher (`replacedPitcher`). Choices are saved from the pop-up
  and the Key menu (`ui.noKeyChosenCount`, `applyTemplate(.user)`).
- `-UITestKeyMemory` turns the memory on in the demo, with a Hawks
  pitcher on the other side.

## The Guide (2026-12-05)

- **Account → Guide** (also the sign-in screen, the game's Key menu and
  the assistant's mode menu - `GuidePresenter`) replaced Learn PitchMark;
  the tutorial videos were removed (UI had changed, -91 MB).
- **Every word is in `PitchMark/Guide/Guide.json`**: articles, Start
  here, role paths ("I'm a..."), categories, the "What does this button
  do?" screens and search synonyms. Screens (`GuideViews.swift`) name no
  feature. Model + search: `GuideContent.swift`.
- **A feature change updates its article** (and its `verified` date).
  `GuideTests` fails when an article's `codeNames` vanish from the source,
  an id it names is missing, an icon isn't an SF Symbol, or a retired name
  (Learn PitchMark, Tourney Info, Highlight Reel...) creeps back.
- **`"draft": true` is a hidden, reserved slot** - the `subscription`
  article waits there for the new subscription model (user, 2026-12-05).
  Drafts are never shown or searched and can't be in Start here or a role.
- **A screen's "?" is `GuideLink(article: "id")`** (phase 2, ten
  screens: result sheet beside Refresh, review header, lineup sheet's
  Order row, Track Game estimate panel, Invite Assistant, half-inning
  card, clip review panel, Team Members, Final Score, practice setup).
  `compact: true` (32 pt) where a row mustn't grow; the result sheet's is
  an overlay so the sticky bar's math is untouched. Every Guide page has
  Done - a "?" opens straight on an article with no front page behind it.
  Screenshots are phase 3. PM Display has a no-op `GuidePresenter`
  (PitchMarkDisplay/GuidePresenter.swift) because SignInView is shared -
  there is no `DISPLAY_APP` flag, despite the old `#if`.

## My Kid ♡ (2026-12-05, reworked 2026-12-06)

- **A ♡ at the front of each roster row marks "my kid"** - your own team
  or one you joined (`myKidHeart`, TeamRosterView). The separate My
  Players row and sheet are gone (user: "confusing"). Filled ♡ + "My
  Kid" under the name; the first ♡ on a phone explains it once (Got It /
  Unmark, `myKid.explained`). UI tests pass `-myKid.explained NO`.
- Same private store as before (`MyPlayersStore`, `users/{uid}/meta/myPlayers`,
  only this account reads it). Families: it drives the stats blend as
  before. Everyone: the kid comes first in game recaps with a ♡ on their
  lines, and a feed's "Only my players" starts on them
  (`GameFeedRules.startingMyPlayers`: those in this game's lineup; a pick
  already made for that feed wins) with "Starts with your ♡ My Kid
  checked". It never changes a feed's scope or anyone else's view.
- The store also saves the kids' Hitter ids (`hitters` beside `teams`) so
  a feed needs no roster load; picks saved before 2026-12-05 have none
  until the ♡ is tapped again. Guide article: `my-kid`.

## Sign card editor with a hardware keyboard (2026-12-05)

- Picking a cell scrolls its text box, B F N and Quick Fill above the
  Add to Quick Fill bar (`revealCellEditor`). iOS only does that for the
  on-screen keyboard; with a hardware keyboard (iPad, or the simulator
  with Connect Hardware Keyboard on) the field stayed under the bar.
  That's also why three SignGridUITests failed on this Mac.
- `-UITestFinalScores` moves the sample tourney two days ahead: its 1 pm
  game turned past every afternoon and broke the Scheduler test.

## Game screen layout (2026-12-08, user's redesign)

There's more time between pitches than on them, so the zone is secondary.
TrackerLayout.swift holds the new pieces (small top-level views - the
tracker's own type is at the stack limit) and the width math (tested).
- **Nothing scrolls the whole screen** (except a phone shorter than the
  16e - see Batting / Spray below), and nothing sits under the tab bar:
  `trackerScrollOrPractice` is the fixed layout (practice keeps its own).
- **Top row:** matchup (`TrackerMatchupTitle`, moved out of the zone card)
  + Key menu (or the assistant's mode menu).
- **Left column** (84 pt, only with a game open): Switch, the batters
  (`JerseyCellView` 64 x 46 with the last name under the number -
  `TrackerLayout.batterLastName`, none for "#12"), PITCHING + the pitcher
  (`ColumnPitchingHeader`), one **Stats** button, Map / gear at the bottom.
- **Right column:** the chips card, **Game | Zone** (`TrackerViewToggle`,
  `tracker.view`), then the zone with the **Game panel drawn over it**
  (`TrackerColumns`) down to the tab bar. `ui.zoneInFront`: a chip tap
  brings the zone forward; `persistPitchEvent` puts the panel back unless
  the coach picked Zone (`ui.zonePinnedByUser`). The panel steps aside for
  a clip's pitch mark. On the **Cards** tab the panel spans the whole
  screen (the cards don't fit the column); its width is reported as the
  columns' so it never shifts the layout.
- **The panel's rows stack to fit** (`ViewThatFits`: header, inning
  circles in two rows, B/S/O, runners, score) - same controls, same sizes.
  **Never shrink it with `scaleEffect`**: it drew right but sent taps to
  the wrong control (2nd base opened 3rd).
- **Stats** opens `GameStatsAndSummarySheet` (Pitcher | Game).
- **Second pass (same day):** Switch reads "1/2 Inning" and is as tall as
  the chips card (`TrackerColumns.topLeft`, measured), so the batter list
  starts level with Game | Zone. "Saved · Undo · Edit" sits on the Game |
  Zone toggle (always in view). The Game tab: score + **Pitches** (a
  toggle; identifier "Cards") centered on top - the count box is gone; tap
  the score for the − / + popover (`ScoreEditorPopover`); innings on one
  row (scrolls sideways); count, runners and clips each in a
  `GamePanelSection` box; the clip chips wrap (`ClipChipFlow`). UI tests
  reach the count panel through the toggle's Game segment.
- **The runner diamond's bases are 42 pt apart** (40 pt tap squares): at 30
  pt a tap on 2nd's middle reached 3rd. Keep them from overlapping.
- The Saved bar sits just under the Game | Zone toggle when the Game
  panel is in front, and under the zone when the zone is (`toastTop`) -
  over the toggle it swallowed Zone taps, over the zone it hid the top
  row of spots. Calling a pitch from the heat map brings the zone
  forward (`beginCallFromHeatmap`), like a chip tap.
- UI tests: `pickChip()` re-picks a chip (that's what brings the zone
  forward without pinning it); `app.showZone()` / `showGamePanel()` use the
  toggle. "Game" is also the tab's name - use `app.tabBars.buttons["Game"]`.
  `TrackerLayoutUITests` (T2-T5), `TrackerLayoutTests` (T1).
- The no-game screen has no left column (no batters); the 16e looked
  "cut off" there but fits with a game open.
- The tracker ignores the keyboard's safe area (`ignoresSafeArea(.keyboard)`):
  a fixed layout would otherwise squeeze when any keyboard shows. UI tests
  that type in a sheet wait for it to stop moving before tapping (Pinch
  Runner's Add missed while the sheet rose for the keyboard).

## Game panel round (2026-12-09)

- **Clips sit at the bottom of the Game panel**; inning, count and
  runners scroll above them only when they don't fit (`ProgressGameView`).
- **The runners card is a small field** (`RunnersFieldLayout`,
  TrackerLayout.swift): bases plus each fielder's number at their
  position, from `currentDefense` (the pitching team's linked players);
  faint position names where nobody's placed; outfielders pulled in
  close (user's call). Numbers take no taps - only the bases' 44 pt
  squares must stay apart.
- **Fielders** on that card opens `FieldPositionsView` for the team in
  the field (`FieldersPresenter`), the same map and `saveFieldPositions`
  as the lineup sheet's field icon.

## Under the zone, opponent No Key, batter flash (2026-12-09)

- **The first switch to the opponent pitching assumes No Key**
  (`TrackerKeyRules.asksOpponentKey`, `OpponentKeyPromptPresenter`): a
  card with a big OK and a small Use a key, once per game (memory
  `opponentKey`, this phone), Call Pitches only. After OK the
  opponent's new pitchers start on No Key with no pop-up
  (`remindsNewPitcher`); after Use a key they're asked as before. Our
  side is unchanged.
- **Under the zone card** (ZoneFooter.swift, `TrackerColumns.recent` /
  `bottomBar`): the current pitcher's last 10 in this game as strikes /
  balls (`inferredPitchResultType`), their last five as small zones
  (oldest left, newest outlined; placed like the heat map -
  `displayLocation` - so a lefty's pitch sits where it was tapped) with
  "3:06" times (each small zone taller than wide, ball area faint red,
  strike box faint green); the **game clock** centered in the room left
  below. The count ("Balls 2  Strikes 0  Outs 1", small words, big
  numbers, `ZoneCountLine`) sits in the zone card's empty bottom,
  under the lowest ball spots, and takes no taps. The Saved bar sits
  over the strip.
- **The game clock counts DOWN from a time limit** (`GameClock`,
  default 1:30, the last limit used is the next default). Tap it: ± 1 / 5
  minutes, Started at (the umpire's start time), the limit, Pause /
  Resume, Reset; the editor says "left", then "over" once time is up.
  Per game, on this phone only (`GameClockStore`, user's
  call: no sync). It never starts by itself.
- **A new batter flashes the selected batter-side button**
  (`BatterSideOverlay.flashCount`, `ui.batterFlashCount` from
  `selectedBatterId`).

## Batter button badges (2026-12-10)

- Each at-bat button (now 64 x 60) shows the batter's **average for their
  team this season** top-left (".355", "1.000", "NA" with no at-bats or no
  roster record) and **this game's H-AB** top-right ("1-1") -
  `BatterBadges` (BatterTools.swift), drawn by `JerseyCellView(topLeft:
  topRight:)`. **The season is the team** - every team is made with its
  season and year, so all of the team's games count (minus games left out
  of stats). A first try cut by calendar season and turned every average
  to NA in December for a fall team. The team's other games load once
  per game (`loadSeasonBatting`, from `loadSideContext`); the open game's
  pitches come live. Badges rebuild when the pitches, lineup or links
  change (`batterBadgeInputs` -> `rebuildBatterBadges`), never per render.
- The button's texts carry its identifier (`atBat.N`) in UI tests.

## Batting / Spray beside the clock (2026-12-10)

- BatterTools.swift: **Batting** and **Spray** sit either side of the game
  clock; each opens this game's batters (sheet-hosted List, team at bat
  first, batting order - `BatterTools.entries`). Batting opens Player
  Stats (`HitterStatsView`, This Game); Spray opens this game's spray
  chart (`GameSprayChartSheet`, `BatterTools.gameEvents`: their lineup
  spot, else jersey on older pitches). A bare number has Spray, not
  Batting. The list closes before the next sheet opens (onDismiss).
- **Player Stats rows read value then full name** (2026-12-10,
  `StatLineRows`: ".334  Batting Average", no abbreviations, no gap);
  identifiers keep the short names (`hitter.row.AVG`).
- **Player Stats is a table now** (`statLineTable`, was a tile grid) and
  its **heat map has a Game picker** (`BatterTools.heatmapGames` /
  `defaultHeatmapGame`: games with their pitches, newest first, starting
  on the current game, else the most recent). It changes only the heat
  map.
- The side buttons drop their icons when the row is tight (16e).
- **A phone too short for the game screen scrolls** (`FitOrScroll`,
  `TrackerLayout.minimumGameHeight` = 714, the 16e's height - the
  smallest that fits). 16e and up lay out exactly as before; an iPhone SE
  scrolls to the bottom row (`tracker.scroll`, ShortPhoneUITests).
  `TrackerLayoutUITests`' fit test skips phones that scroll.

## Opponent teams, quick lineup, pitcher memory (2026-12-09)

- **An opponent's team screen grays the coach-only sections**
  (`TeamScreenRules.coachOnlyLocked`, QuickLineup.swift): Team Schedule,
  Sponsors, Trading Cards, Members, Followers and the ♡ hearts, with a
  note; "opponent" is Home's My Teams / Opponents (`TeamSidesStore`).
  Moving the team to My Teams opens them. `-UITestRosterOpponent YES/NO`.
- **Quick lineup #1-#9 for a team that already exists**
  (`QuickLineup.missing`, `AuthManager.addQuickLineup`): the roster's Add
  Player section, and the game lineup sheet's opponent column when none of
  that team's own players are in the game or on its bench (bare numbers
  in the column don't count) - adds number-only players and puts them in
  the batting order (`fillQuickLineup`).
- **Only the coach's own pick is a side's remembered pitcher**
  (`SidePitcherRestore`, `TrackerSelectionMemory.notePitcherOnButton`:
  `.picked` writes; `.offSide` and `.restored` never do;
  `applySelectedPitcher(byUser:)`). Two bugs: taking the other team's
  pitcher off saved "nobody", and the launch-time "last / first pitcher"
  pick saved over the opponent's pitcher after a force quit. In a game
  that launch pick is gone; `reconcilePitcherWithSide` puts each side's
  pitcher back (remembered, else P) once the opponent's pitchers are
  known (`ui.awayPitchersLoadedGameId`), and again when rosters or the
  pitcher list load. The demo can't exercise the launch path - check a
  force quit on a phone.
- **Key choices follow the same rule (K2, 2026-12-09):** only the coach's
  own pitching change forgets the replaced pitcher's key
  (`replacedPitcher(byUser:)`); the "No key for..." pop-up is only for the
  coach's own pick - a pitcher the app puts back with no remembered key
  is `.quiet` (own linked key, else No Key). Keys the app puts back
  (`TemplateSelectionSource.restored`) are never saved as a pitcher's
  choice. A load-time swap had made the opponent's #5 "replace" Kenzie
  and forgot her key.
- **The pitcher already on the button gets their remembered key**
  (`keyForPitcherOnButton`, `applyRememberedKeyForPitcherOnButton`): a
  game opens on No Key and only a pitcher *change* restored a key, so a
  force quit brought the same pitcher back on No Key until a side switch.
  Runs at the end of `applyStoredSelections`, on `.keep`, and in
  `reconcilePitcherWithSide`.

## Heat map and Send Clips fixes (2026-12-08)

- **The heat map places each pitch by its own batter's side**
  (`StrikeZoneHeatmapView.displayLocation`): it's drawn as the game screen
  draws a righty (Out left, In right), so a lefty's In/Out are swapped -
  before, a lefty's outside pitch showed inside. Tap spots are named for
  the at-bat batter's side; the at-bat map shows "Bats Left/Right" and
  opens on All pitches.
- **Send Clips lists everyone on Quick Send** (`ClipSendQueue.sendMessages`):
  a person added after clips were recorded gets this game's clips they
  haven't had (`isCatchUp`; `markSent` adds them to the clip). Before, only
  people a clip was recorded for appeared.
- **Who Gets Clips: a name opens its own Edit sheet** (`QuickSendEditSheet`);
  the Add form only adds. Tapping a name used to turn the form into Edit
  for that person, so the next "new" person overwrote them.

## Known open items

- **`atBatPulse` re-renders the whole tracker every 0.8s** when no batter is
  selected. Real performance defect, not yet addressed.
- `atBatCountCacheByBatter` is retained deliberately — it is not dead code.
- **Mixed-version live sessions still carry the old bugs.** An App Store build on
  either side of a room behaves as before: an old *partner* writes hits/walks
  without bumping `progressRevision` so the owner ignores them, and an old *owner*
  mirrors each event only once so partner edits never reach the permanent record.
  Neither is a regression — don't read a failed two-device test as one when a
  device is on the store build.

## Working agreements

- The user commits and pushes from Xcode. Don't push.
- Prefer one conversation per task, ending at a verified build + commit.

## Clip sharing and cost guardrails (2026-11-24)

- **The plan is the brief's "Discovery and plan" tab** (Claude Doc, link in
  memory). Phases 6-8 (cloud clips, full-game video, content safety) stay
  off until the release gate: legal review, Android, known-team beta.
- **Flags live in `appConfig/flags`** (no app writes; rule added, not yet
  deployed). `AppFeatureFlags.releaseGateCleared` / `releaseGateCleared` in
  `functions/src/guardrails.ts` keep gated features off in code whatever the
  doc says. Interim sharing is on unless the doc turns it off, and survives
  the kill switch (it's on-device). Keep the Swift and TS limits identical.
- **The clip row is a permanent row under the Score stepper row** (US − 0 + Score − 0 + THEM) on the game
  screen, inside the tracker's scroll (user's call, `GameClipRow`). Tried
  and dropped: the tab bar's `tabViewBottomAccessory` (a full-width row,
  too much room) and a floating expandable dock. `GameClipBarModifier` (on
  the TabView, owns the sheets) and the row share `GameClipUI`. Clip opens
  the camera in `gameClipMode` (60 s auto-stop, Discard & Restart, no
  stills); the clip is a Moment with the game context, queued for the
  picked Quick Send chips (none = Just me). The queue is on the phone; the
  list is at `users/{uid}/meta/quickSend`. Sending is one Messages sheet
  per person - iOS never lets an app send by itself.
- **Pitch calls are on every pitch** (`calledPitch`, `codes`, `templateId`,
  `catcherEstimate`) and in the live room, so followers (phase 4) must
  only ever read an outcome-only copy, never `/liveGames` or game pitches.

## Game feeds (2026-11-24, clip brief phase 4)

- **Followers are never team members.** They live in
  `teams/{id}/followers/{uid}` (pending until the creator approves),
  joined with the team's reusable follower code (`followerInviteToken` on
  the team; roles `["follower"]`, multiUse). Membership opens the roster,
  card sets and team tourneys, so keeping followers out of `members` means
  none of those rules changed. A member doc can never carry `follower`.
  `GameFeedService.join` routes a follower code; every other code still
  goes through `redeemTeamInviteToken`.
- **One feed per scorer per game**, `gameFeeds/{gameKey}_{uid}`. The game
  key is the team schedule entry id, else `game-{gameId}`. Official = the
  team's creator; personal = any member. Audience team / approved /
  nobody; scope everything / my players (the picked hitter ids stay on the
  phone); last names off by default.
- **HIGH RISK: feed events are outcome-only.** `GameFeedRules` builds them
  (GameFeed.swift); `GameFeedEvent.allowedKeys` must match the events rule
  in firestore.rules - `GameFeedTests` reads both. Never copy a PitchEvent
  field into a feed without adding it to both, and never a call, code,
  key or estimate. Followers never read /liveGames or game pitches.
- **HIGH RISK: a feed never empties because the scorer's phone did.**
  Closing or reopening a game briefly empties its pitch list; reading that
  as "every pitch undone" wiped followers' feeds (2026-11-24). Now: no sync
  with an empty list; only plays the *last sync this session* wanted may be
  deleted (an undo); never more than `GameFeedRules.maxDeletesPerSync` (3)
  at once. The follower keeps what's on screen if its listener errors.
  Changing a feed's scope to "my players" therefore leaves earlier plays up.
- Each play keeps the board from when the scorer's phone first saw it
  (`GameFeedRules.boards`, floored by the previous pitch + this pitch's
  outs/runs) - the board moves just BEFORE the next pitch arrives, so
  refreshing the newest pitch put the next pitch's out on it. Plays that
  made an out show red (`GameFeedRules.outPlays`).
- The result sheet's scroll view is `result.scroll`; UI tests find it by
  that, never "the last scroll view" (the clip row has one too).
- `GameFeedWriter` (the scorer's phone) diffs the game's pitches against
  what's written: new and edited pitches are set, undone ones deleted, the
  inning a pitch was first seen in is kept. `GameFeedWriterHook` drives it
  from the tracker; its signature string is only built while a feed is
  attached.
- Screens: the Key menu's (or the assistant's mode menu's) Game Feed…
  (`GameFeedMenu`, `GameFeedPresenter`, 2026-12-09 - was a button on the
  clip row) opening `GameFeedSheet`, Team Members →
  Followers (`TeamFollowersSection`, its share sheet goes through
  `TeamMembersModel.shareItems` - no sheet on a List section), Home →
  Teams → Following (`FollowedTeamsSection` → `FollowerTeamFeedsView` →
  `FollowerGameView`). All behind the `gameFeeds` flag (off by default).
- **A follower finds their teams with a collection-group query**
  (`followers` where `uid ==` me), which needs the `followers.uid`
  COLLECTION_GROUP override in firestore.indexes.json (deployed
  2026-11-24). Without it the query fails quietly and Following never
  shows - the first two-phone test hit exactly that.
- **Following (2026-12-03):** `FeedFollower.id` is team + uid (it was the
  uid alone, so every followed team's row shared one identity and rows
  stuck). A followed team you're also a member of isn't listed under
  Following (`FollowingRules.listed`). A waiting follower can Cancel; a
  followed team's game list has Stop Following (⋯, confirm at the sheet
  root) and folds games older than 3 days under Earlier games
  (`FollowingRules.split`).
- Rules tests: `rules-tests/tests/gameFeeds.test.mjs`. Rules DEPLOYED 2026-11-24; `appConfig/flags` has `gameFeeds: true` (set with `functions/scripts/setAppFlags.js` - also the kill switch: `killSwitch=true`).

## Play animation in the feed card (2026-11-25)

- **Drawn in code, not Rive** (user's call after trying the Rive editor):
  `PlayAnimationPlan` (pure math: ball path by type, runner routes along
  the base paths, timing) and `PlayAnimationView` (draws over FieldImage2),
  PlayAnimation.swift. Positions are 0-1 of the field picture - the same
  space as the result sheet's tap (`battedBallTapX/Y`) and
  `BasesFieldLayer.normalizedPoint`.
- The feed event carries `spotX/spotY` (only for a Field or HR tap),
  `ballType` (from the descriptor's Grounder/Line/Fly/Pop/Bunt, or hr) and
  `moves` (`{f, t}` bases only, at most 4). All four are on
  `GameFeedEvent.allowedKeys` and the events rule.
- In a follower's card it plays once (the newest play when the game opens,
  then each new arrival), then back to the text; the ▶ beside the result
  word replays it. Balls, strikes and fouls never animate. Reduce Motion
  shows the last frame.
- `-UITestPlayAnimations` shows sample cards; add
  `-UITestPlayAnimationsFrozen` for each play at 30/65/100% - use it for
  screenshots, the live animation is over before a UI test can capture it.
- **Every runner on base is drawn** (2026-11-25): the feed's `moves`
  lists runners who held too (from == to, from `basesBefore`), so a
  runner standing on 2nd doesn't vanish. Runners run at one speed
  (`secondsPerBase`, distance-based, slow out of and into the base) so a
  batter circling the bases never laps the runner ahead.

- **The bases after each play sit in the middle of the feed card
  (2026-11-28, `FeedBasesView`)**: the infield cropped from FieldImage2,
  a dot per occupied base, read from the play's `moves` (every runner is
  listed, held ones too - `GameFeedEvent.basesAfter`). Pinned beside the
  board column so it's in the same place on every card.
- **Base-running plays are fed (2026-11-28)**: steals, caught stealing,
  pickoffs, advances and pinch runners become kind "runner" events
  (`GameFeedRules.event(from: RunnerEvent ...)`, id `runner-<id>`),
  merged with the pitches by time for the board, and they animate. No
  rules change - the events rule limits fields, not kinds. Older follower
  builds label them "In Play".

## A hit nobody placed (2026-11-25)

- **Hit or Safe + a fair-ball tap puts the batter on 1st** without a base
  tap (`PlayDraft.impliesBatterOnFirst`, `placeBatterOnFirstIfImplied` in
  PitchResultsSheetView): a single, or ROE with Error on
  (`impliedFirstBaseCredit`); forced runners move up through the normal
  `batterBaseChanged`. Fires on the field tap, the Hit button, Safe, and
  once more at Save (applied immediately there - Save can't wait for
  onChange). Before this, a hit with a runner on 1st saved with nobody
  moving.
- After an automatic placement, the first tap on that base confirms it
  instead of taking the batter off (`batterAutoPlaced`); later taps work
  as before. Non-forced runners are never guessed.

## Pitch Replay in the feed (2026-11-27)

- **An at-bat replayed on the coach's grid image, pitcher's view, for
  feed followers** (user's call: this part is for the remote follower;
  the coach's own at-bat replays from the pitch cards come next).
  Rules: `PitchReplay.swift` (17 spots, result, at-bats, counts, filters,
  feed facts); motion: `PitchReplayMotion.swift` (ported from the
  approved prototype - its geometry and timing are the spec); screen:
  `PitchReplayView.swift` (Core Graphics inside a Canvas). Grid image:
  asset `PitchReplayGrid`, drawn unaltered. PitchMark only.
- **Feed events now carry where the pitch went** (user approved
  2026-11-27, reversing the old "no location" rule): `zone` (one of 17
  ids), `hand` R/L, `result` (ReplayResult), `balls`/`strikes` BEFORE the
  pitch, `atBat` (first pitch id). Still never the call, codes, key or
  estimate - `zone` is read from `PitchEvent.location` only. Worked out on
  the scorer's phone from every game pitch (`PitchReplayRules.feedFacts`),
  so "my players" feeds still split at-bats right. **The rules must be
  deployed before an app build that writes these, or every feed event
  write is refused.** Deployed 2026-11-28.
- The image as drawn is a RIGHT-handed batter (on screen right, "In" on
  the right). A lefty mirrors the image and redraws each circle unmirrored
  at its mirror spot - lettering is never reversed. Motion is computed
  with the batter on the left (`motionX`) and mirrored back.
- The recorded result decides bat and ball, never the location; the ball
  always reaches the spot first. Contact puts the sweet spot exactly on
  the ball at all 17 spots, both hands (a test checks it). Timeline ms
  play at 1.75x: 171 ms flight, 686 ms glow, 857 ms pitch, 286 ms gap.
- Count before = the previous pitch's stored count (the tracker's own,
  with the coach's fixes), else `AtBatCountRules`. An at-bat ends on
  `atBatEnd`, a ball in play, or another batter's pitch in between.
- Sport isn't in the data: a Baseball/Softball picker on the screen,
  remembered per phone (`pitchReplaySport`, softball first).
- **In the feed card, the pitch plays inline** as a play arrives (and
  the newest when the game opens), through the same auto-play as the
  field animation: pitch first (`FeedPitchAnimationView`, after
  `inlineSettle` 0.7 s so the row has opened), holds on its
  ring, then the batted-ball animation if the play has one. The Pitch
  button opens the whole at-bat; the sheet waits `sheetSettle` (0.55 s)
  for its slide-up before the first pitch (user, 2026-11-28).
- **The coach's cards have it too (2026-11-28, CardReplay.swift)**: a
  Pitch button on every game pitch's card opens all of that batter's
  at-bats in that game (AB 1, AB 2 ...), and the pitch just saved plays
  inline on its card once (pitch, then batted ball). A card's pitch is
  turned into the feed's own event (`CardReplayRules.feedEvent`), so it
  plays what the follower sees. The card view (shared with Display)
  reaches it only through the `pitchCardReplay` environment value, set by
  `CardReplayPresenter` on the game tab - the Display never sets it.
- `-UITestPitchReplay` (+ `-UITestPitchReplayLefty`,
  `-UITestPitchReplayFrames` for stills before/at/after contact).

## Game setup round (2026-11-29)

- **Teams screen:** Roster, Show Removed and Add Player are on top; the
  buttons say "Fielding Stats" / "Batting Stats".
- **New-game team menus group by Teams-list side** (`TeamPickerOrder`,
  HomeGames.swift): Our team = My Teams then Opponents, Opponent = the
  reverse, each by name. Callers pass `mineTeamIds`
  (`TeamSidesStore.mineTeamIds`); nil = one list.
- **`saveGame` keeps a new game's lineup** (`AuthManager.gameForSave`).
  It used to empty `jerseyNumbers` on every new game - which threw away
  the starting lineup (everyone landed on the bench, found on device
  2026-11-29) and a lineup scanned on the new-game card. The tracker's
  own New Game now starts from `[]` instead of copying the open game's.
- **A new game starts with everyone in it** (`NewGameLineup`,
  NewGameLineup.swift): both rosters' active batting players, by jersey,
  written into the Game *before* its first save
  (`AuthManager.fillNewGameLineup`) - never added by the tracker later,
  which would race its lineup load. All three create paths go through it
  (Home's card, Start Tracking, the tracker's own New Game). The first
  open on this phone opens the gear sheet (`markOpensLineup` /
  `takeOpensLineup`).
- **The game's pitcher picker is team-scoped** (`PitcherPickerScope`,
  `PitcherTeamScope` on `PlayerPickerSheet`): Pitchers / Players of the
  pitching team, or All Teams' Players for a sub. Its "New Pitcher on
  X" is a compact capsule (`compactTopActions`).
- **Chosen pitchers belong to their side** (`TrackerSelectionMemory.chosenPitcherIds`,
  `SideScope.pitcher(chosen:)`, tracker's `pitcherBelongs`): a sub, or
  whoever was put at P, passes the side check, so a side switch brings
  them back instead of clearing them. Use `pitcherBelongs`, not bare
  `SideScope.pitcher`, in the tracker.
- **Picking a pitcher puts them at P (2026-12-10)** - the other way
  round (`PitcherPositionRule.placingPitcher`, `placePickedPitcherAtP`):
  only the coach's own pick, only if they're in this game's lineup for
  that team; the team's old P loses it; saved through
  `saveFieldPositions` (room + game, not-batting kept). UI test flag
  `-UITestPitcherToP` (the demo's picker lists only a signed-in account's
  pitchers, so the test picks through `choosePitcherForActiveSide`).
- **Putting a player at P installs them** (`PitcherPositionRule`,
  `installPitchersPlacedAtP` from `saveFieldPositions`): remembered as
  that side's pitcher, applied now if that side is pitching; a side
  switch with nobody remembered falls back to the team's P. A partner's
  P change arriving through the room (`applyRoomLineup`) doesn't install.
- **Result sheet:** Fielded by sits between the count and the field,
  always shown, grayed (`fielding.inactive`) when nothing needs
  crediting, chips in a 5-column grid. Refresh is under the field
  (`result.refresh`). The stage label and the outcome row's arrow are gone.
- **Fielded by hints** (`FieldingSuggestion`, FieldingPlay.swift):
  nearest position to the field tap (spots from `FieldPositionsView.spots`
  mapped into FieldImage2 space), played out on the outs - ground ball
  fielder → 1B, caught ball alone, force to the coverer (6-4 / 4-6), DP
  through the pivot. **Hints only (user's call): the coach taps one to
  use it; never fill the answers yourself.** Chips show who plays each
  position (`defense:` on the sheet).
- **UI tests tap the result field with `tapField(at:scrolling:)`**
  (PitchMarkUITests/FieldTap.swift), which scrolls the *point* clear of
  the sticky bar, at (0.40, 0.40) - shortstop area, fair. 0.62 is beside
  the plate (foul) and 0.48 is inside the 3rd-base bag's tap area: the
  bags swallow field taps near them even in the spray stage (existing
  behavior, not changed).
- **Lineup sheet Select mode** (`LineupBatchSelection`, CalledPitchRecord
  .swift): Select → check players in the game and on the bench (All /
  None per list) → "Bench N" / "Put N In Game", one lineup write each way
  (`benchBattersFromDetail`, `putBenchPlayersInGame`,
  `persistLineupRemoval(cellIds:)`). A bare number can't be checked (it
  has no bench). Plain taps outside Select still only *view* a player.
  `-UITestBench` seeds Hawks #21-24 (two in, two benched; rosters are
  never reloaded under it).
- **The pitcher picker's scopes are separate pills** (`PitcherScopeChips`)
  - in one segmented capsule they blended together (user).
- **Pitch cards have one Replay button (2026-12-01, user)**: it opens
  the at-bat sheet (`CoachAtBatReplaySheet`), which plays the pitch and
  then, for a pitch with a field play, the play under it
  (`PitchReplayView(fieldPlays:)`, from `CardReplayRules.fieldPlays`),
  with "Replay play". The separate Play capsule is gone from pitch cards;
  runner cards keep theirs. The feed's sheet is unchanged (no plays).
- **The coach / scorer can replay the field animation** (user's call):
  a Play capsule beside Pitch on any card with a ball in play or runner
  moves (`PitchCardReplay.field/hasField`), and on base-running cards
  (`RunnerCardReplay`, environment `runnerCardReplay`). Both build the
  feed's own event (`CardReplayRules.fieldPlan`), so they play what a
  follower sees. Set by `CardReplayPresenter`; the Display never sets it.

## DH / DP-Flex and saving pitches at once (2026-12-04)

- **DH (baseball) and DP/Flex (softball), recorded not enforced**
  (LineupFieldPositions.swift, shared with Display). Sport = Pitch
  Replay's Softball/Baseball (`LineupSport`, key `pitchReplaySport`, per
  phone). Positions offer DP (softball) or DH (baseball); a position menu
  marks a player as not batting ("Flex - Not Batting" / "Not Batting (DH
  bats)"), stored as a `~nb` suffix in `fieldPositionByBatterId` so it
  saves and rides the room with positions (`decode` strips it; older
  builds drop that player's position). The At Bat scroll and next-batter
  use `battingJerseyCells`; defense already leaves DH/DP out and keeps the
  Flex. The lineup sheet and Field Positions view have a "DP/Flex ⓘ" /
  "DH ⓘ" button (`LineupRulesButton`) opening `LineupRulesGuideView`:
  before / during the game / telling the umpire / rules vary.
- **Save Result saves at once** (user's call A + C, `PitchSaveReview`):
  the result goes through `SavedPlayReviewSheetView.untouchedReview`
  (exactly what an untouched review saves) and the tracker shows "Saved ·
  Undo · Edit" for 6 s (SavedPitchToast.swift). Undo = Undo Last Pitch;
  Edit takes it back and opens the review on it (Save or Back puts one
  pitch back). The review still opens for a guessed runner move with
  runners on, an out with runners on and no fielder credited (when a
  defense is set), or a walk/K reached through a hand-changed count.
  Editing a saved pitch from its card always reviews. UI tests of the
  review screen pass `-UITestReviewEveryPitch`.

## Find a Place, toast bar, Plays & Clips (2026-12-04, second round)

- **Find a Place is map-first** (PlacePicker.swift; `TourneyPlaceSearchSheet`
  wraps it so every caller gets it): Apple Maps search as you type
  (`MKLocalSearchCompleter`, biased to the map's region), results as
  pins, long-press to drop a pin (reverse-geocoded), Recent places
  (`RecentPlaces`, per phone), **Paste Google Maps Link** (user's option
  2 - no Google SDK/key: `GoogleMapsLink` reads !3d!4d / @lat,lng / q=
  coordinates and /place/NAME; short links are followed first), Type It
  In. Location is used only if already allowed; else it opens on the
  last place. Directions remember the phone's map app
  (`TourneyMapApp.preferred`, first and tinted).
- **"Saved · Undo · Edit" covers the count / Cards / score bar exactly**
  (`SavedPitchToastBar`, an overlay on `gameOverlayHeaderRow`), big shadow;
  the edit screen stays at the root (`SavedPitchToastPresenter`).
- Fielded by hints are body-size text now.
- **Summary: Key Plays and clips are one chronological "Plays & Clips"**
  (`PlaysAndClips.timeline`): a clip tied to a play rides its row; other
  clips sit at their filming start. Standout lines get a clip button
  when one of their key plays has a clip (`standoutClip`). Row buttons
  are compact icons.

## Game summary (2026-12-03, step 1)

- **Shown whenever a game has recorded play** (user's call, not only
  after a final): the past-game card's Summary sections (`PastGameCard`
  `summary:`), the tracker's Key menu "Game Summary…" (posts
  `.gameSummaryRequested`; Home opens the card, even mid-game), and a
  joined team's game ("Game Summary" on `JoinedGameView`).
- Rules in GameSummary.swift (`GameSummaryRules.summary`): innings from
  the outs (a new half on a side change or after 3 outs; one tracked side
  = a half per inning), line score, key plays (2B/3B/HR, RBI hits, double
  plays, inning-ending K, errors that scored), standouts (best hitter by
  hits then RBI, our pitchers via `PitchStatsCalculator`, a fielder with
  2+ chances). A family's My Players come first.
- **Sentences are templates, results only** (`GameSummaryRules.templates`,
  3 wordings per kind, picked by the pitch id so a play keeps its
  wording) - never a call, code or key; a test fails if one leaks.
  Next: the user supplies phrases through a Q&A to widen the wordings.
- Replay on a key play uses `CardReplayPresenter`, applied at the card's
  root - a sheet from inside a List section didn't open.
- **Inning by Inning (2026-12-10, GameRecap.swift):** under the line
  score on a game you tracked (never `GameSummaryLoader(source:)`, the
  joined view of the coach's game): every at-bat as "who - result
  **reason** trail" (Strikeout **Looking**, Out **Ground out** 6-3,
  **Double** · 1 RBI), base-running plays between pitches, our pitcher on
  defense, and each half's last line (runs · hits · errors · left on).
  The play's credit wins over the count except on a strikeout (a
  reached-on-error pitch can look like strike three). Left on base needs
  saved bases - older pitches leave it out. Halves come from
  `GameSummaryRules.halves`, shared with the line score, which now also
  counts runs scored between pitches (a steal of home). Results only;
  `GameRecapTests` R6 fails on a call/code/key leak.
- **Phrases (2026-12-04):** 12 wordings per kind (84), user review list in
  `docs/GAME_SUMMARY_PHRASES.md` - keep it in step with the templates; a
  test checks every placeholder.
- **Clips in the recap (ClipRecap.swift, 2026-12-04):** reviewing a tap
  mark saves its pitch on the mark (`ClipMark.pitchId`, set in
  `persistPitchEvent` via `ClipMarkReviewCenter.marksLinkingCurrent`); a
  key play then has **Clip** (opens the clip at that second,
  `ClipAtTimeSheet`, through `GameClipPresenter` at the card's root), and
  **Your Clips** lists this phone's clips of the game (a family's own
  game of the same scheduled game too). Clips stay on the phone.
- **Game clips file themselves** into Moments → **Games** (folder
  `isGamesFolder`) → a sub-folder per game (`MomentBucket.gameId`, found
  by game never name, "Reds vs. Storm · Dec 5"): on save (game Clip,
  Moments camera with game info) and when Add Game Info is applied; never
  a clip already in a folder. Folders shows "Organize N game clips into
  Games" for older ones.
- `-UITestGameSummary` (+ `-UITestHomeSchedule -UITestLastLive`) gives
  LAST's game in-memory pitches.

## Practices, Next tile, Players hub (2026-11-30)

- **Practices and other team events** (`TeamEvent`, TeamEvent.swift;
  views TeamEventViews.swift) live at `teams/{teamId}/events` - their
  own collection and rule (user's call) so older builds never show a
  practice as a game. Creator + Schedulers write, members read (rules
  tests R13-R14). Rule DEPLOYED 2026-11-30. Kind Practice / Event, optional title, start, optional
  end, place (venue search), spot, notes, Canceled. `TourneyStore`
  listens per team beside the games (`teamEvents`, `saveTeamEvent`,
  `deleteTeamEvent`).
- They appear on the Team Schedule (`TeamScheduleRows` merges them with
  games; Add Practice / Event), Home's Games list
  (`HomeGameList.Item.event` - never `.tracked`/`.scheduled`, so nothing
  offers Start Tracking) and the calendar (outlined dot, "Practices &
  Events"). Home's + has "Practice" (team event, needs a team you
  schedule for); the solo drill's segment is now "Pitching".
- **Home's Next tile** (`NextUpTile`, `NextUp.pick`): top left, the
  logo centred with an equal spacer. Soonest of Home's Games list items
  (tracked, scheduled, events), skipping canceled; one started under 2h
  ago still counts. Nothing = "Nothing scheduled", tap opens the + card.
  `-UITestHomeSchedule` moves the demo game 3 days back so it isn't
  "under way".
- **Home's Players rows have no buttons** (user's call): larger text
  (`PlayerDirectoryRowView(largeText:)`, Home only), a tap opens
  `PlayerStatsHub` - the stats screen (Pitching / Hitting & Fielding
  switch for two-way players) with the old gear menu (`playerRowMenu`)
  and Moments along the top. `playerRowMenu(_:run:)` wraps every action:
  the hub closes first, then the action runs, because those actions
  present from Home's root and can't stack over the hub.
  The actions are a 3-column grid of equal gray chips
  (`HubChipButtonStyle`), not a sideways scroll; there's no Image chip -
  the photo circle above the name (`PlayerPortraitButton`, via the stats
  screens' `portrait:` slot) picks and crops in its own sheets, so the
  hub stays open. A practice's team picker lists My Teams first
  (`TeamPickerOrder.scheduleGroups`).

## Pitcher sharing removed (2026-11-30, user's call)

- The app grew teams, Schedulers, Families, live partners and feeds, so
  per-pitcher coach-to-coach sharing (Share Pitcher, Reclaim, Copy, Stop
  Sharing, pitcher invite links) is gone from the app and the rules.
  A pitcher, its `pitchEvents` and `stats` are **owner-only** in the
  rules; `/pitcherInviteTokens` is closed to everyone (rules tests:
  access.test.mjs rules 6-11, eventCopies "only the owner").
- `Pitcher.sharedWith` / `claimedByUid` stay in the model (old docs,
  older builds still write them, and the live-partner opponent-pitcher
  create rule checks their shape) but grant nothing;
  `activeOwnerUid` is just `ownerUid`. Home lists only owned pitchers
  (no `sharedWith` query - the rules would refuse it).
- An old `pitchmark://pitcher?token=` link shows "Link No Longer Works".
  `saveSharedPitcherEvent` is still the career-copy writer (old name).
  Grid-key (template) sharing is separate and unchanged.
- Rules DEPLOYED 2026-11-30 (with the practices rule); older App Store
  builds' Share/Reclaim now fail, which is intended.
- `accountDeletionTombstones` reads are now tested as live accounts too
  (reading as the deleted user never reached the rule - `signedIn()`
  refuses it first).

## Home's Last / Live tile (2026-11-30)

- **Top right of Home, mirroring NEXT** (`LastLiveTile`, same size/style;
  rules `LastLiveCard` in LastLive.swift - plain, tested, for Android).
  The app has **no game status** (no Final, no end time), so (user's
  calls): **LIVE** = the game open in this phone's tracker
  (`activeGameId`), started, with activity in the last 4h (live-room
  lifetime); **LAST** = the most recent started game that isn't live;
  else **No games yet** (opens the + card). Own games only (participants
  include this uid; joined rooms aren't on it - Home has no score for
  them). Tap = `launchGame` (as Scheduled's rows). A LIVE game isn't
  also NEXT.
- "Started" = real play on the saved scoreboard or a `startedAt` -
  opening a game stamps `progressUpdatedAt` with no play, so that alone
  doesn't count. Older games with pitches but an all-zero board don't
  show as LAST (Home has no pitch counts).
- **`Game.startedAt`** (optional, owner-only catch-all rule, no
  migration): set once from `persistProgressSnapshotToOwnerGameAndLive`
  when a save first carries real play (`shouldStampStart`). The timer is
  `now - startedAt` in a 30s `TimelineView` (no reads/writes); no
  start = no timer. Top/bottom isn't stored anywhere (feeds pass
  `half: nil`), so it shows "Inn 4" only.
- Loading: `AuthManager.loadGames` posts `gamesLoadChanged`
  (loading/cached/confirmed/failed/reset - a notification because
  AuthManager is in the Display target); `GamesLoadStatus` (created at
  app launch) holds it. Never "No games yet" while loading; LIVE from a
  cache-only or failed load is "LIVE?" / "offline", not confirmed.
- UI tests: `-UITestLastLive` (yesterday's 7-2 win) and
  `-UITestLastLiveOpen` (+ a LIVE game, Home's in-memory open id only).
  Any `-UITest` launch clears a leaked "ui-..." open-game id
  (PitchMarkApp.init) - a seed game opened by one test made the next see
  "A Game Is Open".

## Final scores and the team record (2026-12-01)

- **Any game can be finalized quickly, editable later, never locked**
  (user's calls; many parents only score their own kid). Rules:
  `GameRecordRules` (GameRecord.swift); views GameRecordViews.swift
  (`FinalScoreSheet`, `PastGameCard`, `GameRowScore`, `FinalScoreFields`).
- **Two scores, kept apart:** a tracked game's own final
  (`Game.finalUs/finalThem/finalizedAt`, never the live `us`/`them`) and
  the team's official one on its schedule entry
  (`TeamScheduledGame` / `TourneyGame` `ourScore/theirScore/finalizedAt`).
  Finalizing a tracked game from the schedule also writes the official
  score only when this person may (`TourneyStore.canFinalize`: the
  coach / Schedulers; never a shared tourney) - a Family's final stays
  theirs. Home rows show own, else official (`HomeGameList.shownFinal`);
  the team page and record use only official. No rules change.
- **Record:** Games and tourney games count, Scrimmages never, a
  Friendly only if the finalizer said yes (`countsInRecord`, asked in
  the sheet). Canceled / no-final games are out. Season + "After: 4-1"
  per game (`TeamSchedule.record`), on the team page header and rows.
- **Ways in:** "Add final" on past rows (Home; team page for coach /
  Schedulers, whose score badge then edits); the past-game summary card
  (Home rows from before today or finalized, and the LAST tile, via
  `lastSummaryItem` - today's unfinished game still opens the tracker);
  the tracker's Key menu "Final Score…" (owner) posts
  `.finalScoreRequested` and Home opens the same sheet; the schedule's
  game editors have a Final score section. A finalized game is never
  LIVE; LAST shows its final.
- **Keeping them in step (device report, 2026-12-01):** after a game is
  finalized its tracker scoreboard IS the final - a score change there
  (`finalFollowsScoreboard`, owner only) saves the game's own final and
  posts `.finalizedScoreChanged`, and Home adds the official copy. Any
  final Home sets posts `.finalScoreApplied` and the open tracker's
  scoreboard follows (`applyFinalToScoreboard`, guarded by
  `ui.applyingFinalToScoreboard` so the half-set us/them isn't read as a
  new final); a finalized game reopens on its final. An official score
  changed on the team page / an editor reaches the coach's / Scheduler's
  own linked game (`ownFinalsFollowOfficial`, watching
  `officialFinalsSignature`) - never a Family's.
- **Schedule rows on Home have a ⋯ (2026-12-01, user: "way too
  confusing" without one)** - `scheduledEntryMenu`, only for whoever
  `canFinalize` the entry: Edit Game…, Add/Edit Final Score…, Open
  Tournament, Mark Canceled, Remove from Schedule… (asks first,
  `ScheduleEntryRemovalDialog` at Home's root). Schedule entries have no
  archive - they carry no stats.
- **LAST counts finals entered on the schedule** (`LastLiveCard.ScheduledFinal`,
  `isScheduled`): the newer of a tracked game's last activity and an
  entry's `finalizedAt`; tapping it opens the entry's summary.
  `-UITestScheduledFinal` seeds a 4-1 win over Storm.
- UI tests: `-UITestTeamPage -UITestFinalScores` seeds a 5-2 win, a lost
  Scrimmage and a past game with no final.

## Clip tap marks (2026-12-01)

- **Score while filming, review after** (user's calls; ClipMarks.swift
  rules, ClipMarkViews.swift views). The game Clip camera
  (`MomentCameraPicker(markRecorder:)`, only with a game open) shows a
  strip above Record: Ball, Called K, Swing K, Foul, Hit, Out, HBP,
  Error, +1 Us, +1 Them, Undo, and a live count from the batter's count
  at the start (`ClipMarkRules.count`). Marks count only while recording;
  Discard & Restart / Cancel clear them. Nothing is saved while filming.
- The marks ride the Moment (`Moment.clipMarks`, chapters) and
  `ClipMarkReviewCenter.shared` walks them on the game screen
  (`ClipMarkReviewPanel`, a bottom overlay like the half-inning card):
  every mark is reviewed before anything saves. A pitch mark: one zone
  tap opens the result sheet straight away in either mode
  (`openResultForClipMark` - no code, no estimate) with the mark's result
  on (Ball / Looking / Swinging / Out / Error through the sheet's
  bindings; Foul / Hit / HBP through `startsWithFoul/Hit/HitBatter`).
  Save goes through `persistPitchEvent`, which moves the review on
  (`ui.clipReviewPitchPending`), so count, next batter, stats and feeds
  are the normal path. A run mark adds through `usBinding`/`themBinding`
  - never a pitch.
- The strip is camera-only, so it's checked on a phone; UI tests seed
  marks with `-UITestClipMarks`.
- **A finished game clip gets its game info on its own (2026-12-08, user)**:
  no "Add Game Info?" sheet - `GameClipAutoCaption.options` (the sheet's
  defaults: batter, inning, game, date, 3 s fade) applied in the
  background through `GameCaptionApplier`, no players linked, and the
  marks' review starts at once. Change it later from the clip's Add Game
  Info in Moments. The Moments camera outside a game still asks. The marks ride the queued clip (`QueuedClip.plays`,
  optional) - Send Clips shows them under each clip and the message
  says them ("Inning 3 · #12 Juju (Hit · +1 Us)").
