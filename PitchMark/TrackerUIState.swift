//
//  TrackerUIState.swift
//  PitchMark
//
//  Step 1 of shrinking PitchTrackerView (2026-10-21).
//
//  PitchTrackerView declared 267 `@State` properties, which made the struct a
//  ~3.2 KB value. SwiftUI copies a view's value all over the render path, and
//  every one of those copies is a `outlined init with copy of
//  PitchTrackerView` of that size on the stack - the app was overflowing the
//  main thread's stack intermittently (EXC_BAD_ACCESS code=2 at the guard
//  page). `State<T>` costs roughly `sizeof(T) + 8`, so the cheap-looking
//  flags dominated the total.
//
//  These 153 pure-presentation properties (sheet/alert flags, text-entry
//  strings, selected-id optionals) now live here, in a class, which is heap
//  allocated - PitchTrackerView holds one 8-byte reference to it instead of
//  153 inline boxes.
//
//  No behaviour change is intended: `@State` on PitchTrackerView already
//  invalidated the whole of PitchTrackerView on every change, and a single
//  @Published object does exactly the same, so invalidation granularity is
//  unchanged.
//
//  PitchTrackerView keeps a same-named forwarding computed property for each
//  of these, so the ~1050 plain `foo` reads/writes across the file needed no
//  edit at all; only the 94 `$foo` binding sites became `$ui.foo`.
//
//  Deliberately NOT in the "Pitchmark Display" target's membershipExceptions -
//  PitchTrackerView isn't either.
//

import SwiftUI
import Combine
import FirebaseFirestore

final class TrackerUIState: ObservableObject {
    /// Callers waiting on the in-flight `ensurePrimarySessionOrPrompt` read.
    /// Deliberately NOT @Published - it is plumbing, not view state, and
    /// publishing it would invalidate the whole tracker on every check.
    var pendingPrimarySessionChecks: [(Bool) -> Void] = []
    /// Clip review (ClipMarks.swift, 2026-12-01): what the result sheet
    /// starts with for the mark being reviewed (Ball / strikes / Out /
    /// Error ride the sheet's own bindings), and whether the sheet holds a
    /// reviewed mark - its save moves the review on.
    @Published var clipStartsFoul = false
    @Published var clipStartsHit = false
    @Published var clipStartsHitBatter = false
    var clipReviewPitchPending = false
    /// True while a final is being put on the scoreboard (us, then them) -
    /// the half-set score in between must not be read as a new final.
    var applyingFinalToScoreboard = false

    @Published var didAutoDismissCodeSheetForLiveId: String? = nil
    @Published var uiConnected: Bool = false
    /// A hand change to the count on the tracker (CountCorrection).
    @Published var countCorrection: CountCorrection? = nil
    /// The pitch just saved, played inline once on its card (CardReplay).
    @Published var cardAutoPlayId: String? = nil
    /// The Key menu's Open Call Sheet (CallSheet.swift).
    @Published var showCallSheet: Bool = false
    /// The Key menu's / assistant menu's Guide… (GuideViews.swift).
    @Published var showGuide: Bool = false
    /// The strike zone in front of the Game panel (TrackerLayout.swift).
    @Published var zoneInFront: Bool = false
    /// The coach picked Zone on the toggle: a saved pitch doesn't bring the
    /// Game panel back.
    @Published var zonePinnedByUser: Bool = false
    /// The score popover in the Game tab's top row.
    @Published var showScoreEditor: Bool = false
    /// The game feed sheet, opened from the Key menu (2026-12-09).
    @Published var showGameFeed: Bool = false
    /// The fielding team's positions, opened from the runners card.
    @Published var showFielders: Bool = false
    /// "{Opponent} pitching - No Key", the first time a game switches to
    /// the opponent pitching (TrackerKeys.swift, 2026-12-09). The team name.
    @Published var opponentKeyPrompt: String? = nil
    /// Bumped on every batter change: the batter-side button flashes.
    @Published var batterFlashCount: Int = 0
    /// Bottom of the inning (2026-12-09) - part of the synced scoreboard
    /// (`ScoreboardValues.inningBottom`). Here, not @State, to keep the
    /// tracker's struct small.
    @Published var inningBottom: Bool = false
    /// Batting / Spray beside the clock: the batter list (BatterTools.swift).
    @Published var batterToolsMode: BatterToolsMode? = nil
    /// This season's other games' pitches per team id, for the batter
    /// buttons' averages (BatterBadges), and the game they were loaded for.
    var seasonBattingEvents: [String: [PitchEvent]] = [:]
    var seasonBattingGames: [Game] = []
    var seasonBattingGameId: String? = nil
    /// The badges per lineup cell, rebuilt when the pitches change.
    @Published var batterBadges: [UUID: BatterBadge] = [:]
    /// The game whose opponent pitchers have loaded (SidePitcherRestore).
    var awayPitchersLoadedGameId: String? = nil
    @Published var showCodeAssignmentSheet: Bool = false
    @Published var pitcherName: String = ""
    @Published var lastObservedPendingCallId: String? = nil
    @Published var selectedCode: String = ""
    @Published var selectedPitch: String = ""
    @Published var selectedLocation: String = ""
    @Published var gameIsActive: Bool = false
    @Published var showProfile: Bool = false
    @Published var showProfileSheet: Bool = false
    @Published var showSignOutConfirmation: Bool = false
    @Published var showTemplateEditor: Bool = false
    @Published var showInviteJoinSheet: Bool = false
    @Published var inviteJoinText: String = ""
    @Published var inviteJoinError: String? = nil
    @Published var showProPaywall: Bool = false
    @Published var showProGateAlert: Bool = false
    @Published var proGateMessage: String = ""
    @Published var showDemoLoginWall: Bool = false
    @Published var demoLoginWallMessage: String = "Sign in to save your own teams, pitchers, and grid keys."
    @Published var showCameraPicker: Bool = false
    @Published var showCameraUnavailableAlert: Bool = false
    @Published var showCameraPermissionAlert: Bool = false
    @Published var showQRScanner: Bool = false
    @Published var showGridKeySheet: Bool = false
    @Published var showCallingPitchesPrompt: Bool = false
    @Published var selectedPitcherId: String? = nil
    @Published var showSetOpponentSheet: Bool = false
    @Published var newOpponentTeamName: String = ""
    @Published var activeAwayTeamName: String = ""
    @Published var newAwayPitcherName: String = ""
    @Published var activeHomeTeamName: String = ""
    /// "14U B" for each side - shown with the names under the strike zone.
    @Published var activeHomeTeamClass: String = ""
    @Published var activeAwayTeamClass: String = ""
    /// "Fall '26" - shown beside each team in the lineup sheet, because a
    /// coach can have two same-named teams a season apart and the game may
    /// be linked to the other one.
    @Published var activeHomeTeamSeason: String = ""
    @Published var activeAwayTeamSeason: String = ""
    @Published var showSetMyTeamSheet: Bool = false
    @Published var newMyTeamName: String = ""
    @Published var showChooseBattersStep: Bool = false
    @Published var teamSetupShouldFlipSide: Bool = true
    /// Quick lineup's opponent being made (JoinedTracking, 2026-12-02).
    @Published var isCreatingQuickOpponent: Bool = false
    /// "Saved · Undo · Edit" after an instant save (SavedPitchToast.swift).
    @Published var savedPitchNotice: SavedPitchNotice? = nil
    /// Edit from that toast: the review screen on the pitch it took back.
    @Published var pitchToEditAfterSave: SavedPitchNotice? = nil
    @Published var showQuickAddPlayerSheet: Bool = false
    @Published var quickAddPlayerName: String = ""
    /// Quick add's "Number only (no name)" (NumberOnlyName).
    @Published var quickAddNumberOnly = false
    @Published var quickAddPlayerJersey: String = ""
    @Published var quickAddTeamId: String? = nil
    @Published var selectedHitterId: String? = nil
    @Published var showAtBatAddMenu: Bool = false
    @Published var showAtBatRosterPickerSheet: Bool = false
    @Published var isRecordingResult: Bool = false
    @Published var activeCalledPitchId: String? = nil
    @Published var actualLocationRecorded: String? = nil
    @Published var resultVisualState: String? = nil
    @Published var pendingResultLabel: String? = nil
    @Published var catcherEstimateDismissed: Bool = true
    @Published var catcherEstimateDraftPitch: String = "Catcher"
    @Published var catcherEstimateDraftLocation: String? = nil
    @Published var autoPitchOnlyEnabled: Bool = false
    @Published var showResultConfirmation: Bool = false
    @Published var joinedSessionDetailsSyncedForLiveId: String? = nil
    @Published var showPitchResults: Bool = false
    @Published var showCardsFullScreenSheet: Bool = false
    @Published var cardsEditTargetEventID: String? = nil
    @Published var showConfirmSheet: Bool = false
    /// Height of the called-pitch composer sheet. Lives here, not as `@State`
    /// on PitchTrackerView, so `CalledPitchComposerDetentHost` - inside the
    /// sheet - observes it directly. As parent `@State` it only reached the
    /// sheet if PitchTrackerView's whole modifier chain re-pushed the sheet's
    /// content, and the result-location tap's expand to `.large` was being
    /// dropped (sheet stayed at 0.28).
    @Published var calledPitchComposerDetent: PresentationDetent = .fraction(0.28)
    /// Who is on base right now (BaseRunnerRules.swift). Live progress, like
    /// `outs`: inning-scoped, synced through the live room and
    /// `LocalProgressSnapshot`, never stored on `Game`. Here rather than as
    /// `@State` on PitchTrackerView to keep that struct from growing.
    @Published var bases: BaseOccupancy = .empty
    /// Steals/pickoffs/pinch runners recorded on this device this session,
    /// newest last - what the undo button reverses when one is newer than
    /// the last pitch.
    @Published var sessionRunnerEvents: [RunnerEvent] = []
    /// liveGames/{id}/runnerEvents - the owner mirrors it into the game and
    /// hitter copies. Plumbing, not view state, so not @Published.
    var liveRunnerEventsListener: ListenerRegistration? = nil
    /// Stops late boot work from sending the coach to Home after they've
    /// opened a game (LaunchHomeGate.swift). Not @Published: nothing renders it.
    var launchHomeGate = LaunchHomeGate()
    @Published var showUndoConfirm: Bool = false
    @Published var isStrikeSwinging: Bool = false
    @Published var isStrikeLooking: Bool = false
    @Published var isWildPitch: Bool = false
    @Published var isPassedBall: Bool = false
    @Published var isBall: Bool = false
    @Published var isCalledPitchViewVisible: Bool = false
    @Published var shouldBlurBackground: Bool = false
    @Published var isGame: Bool = false
    /// "No Key" for the current pitcher (TrackerKeys.swift): every pitch
    /// type as chips, no codes, no greyed spots.
    @Published var noKey: Bool = false
    /// The reminder after a pitcher change reset the key to No Key.
    @Published var keyReminder: TrackerKeyRules.Reminder? = nil
    /// The reminder's "Use {key}" - handled by the tracker.
    @Published var requestedKeyId: String? = nil
    /// Bumped when the coach chooses No Key (the pop-up's Keep No Key, or
    /// the Key menu) - the tracker remembers it for the pitcher.
    @Published var noKeyChosenCount: Int = 0
    /// Coming up to bat mid-half-inning: Keep or Reset (HalfInningMemory).
    @Published var halfInningPrompt: HalfInningPrompt? = nil
    /// The card's Keep - handled by the tracker.
    @Published var requestedHalfInning: HalfInningState? = nil
    /// The open game's saved base-running events (GameTimeline) and their
    /// listener.
    @Published var gameRunnerEvents: [RunnerEvent] = []
    var gameRunnerEventsListener: ListenerRegistration? = nil
    /// The practice session open in the tracker, if any (Practice.swift).
    @Published var practiceSession: PracticeSession? = nil
    @Published var practicePitchCount: Int = 0
    /// The session just ended - its review opens.
    @Published var practiceReview: PracticeSession? = nil
    @Published var selectedOutcome: String? = nil
    @Published var selectedDescriptor: String? = nil
    @Published var isError: Bool = false
    @Published var showGameSheet: Bool = false
    @Published var showGameStatsSheet: Bool = false
    @Published var showGameSummarySheet: Bool = false
    @Published var showGameSummaryShareSheet: Bool = false
    @Published var opponentName: String? = nil
    @Published var selectedGameId: String? = nil
    @Published var showParticipantOverlay: Bool = false
    @Published var ownerTemplateName: String? = nil
    @Published var showAddJerseyPopover: Bool = false
    @Published var newJerseyNumber: String = ""
    @Published var showBulkJerseyPrompt: Bool = false
    @Published var showBulkJerseyInput: Bool = false
    @Published var bulkJerseyNumbers: String = ""
    @Published var showDummyLineupInput: Bool = false
    @Published var dummyLineupCount: String = ""
    @Published var showActivateNewBatterPrompt: Bool = false
    @Published var selectedBatterJersey: String? = nil
    @Published var showJerseyDetailSheet: Bool = false
    @Published var showNoJerseyEventsAlert: Bool = false
    @Published var noJerseyEventsMessage: String = ""
    @Published var showNextBatterAdjustmentAlert: Bool = false
    @Published var nextBatterAdjustmentMessage: String = "Adjust to next batter if needed"
    @Published var didAutoRetryJerseyDetail: Bool = false
    @Published var atBatPulse: Bool = false
    @Published var showAtBatHeatmapSheet: Bool = false
    @Published var selectedAtBatHeatmapPitch: String = ""
    @Published var showAllPitchesHeatmapPitchPicker: Bool = false
    @Published var showHeatmapUnavailablePitchAlert: Bool = false
    @Published var heatmapUnavailablePitchMessage: String = ""
    /// Roster links of lineup cells that dropped out of a snapshot - see
    /// LineupLinkPrune.
    @Published var parkedHitterLinks: [UUID: String] = [:]
    /// "liveId|gameId" a partner has loaded the owner's game for (once per room).
    var partnerLoadedGameKey: String? = nil
    /// Team ids whose roster read succeeded - an empty roster among them
    /// is really empty, not still loading (SideScope).
    @Published var loadedRosterTeamIds: Set<String> = []
    @Published var scoutInPlayOutcome: String? = nil
    @Published var scoutHitOnPlay: Bool = false
    @Published var scoutDescriptor: String? = nil
    @Published var scoutErrorOnPlay: Bool = false
    @Published var scoutMiscOutcome: String? = nil
    @Published var showScoutFieldMap: Bool = false
    @Published var scoutBattedBallRegionName: String? = nil
    @Published var savedPlayReviewTitle: String = "Saved Play"
    @Published var savedPlayReviewCountText: String = ""
    @Published var showResetConfirm: Bool = false
    @Published var isReorderingMode: Bool = false
    @Published var hasPresentedInitialSettings: Bool = false
    @Published var lastAuthenticatedUserId: String? = nil
    @Published var showTemplateChangeWarning: Bool = false
    @Published var pendingGameChoiceGameId: String? = nil
    @Published var pendingGameChoiceOwnerUid: String? = nil
    /// Set once `loadTemplates` has come back, so "you have no code grid
    /// key" can be told apart from "keys haven't arrived yet". Both leave
    /// `selectedTemplate` nil, but only the first is worth telling the
    /// coach about.
    @Published var didLoadTemplates: Bool = false
    /// Whether the active game has a grid key recorded of its *own* - an
    /// entry in `lastTemplateByGameId`, or `lastTemplateId` on the game
    /// doc. The top bar's Key control flashes `key.slash` while this is
    /// false. Deliberately not derived from `selectedTemplate`:
    /// `loadTemplates` falls back to the first visible key, so that is
    /// almost never nil and a flash keyed off it would never fire.
    /// Maintained by `refreshKeyPickedForActiveGame()`.
    @Published var keyPickedForActiveGame: Bool = false
    @Published var isSelecting: Bool = false
    @Published var pitchFirst: Bool = true
    @Published var showCodeShareSheet: Bool = false
    @Published var showCodeShareModePicker: Bool = false
    @Published var inviteSheetDismissArmed: Bool = false
    @Published var showSelectGameFirstAlert: Bool = false
    @Published var showCodeShareErrorAlert: Bool = false
    @Published var codeShareErrorMessage: String = ""
    @Published var showGameEntryErrorAlert: Bool = false
    @Published var gameEntryErrorMessage: String = ""
    @Published var shareCode: String = ""
    @Published var displayOnlyLiveId: String? = nil
    @Published var showSessionConflictAlert: Bool = false
    @Published var showDisplayAppMissingAlert: Bool = false
    @Published var sessionCheckInProgress: Bool = false
    @Published var autoLiveCreateInProgress: Bool = false
    @Published var didAutoCreateLiveSessionForGameId: String? = nil
    @Published var activeGameOwnerUserId: String? = nil
    /// Live-room sync gate and local-change tokens (LiveProgressSync.swift).
    /// Not @Published: nothing renders from it, it only decides what applies.
    var progressSync = LiveProgressSync()
    /// What the live pitchEvents listener has already copied (owner only).
    var livePitchMirror = LivePitchMirror()
    @Published var progressPublishScheduled: Bool = false
    @Published var lastObservedResultSelectionId: String? = nil
    @Published var isRestoringState: Bool = false
    @Published var showOutsFlash: Bool = false
    @Published var isJoiningSession: Bool = false
    @Published var pendingRestoreGameId: String? = nil
    @Published var pendingLiveTemplateId: String? = nil
    @Published var pendingLiveTemplateName: String? = nil
    @Published var liveTemplateOverrideLocked: Bool = false
    @Published var lastOutResetEventIdentity: String? = nil
    @Published var activeLiveId: String? = nil
    @Published var livePitcherId: String? = nil
    @Published var livePitcherName: String? = nil
    @Published var didHydrateLineupFromLive: Bool = false
    @Published var didSeedOwnerGameEventsForLive: Bool = false
    @Published var didSeedLivePitchEventsFromOwnerGame: Bool = false
    @Published var liveSessionRenewalInFlight: Bool = false
    /// The lineup (gear) sheet's Player Details / Hitting Stats, presented
    /// on top of it by `LineupPlayerSheets`.
    @Published var lineupEditTarget: LineupEditTarget? = nil
    @Published var lineupStatsTarget: LineupStatsTarget? = nil
}
