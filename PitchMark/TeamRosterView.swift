//
//  TeamRosterView.swift
//  PitchMark
//
//  Replaces ParentGameShellView (removed as part of the Coach/Parent
//  unification - see CLAUDE.md). A team row on Home now opens pure roster
//  management only; there is no Pitching/Batting tracking entry point here
//  anymore. Tracking always happens inside PitchTrackerView itself, reached
//  either as the game's owner or as a live-session participant via a join
//  code - never through a team row.
//
//  Owner-only (the team's actual creator, see isTeamOwner below) edit/delete
//  added for both the team itself and its players - tap a player row to
//  open Player Details (stats buttons sit beside the name), swipe to
//  delete it (deliberately separate from tap, so delete is never one
//  accidental tap away, same reasoning AssetLibraryView already uses).
//
//  Adding a player creates a real cross-team `Player` (Player.swift) with
//  both a linked Pitcher and a linked Hitter, always - no role designation
//  to pick, since a kid might pitch, bat, or both over a season. A player
//  created before this existed gets backfilled with whichever is missing
//  the moment the roster loads (ensureTeamPlayerHasPitcherAndHitter),
//  silently - no edit action required.
//
//  Linking a kid across teams, merging an accidental duplicate and deleting
//  a player everywhere are a separate flow - Link Profiles
//  (LinkProfilesView.swift), its own card on Home. This screen only *shows*
//  the result ("Also on 14U").
//

import SwiftUI
import FirebaseAuth

struct TeamEntrySelection: Identifiable {
    let team: Team
    let membership: TeamMembership
    var id: String { team.id ?? UUID().uuidString }
}

struct TeamRosterView: View {
    let selection: TeamEntrySelection
    /// True when this team is either side of the game open in the tracker.
    /// Its players can't be removed and the team can't be archived until
    /// that game is closed (`OpenGameLock`).
    var isInOpenGame: Bool = false
    var onCloseGame: () -> Void = {}

    @EnvironmentObject var authManager: AuthManager
    @Environment(\.dismiss) private var dismiss

    @State private var players: [TeamPlayer] = []
    @State private var newPlayerName: String = ""
    @State private var newPlayerJersey: String = ""
    /// Saved as "#12" with no name (NumberOnlyName).
    @State private var newPlayerNumberOnly = false
    @State private var newPlayerPositions: Set<FieldPosition> = []
    @State private var newPlayerBattingSide: BattingSide? = nil
    @State private var addPlayerErrorMessage: String? = nil
    @State private var myPlayers: [Player] = []
    // Cross-team roster rows, so each row can say which other teams this
    // same kid is on ("Also on 14U") and View Stats can read all of a
    // linked kid's records.
    @State private var rosterEntries: [PlayerRosterEntry] = []

    // For the "View Stats" actions - PitcherStatsSheetView/HitterStatsView
    // need the actual Pitcher/Hitter objects and the owner's full
    // games/teams list, not just ids.
    @State private var myPitchers: [Pitcher] = []
    @State private var myHitters: [Hitter] = []
    @State private var myGames: [Game] = []
    @State private var myTeams: [(team: Team, membership: TeamMembership)] = []
    @State private var statsPitcher: Pitcher? = nil
    @State private var statsHitter: Hitter? = nil
    /// Every record of the person whose stats are open - more than one once
    /// two entries with tracked history were linked (see
    /// `mergeTeamPlayerIntoPlayer`); the stats sheets read them as one.
    @State private var statsPitcherIds: [String] = []
    @State private var statsHitterIds: [String] = []
    /// Only the teams this player is on - the stats sheets' Teams filter
    /// row lists exactly these.
    @State private var statsTeams: [Team] = []

    // A team you joined (2026-12-01, JoinedTeam.swift): the creator's games
    // for it, and each player's stats from them. View only.
    @State private var joinedGames: [Game] = []
    @State private var isLoadingJoinedGames = false
    @State private var memberStatsPitcher: Pitcher? = nil
    @State private var memberStatsHitter: Hitter? = nil
    /// Which players are this viewer's own kids - My Kid, the ♡ on each
    /// roster row (2026-12-06; was a separate My Players row and sheet).
    @ObservedObject private var myPlayersStore = MyPlayersStore.shared
    /// My Teams / Opponents (2026-12-09): an opponent's coach-only sections
    /// are grayed.
    @ObservedObject private var teamSides = TeamSidesStore.shared
    @State private var isAddingQuickLineup = false
    /// The one-time "what My Kid does" note, after the first ♡.
    @AppStorage("myKid.explained") private var myKidExplained = false
    @State private var myKidJustMarked: TeamPlayer? = nil

    @State private var teamName: String = ""
    /// Mirrors `teamName`: the sheet's own copy, so an edit shows up here
    /// without waiting for the presenting list to reload.
    @State private var teamDesignation: TeamDesignation? = nil
    @State private var editTeamDesignation = TeamDesignationDraft()

    @State private var editingPlayer: TeamPlayer? = nil

    @State private var playerPendingRemoval: TeamPlayer? = nil
    @State private var showRemovedPlayers = false

    @State private var showTeamActionsDialog = false
    @State private var isRenamingTeam = false
    @State private var renameTeamText: String = ""
    @State private var showArchiveTeamDialog = false
    @State private var showLeaveTeamDialog = false
    @State private var openGameLockMessage: String? = nil
    @State private var showFieldingStats = false
    @State private var showBattingStats = false
    /// The Team Sponsors / Team Trading Cards sections' sheets, at the root.
    @StateObject private var rosterExtras = RosterExtrasPresentation()
    /// Team Members (2026-11-22): sheets at the root, rows in the List.
    @StateObject private var teamMembers = TeamMembersModel()

    /// Management rights (add/edit/delete) are gated on actually being the
    /// team's creator - matching exactly what firestore.rules enforces
    /// (`isTeamCreator()`, which never looks at TeamRole at all) - not on
    /// the `TeamRole` stored in this membership doc. Gating on role instead
    /// was a real bug: a team you created can still show "Parent" on your
    /// own membership (stale/leftover from earlier testing), which made a
    /// team you own and could otherwise fully manage look read-only with no
    /// way to edit or delete it.
    /// An opponent you made: schedule, sponsors, cards, members and
    /// followers are for your own teams (QuickLineup.swift).
    private var coachOnlyLocked: Bool {
        guard let id = selection.team.id else { return false }
        if let forced = Self.uiTestOpponent { return forced }
        return TeamScreenRules.coachOnlyLocked(isOwner: isTeamOwner, side: teamSides.side(of: id, games: myGames))
    }

    /// `-UITestRosterOpponent YES/NO` for UI tests (no sign-in, no games).
    static var uiTestOpponent: Bool? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-UITestRosterOpponent"), i + 1 < args.count else { return nil }
        return args[i + 1] == "YES"
    }

    private var quickLineupJerseys: [String] {
        QuickLineup.missing(existingJerseys: activePlayers.map(\.jerseyNumber))
    }

    private func addQuickLineup() {
        guard let teamId = selection.team.id, !quickLineupJerseys.isEmpty else { return }
        isAddingQuickLineup = true
        authManager.addQuickLineup(teamId: teamId, jerseys: quickLineupJerseys) { _ in
            isAddingQuickLineup = false
            reloadEverything()
        }
    }

    private var isTeamOwner: Bool {
        guard let uid = authManager.user?.uid else { return false }
        return selection.team.createdByUid == uid
    }

    /// Set for a team you joined: where its games and pitches come from
    /// (the creator's account). Nil for your own team - and signed out,
    /// except the `-UITestJoinedTeam` demo.
    private var joinedSource: TeamGamesSource? {
        guard JoinedTeamDemo.isOn || (authManager.user != nil
              && JoinedTeamRules.isViewer(team: selection.team, uid: authManager.user?.uid)) else { return nil }
        return TeamGamesSource.joined(team: selection.team, coachGames: joinedGames, myGames: ownGames,
                                      uid: authManager.user?.uid, roster: players,
                                      myPlayerRowIds: myPlayersStore.ids(teamId: selection.team.id))
    }

    /// This account's own games - in the demo, the parent's tracked game.
    private var ownGames: [Game] { JoinedTeamDemo.isOn ? JoinedTeamDemo.myGames : myGames }

    /// The parent's own games for this joined team.
    private var myTeamGames: [Game] { JoinedTeamRules.teamGames(ownGames, teamId: selection.team.id ?? "") }

    /// The games the stats sheets read: for a joined team the creator's plus
    /// the parent's that the coach didn't track; else this account's.
    private var statsGames: [Game] {
        joinedSource != nil ? TeamStatsBlend.statsGames(coach: joinedGames, mine: myTeamGames) : myGames
    }

    private var rosterPitcherNames: [String: String] {
        var names: [String: String] = [:]
        for player in players { if let id = player.pitcherId { names[id] = player.name } }
        return names
    }

    /// Nothing here is ever deleted: a player taken off the roster is an
    /// archived row (`setTeamPlayerArchived`), kept for Restore and so their
    /// stats keep their team.
    private var activePlayers: [TeamPlayer] { players.filter { $0.archivedAt == nil } }
    private var removedPlayers: [TeamPlayer] { players.filter { $0.archivedAt != nil } }

    private var isTeamArchived: Bool {
        selection.team.id.map { authManager.archivedTeamIds.contains($0) } ?? false
    }

    var body: some View {
        NavigationView {
            List {
                Section("Roster") {
                    if activePlayers.isEmpty {
                        Text(isTeamOwner ? "No players yet - add your first one below." : "No players on this roster yet.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(activePlayers, id: \.id) { player in
                            playerRow(player)
                        }
                    }
                }

                if !removedPlayers.isEmpty {
                    Section {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { showRemovedPlayers.toggle() }
                        } label: {
                            HStack(spacing: 6) {
                                Text(showRemovedPlayers ? "Hide Removed" : "Show Removed (\(removedPlayers.count))")
                                    .font(.subheadline.weight(.semibold))
                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .rotationEffect(.degrees(showRemovedPlayers ? 0 : -90))
                            }
                            .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)

                        if showRemovedPlayers {
                            ForEach(removedPlayers, id: \.id) { player in
                                removedPlayerRow(player)
                            }
                        }
                    } footer: {
                        Text("Removed players keep their stats. Restore puts them back on this roster.")
                    }
                }

                if isTeamOwner {
                    Section {
                        Toggle("Number only (no name)", isOn: $newPlayerNumberOnly)
                            .accessibilityIdentifier("player.numberOnly")

                        if !newPlayerNumberOnly {
                            TextField("Name", text: $newPlayerName)
                                .textInputAutocapitalization(.words)
                        }

                        TextField("Jersey #", text: $newPlayerJersey)

                        PositionToggleRow(selected: $newPlayerPositions)

                        Picker("Batting Side", selection: $newPlayerBattingSide) {
                            Text("Not Set").tag(BattingSide?.none)
                            ForEach(BattingSide.allCases, id: \.self) { side in
                                Text(side.displayName).tag(BattingSide?.some(side))
                            }
                        }
                        .pickerStyle(.segmented)

                        Button("Add") {
                            addPlayer()
                        }
                        .disabled(NumberOnlyName.savedName(typed: newPlayerName, jersey: newPlayerJersey,
                                                           numberOnly: newPlayerNumberOnly) == nil)

                        if let addPlayerErrorMessage {
                            Text(addPlayerErrorMessage)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }

                        // Number-only batters #1-#9 in one tap (2026-12-09).
                        Button {
                            addQuickLineup()
                        } label: {
                            HStack {
                                Label("Quick lineup: #1–#9", systemImage: "list.number")
                                if isAddingQuickLineup { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(quickLineupJerseys.isEmpty || isAddingQuickLineup)
                        .accessibilityIdentifier("roster.quickLineup")
                    } header: {
                        Text("Add Player")
                    } footer: {
                        Text("Quick lineup adds number-only players #1 through #9, skipping numbers already on the roster.")
                    }
                }
                Section {
                    Button {
                        showFieldingStats = true
                    } label: {
                        Label("Fielding Stats", systemImage: "baseball.diamond.bases")
                    }
                    .accessibilityIdentifier("team.fieldingStats")
                    Button {
                        showBattingStats = true
                    } label: {
                        Label("Batting Stats", systemImage: "figure.baseball")
                    }
                    .accessibilityIdentifier("team.battingStats")
                    NavigationLink {
                        TeamScheduleHost(
                            team: selection.team,
                            canEdit: TeamAccessRules.schedules(team: selection.team, membership: selection.membership,
                                                               uid: authManager.user?.uid ?? "")
                        )
                        .environmentObject(authManager)
                    } label: {
                        Label("Team Schedule", systemImage: "calendar")
                    }
                    .disabled(coachOnlyLocked)
                    .accessibilityIdentifier("team.schedule")
                } footer: {
                    if coachOnlyLocked { coachOnlyNote }
                }

                if let joinedSource {
                    JoinedTeamGamesSection(team: selection.team,
                                           games: (joinedGames + myTeamGames).sorted { $0.date > $1.date },
                                           myGameIds: Set(myTeamGames.compactMap(\.id)),
                                           note: joinedSource.blendNote,
                                           source: joinedSource,
                                           pitcherNames: rosterPitcherNames, isLoading: isLoadingJoinedGames)
                }

                Group {
                    TeamSponsorSection(team: selection.team, isTeamOwner: isTeamOwner, presentation: rosterExtras)

                    TeamTradingCardsSection(team: selection.team, presentation: rosterExtras)

                    if isTeamOwner {
                        TeamMembersSection(model: teamMembers)
                        if let teamId = selection.team.id {
                            TeamFollowersSection(teamId: teamId, teamName: selection.team.name, members: teamMembers)
                        }
                    }
                }
                .disabled(coachOnlyLocked)
                .opacity(coachOnlyLocked ? 0.45 : 1)

            }
            .navigationTitle(teamName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isTeamOwner {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showTeamActionsDialog = true
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                } else {
                    // A member who isn't the creator can archive (it's their
                    // own view) and leave; editing the team and its roster
                    // is owner-only, matching what firestore.rules permits.
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            archiveTeamButton
                            Button("Leave Team", role: .destructive) {
                                showLeaveTeamDialog = true
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            PlayerMomentsIndex.shared.refresh(authManager)
            teamName = selection.team.name
            teamDesignation = selection.team.designation
            refreshPlayers()
            authManager.loadMyPlayers { myPlayers = $0 }
            authManager.loadPitchers { myPitchers = $0 }
            authManager.loadHitters { myHitters = $0 }
            authManager.loadGames { myGames = $0 }
            loadJoinedGames()
            myPlayersStore.load(uid: authManager.user?.uid)
            refreshPlayerDirectory()
        }
        .confirmationDialog(
            teamName,
            isPresented: $showTeamActionsDialog,
            titleVisibility: .visible
        ) {
            Button("Edit Team") {
                renameTeamText = teamName
                editTeamDesignation = TeamDesignationDraft(teamDesignation)
                isRenamingTeam = true
            }
            archiveTeamButton
            Button("Cancel", role: .cancel) { }
        }
        .appConfirmationDialog(
            isPresented: Binding(
                get: { myKidJustMarked != nil },
                set: { if !$0 { myKidJustMarked = nil } }
            ),
            title: "My Kid",
            message: myKidExplanation,
            primaryTitle: "Got It",
            primaryAction: { myKidExplained = true },
            secondaryTitle: "Unmark",
            secondaryAction: {
                if let player = myKidJustMarked { toggleMyKid(player) }
            }
        )
        .appConfirmationDialog(
            isPresented: $showArchiveTeamDialog,
            title: "Archive \(teamName)?",
            message: "It'll be hidden from your Teams list and team pickers. Nothing is deleted: its roster, games and stats stay as they are, and other coaches on the team still see it. Unarchive it anytime from Teams → Show Archived.",
            primaryTitle: "Archive",
            primaryAction: {
                guard let teamId = selection.team.id else { return }
                authManager.setTeam(teamId, archived: true)
                dismiss()
            },
            secondaryTitle: "Cancel"
        )
        .appConfirmationDialog(
            isPresented: Binding(
                get: { playerPendingRemoval != nil },
                set: { if !$0 { playerPendingRemoval = nil } }
            ),
            title: "Remove \(playerPendingRemoval?.name ?? "this player") from \(teamName)?",
            message: "They come off this roster but nothing is deleted - they stay in your Players list with all their stats. You can restore them from Show Removed.",
            primaryTitle: "Remove",
            primaryRole: .destructive,
            primaryAction: { removePendingPlayer() },
            secondaryTitle: "Cancel"
        )
        .appConfirmationDialog(
            isPresented: Binding(
                get: { openGameLockMessage != nil },
                set: { if !$0 { openGameLockMessage = nil } }
            ),
            title: OpenGameLock.title,
            message: openGameLockMessage ?? "",
            primaryTitle: "Close Game",
            primaryAction: { onCloseGame() },
            secondaryTitle: "Not Now"
        )
        .appConfirmationDialog(
            isPresented: $showLeaveTeamDialog,
            title: "Leave \(teamName)?",
            message: "You'll stop seeing this team on your Home screen. The team itself, its roster, and its other members are unaffected.",
            primaryTitle: "Leave",
            primaryRole: .destructive,
            primaryAction: { leaveTeam() },
            secondaryTitle: "Cancel"
        )
        .modifier(RosterExtrasSheets(presentation: rosterExtras, team: selection.team, players: activePlayers))
        .onAppear { rosterExtras.start(teamId: selection.team.id, uid: authManager.user?.uid) }
        .modifier(TeamMembersSheets(model: teamMembers))
        .onAppear {
            if isTeamOwner { teamMembers.start(team: selection.team, authManager: authManager) }
        }
        .appSheet(isPresented: $isRenamingTeam, chrome: .handle) {
            renameTeamSheet
        }
        .appSheet(item: $editingPlayer) { player in
            editPlayerSheet(player)
        }
        .appSheet(isPresented: $showFieldingStats, chrome: .handle) {
            TeamFieldingStatsView(team: selection.team, players: players, games: statsGames, gamesSource: joinedSource)
                .environmentObject(authManager)
                .fixedAppDynamicType()
        }
        .appSheet(isPresented: $showBattingStats, chrome: .handle) {
            TeamBattingStatsView(team: selection.team, players: players, games: statsGames, gamesSource: joinedSource)
                .environmentObject(authManager)
                .fixedAppDynamicType()
        }
        .appSheet(item: $memberStatsPitcher, chrome: .handle) { pitcher in
            PitcherStatsSheetView(pitcher: pitcher, games: statsGames, ownerUserId: selection.team.createdByUid,
                                  teams: [selection.team], gamesSource: joinedSource)
                .environmentObject(authManager)
                .fixedAppDynamicType()
        }
        .appSheet(item: $memberStatsHitter, chrome: .handle) { hitter in
            HitterStatsView(hitter: hitter, games: statsGames, teams: [selection.team], gamesSource: joinedSource)
                .environmentObject(authManager)
                .fixedAppDynamicType()
        }

    }

    /// Presented from inside Player Details (the only place the stats
    /// buttons live), not from the roster root - a sheet can't present on a
    /// view that already has one up.
    private func statsSheets<Content: View>(_ content: Content) -> some View {
        content
        .appSheet(item: $statsPitcher, chrome: .handle) { pitcher in
            PitcherStatsSheetView(
                pitcher: pitcher,
                combinedPitcherIds: statsPitcherIds,
                games: myGames,
                teams: statsTeams
            )
            .environmentObject(authManager)
            .fixedAppDynamicType()
        }
        .appSheet(item: $statsHitter, chrome: .handle) { hitter in
            HitterStatsView(
                hitter: hitter,
                combinedHitterIds: statsHitterIds,
                games: myGames,
                teams: statsTeams
            )
            .environmentObject(authManager)
            .fixedAppDynamicType()
        }
    }

    /// "SS, 3B · R" style caption - only rendered when there's something to
    /// show, so a roster with no positions/batting-side set yet looks
    /// exactly like it did before this feature.
    @ViewBuilder
    private func playerSecondaryCaption(_ player: TeamPlayer) -> some View {
        let positionsText = (player.positions ?? []).map { $0.rawValue }.joined(separator: ", ")
        let sideText = player.battingSide?.displayName
        let parts = [positionsText.isEmpty ? nil : positionsText, sideText.map { "\($0.prefix(1))" }].compactMap { $0 }
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func playerRow(_ player: TeamPlayer) -> some View {
        let label = VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(player.name)
                    .font(.subheadline.weight(.semibold))
                if let jersey = player.jerseyNumber, !jersey.isEmpty {
                    Text("#\(jersey)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            playerSecondaryCaption(player)
            crossTeamCaption(player)
            if canMarkMyKid, isMyKid(player) {
                // Words only: the filled ♡ at the front already shows it.
                Text("My Kid")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.pink)
                    .accessibilityIdentifier("roster.myKidTag")
            }
            if isPlayerArchived(player) {
                Label("Archived - not shown in games. Swipe right to unarchive.", systemImage: "archivebox")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }

        if isTeamOwner {
            HStack(spacing: 8) {
                myKidHeart(player)
                Button {
                    beginEditing(player)
                } label: {
                    label.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                momentsButton(player)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) {
                    if isInOpenGame {
                        openGameLockMessage = OpenGameLock.message(for: player.name)
                    } else {
                        playerPendingRemoval = player
                    }
                } label: {
                    Label("Remove", systemImage: "person.fill.xmark")
                }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                unarchivePlayerAction(player)
            }
        } else if joinedSource != nil {
            // A team you joined: view only, with the player's stats from
            // the team's games.
            HStack(spacing: 8) {
                myKidHeart(player)
                label.frame(maxWidth: .infinity, alignment: .leading)
                if let pitcherId = player.pitcherId {
                    statsButton("Pitching") {
                        memberStatsPitcher = Pitcher(id: pitcherId, name: player.name, templateId: nil,
                                                     ownerUid: selection.team.createdByUid, sharedWith: [], claimedByUid: nil)
                    }
                    .accessibilityIdentifier("joinedTeam.pitching")
                }
                if let hitterId = player.hitterId {
                    statsButton("Hit & Field") {
                        memberStatsHitter = Hitter(id: hitterId, name: player.name, ownerUid: selection.team.createdByUid)
                    }
                    .accessibilityIdentifier("joinedTeam.hitting")
                }
            }
        } else {
            HStack(spacing: 8) {
                label
                momentsButton(player)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                unarchivePlayerAction(player)
            }
        }
    }

    // MARK: My Kid (2026-12-06)

    /// Your own team or one you joined - not an opponent's roster.
    private var canMarkMyKid: Bool { isTeamOwner || joinedSource != nil }

    private func isMyKid(_ player: TeamPlayer) -> Bool {
        myPlayersStore.ids(teamId: selection.team.id).contains(player.id ?? "")
    }

    private var coachOnlyNote: some View {
        Label("Schedule, sponsors, trading cards, members and followers are for your own teams. Move this team to My Teams (long press it on Home) to use them.",
              systemImage: "lock")
            .font(.caption)
            .accessibilityIdentifier("team.coachOnlyNote")
    }

    /// The ♡ at the front of a roster row: marks this player as yours.
    @ViewBuilder
    private func myKidHeart(_ player: TeamPlayer) -> some View {
        let on = isMyKid(player)
        Button {
            toggleMyKid(player)
        } label: {
            Image(systemName: on ? "heart.fill" : "heart")
                .font(.body)
                .foregroundStyle(on ? Color.pink : Color.secondary)
                .frame(width: 32, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(coachOnlyLocked)
        .opacity(coachOnlyLocked ? 0.35 : 1)
        .accessibilityLabel(on ? "\(player.name) is My Kid" : "Mark \(player.name) as My Kid")
        .accessibilityValue(on ? "on" : "off")
        .accessibilityIdentifier("roster.myKid.\(player.name)")
    }

    private func toggleMyKid(_ player: TeamPlayer) {
        guard let teamId = selection.team.id, let rowId = player.id else { return }
        var ids = myPlayersStore.ids(teamId: teamId)
        let marking = !ids.contains(rowId)
        if marking { ids.insert(rowId) } else { ids.remove(rowId) }
        myPlayersStore.set(ids, teamId: teamId, uid: authManager.user?.uid, roster: players)
        if marking, !myKidExplained {
            myKidJustMarked = player
        }
    }

    private var myKidExplanation: String {
        let name = myKidJustMarked?.name ?? "Your kid"
        let joined = joinedSource != nil
            ? " Games you track for this team count for them on your phone."
            : ""
        return "Only you see this. \(name) shows first in your game recaps, and is already checked when you send a game feed of just your kid's at-bats.\(joined)"
    }

    /// Their Moments (PlayerMoments.swift) - only when they have some.
    private func momentsButton(_ player: TeamPlayer) -> some View {
        let profile = person(for: player)
        return PlayerMomentsButton(
            name: player.name,
            hitterIds: (profile?.hitterIds ?? []) + [player.hitterId].compactMap { $0 },
            pitcherIds: (profile?.pitcherIds ?? []) + [player.pitcherId].compactMap { $0 }
        )
    }

    /// Archiving a player (Home's Players list or Link Profiles) is per
    /// user and hides them from every game's bench and batter picker, but
    /// the roster still lists them - so it has to say so, or a roster of
    /// six that offers one in a game looks broken. Same rule the game
    /// screen applies (`isArchivedPlayer` in PitchTrackerView).
    private func isPlayerArchived(_ player: TeamPlayer) -> Bool {
        player.pitcherId.map { authManager.archivedPitcherIds.contains($0) } ?? false
    }

    @ViewBuilder
    private func unarchivePlayerAction(_ player: TeamPlayer) -> some View {
        if isPlayerArchived(player) {
            Button {
                // Every record of the person, matching what Archive hid.
                let ids = person(for: player)?.pitcherIds ?? []
                authManager.setPitchers(ids.isEmpty ? [player.pitcherId].compactMap { $0 } : ids, archived: false)
            } label: {
                Label("Unarchive", systemImage: "archivebox")
            }
            .tint(.orange)
        }
    }

    /// Renames and re-designates in one pass. The designation half is the
    /// only way to stamp a team created before designations existed, so Save
    /// stays enabled on the name alone - demanding all four here would leave
    /// a legacy team unrenameable until its coach filled them in.
    private var renameTeamSheet: some View {
        NavigationView {
            Form {
                Section("Name") {
                    TextField("Team name", text: $renameTeamText)
                }
                Section("Designation") {
                    TeamDesignationForm(draft: $editTeamDesignation, showsTitle: false)
                }
            }
            .navigationTitle("Edit Team")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        isRenamingTeam = false
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        renameTeam()
                    }
                    .disabled(renameTeamText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    // MARK: - Cross-team

    private var profiles: [PlayerProfile] {
        PlayerLinks.profiles(rosterEntries: rosterEntries, pitchers: myPitchers, players: myPlayers)
    }

    private func person(for player: TeamPlayer) -> PlayerProfile? {
        PlayerLinks.profile(containing: player, in: profiles)
    }

    /// Every team this player is on (this one included), for the stats
    /// sheets' Teams filter row.
    private func teamsForStats(_ player: TeamPlayer) -> [Team] {
        let teams = person(for: player)?.teams ?? []
        return (teams.isEmpty ? [selection.team] : teams).sorted(by: Team.listOrder)
    }

    /// "Also on 14U" under a roster row.
    @ViewBuilder
    private func crossTeamCaption(_ player: TeamPlayer) -> some View {
        let others = person(for: player)?.otherTeams(than: selection.team.id) ?? []
        if !others.isEmpty {
            Label("Also on \(PlayerLinks.teamList(others))", systemImage: "link")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func reloadEverything() {
        refreshPlayers()
        refreshPlayerDirectory()
        authManager.loadMyPlayers { myPlayers = $0 }
        authManager.loadPitchers { myPitchers = $0 }
        authManager.loadHitters { myHitters = $0 }
    }

    /// Player Details itself lives in PlayerDetailsSheet.swift, shared with
    /// the game screen's lineup sheet; this roster adds only the stats
    /// buttons beside the name.
    private func editPlayerSheet(_ player: TeamPlayer) -> some View {
        let otherTeams = person(for: player)?.otherTeams(than: selection.team.id) ?? []
        return statsSheets(
            PlayerDetailsSheet(
                player: player,
                teamId: selection.team.id ?? "",
                teamName: teamName,
                otherTeams: otherTeams,
                nameAccessory: {
                    if player.pitcherId != nil {
                        statsButton("Pitching") { openPitchingStats(player) }
                    }
                    if player.hitterId != nil {
                        statsButton("Hitting & Fielding") { openHittingStats(player) }
                    }
                },
                onCancel: { editingPlayer = nil },
                onSaved: { _, renamed in
                    if renamed {
                        refreshPlayerDirectory()
                        authManager.loadMyPlayers { myPlayers = $0 }
                        authManager.loadPitchers { myPitchers = $0 }
                        authManager.loadHitters { myHitters = $0 }
                    } else {
                        editingPlayer = nil
                        refreshPlayers()
                    }
                }
            )
        )
    }

    /// Borderless so two buttons can share a Form row - with the default
    /// style the whole row is one tap target and fires both.
    private func statsButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .foregroundStyle(Color.white)
                .background(Capsule().fill(Color.pitchMarkActiveGray))
        }
        .buttonStyle(.borderless)
        .fixedSize()
    }

    private func beginEditing(_ player: TeamPlayer) {
        editingPlayer = player
    }

    private func openPitchingStats(_ player: TeamPlayer) {
        statsPitcherIds = person(for: player)?.pitcherIds ?? []
        statsTeams = teamsForStats(player)
        statsPitcher = myPitchers.first(where: { $0.id == player.pitcherId })
    }

    private func openHittingStats(_ player: TeamPlayer) {
        statsHitterIds = person(for: player)?.hitterIds ?? []
        statsTeams = teamsForStats(player)
        statsHitter = myHitters.first(where: { $0.id == player.hitterId })
    }

    /// `myTeams` (memberships included - the stats sheets need them) plus
    /// every team's roster, which the "Also on" captions are built from.
    private func refreshPlayerDirectory() {
        authManager.loadMyTeams { teams, _ in
            myTeams = teams
            let justTeams = teams.map { $0.team }
            authManager.loadPlayerRosterEntries(for: justTeams) { entries in
                rosterEntries = entries
            }
        }
    }

    private func loadJoinedGames() {
        guard joinedSource != nil, let teamId = selection.team.id else { return }
        if JoinedTeamDemo.isOn {
            joinedGames = JoinedTeamDemo.games
            return
        }
        isLoadingJoinedGames = true
        authManager.loadJoinedTeamGames(ownerUid: selection.team.createdByUid, teamId: teamId) { games in
            joinedGames = games
            isLoadingJoinedGames = false
        }
    }

    private func refreshPlayers() {
        guard let teamId = selection.team.id else { return }
        if JoinedTeamDemo.isOn {
            players = JoinedTeamDemo.players
            return
        }
        authManager.loadTeamPlayers(teamId: teamId) { loaded in
            players = loaded
            // Self-healing backfill for anyone created before every player
            // always got both links - silent, no designation step needed.
            // The creator's job: a member can't write the roster.
            for player in loaded where isTeamOwner && (player.pitcherId == nil || player.hitterId == nil) {
                authManager.ensureTeamPlayerHasPitcherAndHitter(teamId: teamId, teamPlayer: player) { updated in
                    if let idx = players.firstIndex(where: { $0.id == updated.id }) {
                        players[idx] = updated
                    }
                }
            }
        }
    }

    private func addPlayer() {
        guard let teamId = selection.team.id else { return }
        guard let name = NumberOnlyName.savedName(typed: newPlayerName, jersey: newPlayerJersey,
                                                  numberOnly: newPlayerNumberOnly) else { return }
        let jersey = newPlayerJersey.trimmingCharacters(in: .whitespaces)
        addPlayerErrorMessage = nil
        authManager.addTeamPlayerCreatingNewPlayer(
            teamId: teamId,
            name: name,
            jerseyNumber: jersey.isEmpty ? nil : jersey,
            positions: newPlayerPositions.isEmpty ? nil : Array(newPlayerPositions),
            battingSide: newPlayerBattingSide
        ) { result in
            switch result {
            case .success:
                newPlayerName = ""
                newPlayerJersey = ""
                newPlayerNumberOnly = false
                newPlayerPositions = []
                newPlayerBattingSide = nil
                reloadEverything()
            case .failure(let error):
                addPlayerErrorMessage = error.localizedDescription
            }
        }
    }

    private func removePendingPlayer() {
        guard let player = playerPendingRemoval else { return }
        setArchived(player, archived: true)
        playerPendingRemoval = nil
    }

    private func setArchived(_ player: TeamPlayer, archived: Bool) {
        guard let teamId = selection.team.id, let playerId = player.id else { return }
        authManager.setTeamPlayerArchived(teamId: teamId, playerId: playerId, archived: archived) { result in
            if case .success = result {
                refreshPlayers()
                // The "Also on" captions are built from the cross-team rows,
                // which skip archived ones.
                refreshPlayerDirectory()
            }
        }
    }

    @ViewBuilder
    private func removedPlayerRow(_ player: TeamPlayer) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let jersey = player.jerseyNumber, !jersey.isEmpty {
                    Text("#\(jersey)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if isTeamOwner {
                Button("Restore") { setArchived(player, archived: false) }
                    .buttonStyle(.bordered)
                    .font(.caption.weight(.semibold))
            }
        }
    }

    /// Per-user, so any member can archive - it only changes their own
    /// Teams list.
    @ViewBuilder
    private var archiveTeamButton: some View {
        if isTeamArchived {
            Button("Unarchive Team") {
                guard let teamId = selection.team.id else { return }
                authManager.setTeam(teamId, archived: false)
            }
        } else {
            Button("Archive Team") {
                if isInOpenGame {
                    openGameLockMessage = "\(teamName) is playing in the game that's open right now. Close the game first, then archive."
                } else {
                    showArchiveTeamDialog = true
                }
            }
        }
    }

    private func renameTeam() {
        guard let teamId = selection.team.id else { return }
        let name = renameTeamText.trimmingCharacters(in: .whitespaces)
        authManager.updateTeam(teamId: teamId, name: name, designation: editTeamDesignation.designation) { result in
            if case .success = result {
                teamName = name
                teamDesignation = editTeamDesignation.designation ?? teamDesignation
                isRenamingTeam = false
            }
        }
    }

    private func leaveTeam() {
        guard let teamId = selection.team.id else { return }
        authManager.leaveTeam(teamId: teamId) { result in
            if case .success = result {
                dismiss()
            }
        }
    }
}
