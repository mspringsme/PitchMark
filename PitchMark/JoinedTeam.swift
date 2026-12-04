//
//  JoinedTeam.swift
//  PitchMark
//
//  A team you were invited to, seen as your own (2026-12-01, user's calls):
//  every invited member (Scheduler or Family) sees the team under My Teams
//  with its roster, the creator's tracked games (pitch cards + Replay) and
//  stats - view only. Stats come from this team's games only; the coach's
//  career records (/pitchers, /hitters) stay owner-only.
//
//  Rules: firestore.rules "JOINED TEAM VIEW" (users/{creator}/games for a
//  member of the game's team, with its pitchEvents / runnerEvents).
//  Rules tests: rules-tests/tests/joinedTeam.test.mjs.
//

import SwiftUI
import FirebaseFirestore
import Combine
import FirebaseAuth

enum JoinedTeamRules {
    /// Someone looking at a team they didn't create: view only, and the
    /// team's games are the creator's.
    static func isViewer(team: Team, uid: String?) -> Bool {
        guard let uid, !uid.isEmpty else { return true }
        return team.createdByUid != uid
    }

    /// The teams you joined (not created / coached) - listed under My Teams.
    static func joined(_ entries: [(team: Team, membership: TeamMembership)], uid: String)
        -> [(team: Team, membership: TeamMembership)] {
        entries.filter { !TeamAccessRules.coaches(team: $0.team, membership: $0.membership, uid: uid) }
    }

    /// "Family" / "Scheduler" - the row's caption.
    static func roleLabel(_ membership: TeamMembership) -> String {
        membership.roles.contains(.assistant) ? "Scheduler" : "Family"
    }

    /// The creator's games for this team (either side), once each, newest
    /// first; archived ones left out.
    static func teamGames(_ games: [Game], teamId: String) -> [Game] {
        var seen = Set<String>()
        return games.filter { game in
            guard let id = game.id, !seen.contains(id),
                  game.teamId == teamId || game.awayTeamId == teamId,
                  game.archivedAt == nil else { return false }
            seen.insert(id)
            return true
        }
        .sorted { $0.date > $1.date }
    }

    /// A player's pitches thrown, from the team's games.
    static func pitched(_ events: [PitchEvent], pitcherIds: Set<String>) -> [PitchEvent] {
        events.filter { pitcherIds.contains($0.pitcherId ?? "") }
    }

    /// A player's pitches seen at the plate, from the team's games.
    static func batted(_ events: [PitchEvent], hitterIds: Set<String>) -> [PitchEvent] {
        events.filter { hitterIds.contains($0.hitterId ?? "") }
    }

    /// What a game row shows: the final, else the scoreboard once there's
    /// a run on it.
    static func score(of game: Game) -> FinalScore? {
        if let final = game.finalScore { return final }
        guard game.us + game.them > 0 else { return nil }
        return FinalScore(ours: game.us, theirs: game.them)
    }
}

/// Where a joined team's games and their pitches come from: the creator's
/// account, blended with the parent's own tracked games for the team when
/// `mine` is set (TeamStatsBlend). In UI tests it's in memory.
struct TeamGamesSource {
    let ownerUid: String
    var demoEvents: [String: [PitchEvent]]? = nil
    var mine: Mine? = nil

    /// The parent's own games for this team and their children.
    struct Mine {
        let uid: String
        let pairing: TeamStatsBlend.Pairing
        let players: TeamStatsBlend.MyPlayers
        var demoEvents: [String: [PitchEvent]]? = nil
        let gamesYouTracked: Int
    }

    /// "Includes 2 games you tracked" - nil when nothing of yours counts.
    var blendNote: String? {
        guard let n = mine?.gamesYouTracked, n > 0 else { return nil }
        return "Includes \(n) game\(n == 1 ? "" : "s") you tracked."
    }

    /// The requested games split into the coach's and the parent's own
    /// (only those the coach didn't track; a paired one rides its coach game).
    private func split(_ gameIds: [String]) -> (coach: [String], extraMine: [String]) {
        let extra = Set(mine?.pairing.extraMine ?? [])
        let ids = Array(Set(gameIds.filter { !$0.isEmpty }))
        return (ids.filter { !extra.contains($0) }, ids.filter { extra.contains($0) })
    }

    private func load(owner: String, demo: [String: [PitchEvent]]?, gameIds: [String], authManager: AuthManager,
                      completion: @escaping ([String: [PitchEvent]]) -> Void) {
        if let demo {
            completion(Dictionary(uniqueKeysWithValues: gameIds.map { ($0, demo[$0] ?? []) }))
            return
        }
        guard !gameIds.isEmpty else { completion([:]); return }
        var byGame: [String: [PitchEvent]] = [:]
        let group = DispatchGroup()
        for gameId in gameIds {
            group.enter()
            authManager.loadGamePitchEvents(ownerUserId: owner, gameId: gameId) { events in
                DispatchQueue.main.async {
                    byGame[gameId] = events.map { var e = $0; if e.gameId == nil { e.gameId = gameId }; return e }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { completion(byGame) }
    }

    /// The coach's and the parent's pitches for these games, by game.
    private func loadBoth(gameIds: [String], authManager: AuthManager,
                          completion: @escaping (_ coach: [String: [PitchEvent]], _ mine: [String: [PitchEvent]],
                                                 _ pairing: TeamStatsBlend.Pairing) -> Void) {
        let (coachIds, extraIds) = split(gameIds)
        var pairing = TeamStatsBlend.Pairing()
        if let mine {
            pairing.mineFor = mine.pairing.mineFor.filter { coachIds.contains($0.key) }
            pairing.extraMine = extraIds
        }
        let myIds = Array(pairing.mineFor.values) + pairing.extraMine
        load(owner: ownerUid, demo: demoEvents, gameIds: coachIds, authManager: authManager) { coach in
            guard let mine = self.mine, !myIds.isEmpty else {
                completion(coach, [:], pairing)
                return
            }
            self.load(owner: mine.uid, demo: mine.demoEvents, gameIds: myIds, authManager: authManager) { own in
                completion(coach, own, pairing)
            }
        }
    }

    /// Batting and pitching: blended per TeamStatsBlend.
    func pitchEvents(gameIds: [String], authManager: AuthManager, completion: @escaping ([PitchEvent]) -> Void) {
        loadBoth(gameIds: gameIds, authManager: authManager) { coach, own, pairing in
            completion(TeamStatsBlend.allPitches(coach: coach, mine: own, pairing: pairing,
                                                 players: self.mine?.players ?? .init()))
        }
    }

    /// Fielding: the team's from the coach where they tracked it, the
    /// child's own line from the parent's game.
    func fieldingEvents(gameIds: [String], authManager: AuthManager,
                        completion: @escaping (TeamStatsBlend.Fielding) -> Void) {
        loadBoth(gameIds: gameIds, authManager: authManager) { coach, own, pairing in
            completion(TeamStatsBlend.allFielding(coach: coach, mine: own, pairing: pairing,
                                                  players: self.mine?.players ?? .init()))
        }
    }

    func runnerEvents(gameIds: [String], completion: @escaping ([RunnerEvent]) -> Void) {
        if demoEvents != nil { completion([]); return }
        let (coachIds, extraIds) = split(gameIds)
        RunnerEventStore.loadForGames(ownerUid: ownerUid, gameIds: coachIds) { coachEvents in
            guard let mine = self.mine else { completion(coachEvents); return }
            let paired = mine.pairing.mineFor.filter { coachIds.contains($0.key) }
            let myIds = Array(paired.values) + extraIds
            RunnerEventStore.loadForGames(ownerUid: mine.uid, gameIds: myIds) { myEvents in
                var pairing = TeamStatsBlend.Pairing()
                pairing.mineFor = paired
                pairing.extraMine = extraIds
                completion(TeamStatsBlend.allRunners(coach: Dictionary(grouping: coachEvents) { $0.gameId ?? "" },
                                                     mine: Dictionary(grouping: myEvents) { $0.gameId ?? "" },
                                                     pairing: pairing, players: mine.players))
            }
        }
    }
}

/// Which players on each joined team are this parent's own (My Players,
/// 2026-12-02). Saved in the parent's account
/// (`users/{uid}/meta/myPlayers`, the meta rule); the coach never sees it.
@MainActor
final class MyPlayersStore: ObservableObject {
    static let shared = MyPlayersStore()
    /// Team id -> roster row (TeamPlayer) ids.
    @Published private(set) var byTeam: [String: [String]] = [:]
    private var loadedUid: String? = nil

    func ids(teamId: String?) -> Set<String> {
        Set(byTeam[teamId ?? ""] ?? [])
    }

    func load(uid: String?) {
        guard let uid, uid != loadedUid else { return }
        loadedUid = uid
        Firestore.firestore().collection("users").document(uid).collection("meta").document("myPlayers")
            .getDocument { snapshot, error in
                if let error { debugLog("❌ myPlayers load:", error.localizedDescription) }
                let teams = snapshot?.data()?["teams"] as? [String: [String]] ?? [:]
                Task { @MainActor in self.byTeam = teams }
            }
    }

    func set(_ ids: Set<String>, teamId: String, uid: String?) {
        byTeam[teamId] = ids.sorted()
        guard let uid else { return }   // signed out (UI tests): this session only
        Firestore.firestore().collection("users").document(uid).collection("meta").document("myPlayers")
            .setData(["teams": [teamId: ids.sorted()]], merge: true) { error in
                if let error { debugLog("❌ myPlayers save:", error.localizedDescription) }
            }
    }
}

/// My Players: the parent checks their own child(ren) on the team.
struct MyPlayersSheet: View {
    let teamName: String
    let players: [TeamPlayer]
    @State var selected: Set<String>
    let onSave: (Set<String>) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(players, id: \.id) { player in
                        let id = player.id ?? ""
                        Button {
                            if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
                        } label: {
                            HStack {
                                Text(player.jerseyNumber.map { "#\($0) " } ?? "").foregroundStyle(.secondary)
                                    + Text(player.name)
                                Spacer()
                                if selected.contains(id) {
                                    Image(systemName: "checkmark").foregroundStyle(.primary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("myPlayers.\(player.name)")
                        .accessibilityAddTraits(selected.contains(id) ? .isSelected : [])
                    }
                } footer: {
                    Text("Games you track for \(teamName) count for your players on this phone - the coach's games for everyone else. Only you see this.")
                }
            }
            .navigationTitle("My Players")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        onSave(selected)
                        dismiss()
                    }
                    .accessibilityIdentifier("myPlayers.save")
                }
            }
        }
    }
}

extension TeamGamesSource {
    /// A joined team's source: the creator's games, blended with this
    /// parent's own games for the team and their My Players.
    @MainActor
    static func joined(team: Team, coachGames: [Game], myGames: [Game], uid: String?,
                       roster: [TeamPlayer], myPlayerRowIds: Set<String>) -> TeamGamesSource {
        let demo = JoinedTeamDemo.isOn
        var source = demo ? JoinedTeamDemo.source : TeamGamesSource(ownerUid: team.createdByUid)
        let mineGames = JoinedTeamRules.teamGames(myGames, teamId: team.id ?? "")
        let ownerUid = demo ? "uitest-family" : uid
        guard let ownerUid, !mineGames.isEmpty else { return source }
        let players = TeamStatsBlend.MyPlayers(rosterRows: roster.filter { myPlayerRowIds.contains($0.id ?? "") })
        let pairing = TeamStatsBlend.pair(coach: coachGames, mine: mineGames)
        source.mine = Mine(uid: ownerUid, pairing: pairing, players: players,
                           demoEvents: demo ? JoinedTeamDemo.myEvents : nil,
                           gamesYouTracked: TeamStatsBlend.gamesYouTracked(pairing, players: players))
        return source
    }
}

extension AuthManager {
    /// The creator's tracked games for a team you joined (rules: JOINED
    /// TEAM VIEW). Two queries - the team on either side.
    func loadJoinedTeamGames(ownerUid: String, teamId: String, completion: @escaping ([Game]) -> Void) {
        let games = Firestore.firestore().collection("users").document(ownerUid).collection("games")
        let group = DispatchGroup()
        // Appended on the main actor only, so no lock.
        var all: [Game] = []
        for field in ["teamId", "awayTeamId"] {
            group.enter()
            games.whereField(field, isEqualTo: teamId).getDocuments { snapshot, error in
                if let error { debugLog("❌ loadJoinedTeamGames(\(field)) error:", error.localizedDescription) }
                let docs = snapshot?.documents ?? []
                // Game decodes on the main actor (as loadGames does).
                Task { @MainActor in
                    let decoded = docs.compactMap { try? $0.data(as: Game.self) }
                    all.append(contentsOf: decoded)
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { completion(JoinedTeamRules.teamGames(all, teamId: teamId)) }
    }
}

// MARK: - The team's games (roster screen, members)

struct JoinedTeamGamesSection: View {
    let team: Team
    let games: [Game]
    /// The parent's own games for the team (marked Yours).
    var myGameIds: Set<String> = []
    var note: String? = nil
    let source: TeamGamesSource
    /// Pitcher id -> name, from the roster, for the cards' headers.
    let pitcherNames: [String: String]
    let isLoading: Bool

    /// A game's cards come from whoever tracked it.
    private func gameSource(_ game: Game) -> TeamGamesSource {
        guard myGameIds.contains(game.id ?? ""), let mine = source.mine else {
            return TeamGamesSource(ownerUid: source.ownerUid, demoEvents: source.demoEvents)
        }
        return TeamGamesSource(ownerUid: mine.uid, demoEvents: mine.demoEvents)
    }

    var body: some View {
        Section {
            if isLoading && games.isEmpty {
                ProgressView()
            } else if games.isEmpty {
                Text("No tracked games yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(games, id: \.id) { game in
                    NavigationLink {
                        JoinedGameView(team: team, game: game, source: gameSource(game), pitcherNames: pitcherNames,
                                       relatedGameIds: games.filter { other in
                                           myGameIds.contains(other.id ?? "") && other.id != game.id
                                               && other.scheduledGameId != nil && other.scheduledGameId == game.scheduledGameId
                                       }.compactMap(\.id))
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("vs. \(game.opponent)")
                                        .font(.subheadline.weight(.semibold))
                                    if myGameIds.contains(game.id ?? "") {
                                        Text("Yours")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(Color(.systemGray5)))
                                            .accessibilityIdentifier("joinedTeam.yours")
                                    }
                                }
                                Text(game.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let score = JoinedTeamRules.score(of: game) {
                                Text(game.finalScore != nil ? score.label : "\(score.ours)–\(score.theirs)")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                            }
                        }
                    }
                    .accessibilityIdentifier("joinedTeam.game")
                }
            }
        } header: {
            Text("Games")
        } footer: {
            Text(myGameIds.isEmpty ? "Games the coach tracked. View only."
                 : "Games the coach tracked, and yours. " + (note ?? ""))
        }
    }
}

/// One of the creator's games, read only: score and the pitch cards, each
/// with Replay.
struct JoinedGameView: View {
    let team: Team
    let game: Game
    let source: TeamGamesSource
    let pitcherNames: [String: String]
    /// The family's own game(s) of the same scheduled game (their clips).
    var relatedGameIds: [String] = []

    @EnvironmentObject var authManager: AuthManager
    @State private var events: [PitchEvent] = []
    @State private var isLoading = true
    @State private var autoPlayId: String? = nil

    private var matchup: CardMatchupNames {
        game.awayTeamId == team.id
            ? CardMatchupNames(homeTeamId: game.teamId, homeName: game.opponent, awayTeamId: game.awayTeamId, awayName: team.name)
            : CardMatchupNames(homeTeamId: game.teamId, homeName: team.name, awayTeamId: game.awayTeamId, awayName: game.opponent)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                header
                // The game's summary (GameSummary, 2026-12-03).
                NavigationLink {
                    List {
                        GameSummaryLoader(game: game, ownerUid: source.ownerUid, source: source,
                                          ourTeamName: team.name, opponentName: game.opponent,
                                          relatedGameIds: relatedGameIds)
                    }
                    .modifier(CardReplayPresenter(autoPlayId: .constant(nil)))
                    .modifier(GameClipPresenter())
                    .navigationTitle("Summary")
                    .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("Game Summary", systemImage: "list.bullet.rectangle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .tint(Color.pitchMarkActiveGray)
                .accessibilityIdentifier("joinedGame.summary")
                if isLoading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if events.isEmpty {
                    Text("No pitches recorded in this game.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(events.sorted { $0.timestamp > $1.timestamp }, id: \.identity) { event in
                        PitchResultCard(
                            event: event,
                            allEvents: events,
                            games: [game],
                            templateName: "",
                            selectedPlayerName: pitcherNames[event.pitcherId ?? ""] ?? "Pitcher",
                            matchup: matchup
                        )
                    }
                }
            }
            .padding(16)
        }
        .modifier(CardReplayPresenter(autoPlayId: $autoPlayId))
        .navigationTitle("vs. \(game.opponent)")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("joinedGame.screen")
        .onAppear {
            guard let id = game.id else { isLoading = false; return }
            source.pitchEvents(gameIds: [id], authManager: authManager) { loaded in
                events = loaded
                isLoading = false
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(game.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("View only")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let score = JoinedTeamRules.score(of: game) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(game.finalScore != nil ? score.label : "\(score.ours)–\(score.theirs)")
                        .font(.title3.bold())
                        .monospacedDigit()
                    Text(game.finalScore != nil ? "Final" : "Scoreboard")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - A joined team's player, from Home's Players list

/// The player sheet for someone on a team you joined: the coach's games
/// for that team are loaded first, then the usual stats hub reads them.
/// No edit actions - the roster is the coach's.
struct JoinedPlayerStatsHub: View {
    let name: String
    let team: Team
    let pitcherId: String?
    let hitterId: String?
    let isPitcher: Bool
    /// This account's own games and the team's roster, for the blend.
    var myGames: [Game] = []
    var roster: [TeamPlayer] = []
    let moments: AnyView

    @EnvironmentObject var authManager: AuthManager
    @ObservedObject private var myPlayersStore = MyPlayersStore.shared
    @State private var coachGames: [Game] = []
    @State private var loaded = false

    private var source: TeamGamesSource {
        TeamGamesSource.joined(team: team, coachGames: coachGames, myGames: myGames, uid: authManager.user?.uid,
                               roster: roster, myPlayerRowIds: myPlayersStore.ids(teamId: team.id))
    }

    private var games: [Game] {
        TeamStatsBlend.statsGames(coach: coachGames, mine: JoinedTeamRules.teamGames(myGames, teamId: team.id ?? ""))
    }

    var body: some View {
        Group {
            if loaded {
                PlayerStatsHub(
                    name: name,
                    pitcher: isPitcher ? pitcherId.map {
                        Pitcher(id: $0, name: name, templateId: nil, ownerUid: team.createdByUid,
                                sharedWith: [], claimedByUid: nil)
                    } : nil,
                    hitter: hitterId.map { Hitter(id: $0, name: name, ownerUid: team.createdByUid) },
                    pitcherIds: pitcherId.map { [$0] } ?? [],
                    hitterIds: hitterId.map { [$0] } ?? [],
                    games: games,
                    teams: [team],
                    actions: AnyView(EmptyView()),
                    roster: AnyView(Text("Joined · \(team.name)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)),
                    portraitPitcher: nil,
                    onSavePortrait: { _, _ in },
                    moments: moments,
                    gamesSource: source
                )
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            guard !loaded else { return }
            myPlayersStore.load(uid: authManager.user?.uid)
            if JoinedTeamDemo.isOn {
                coachGames = JoinedTeamDemo.games
                loaded = true
                return
            }
            guard let teamId = team.id else { loaded = true; return }
            authManager.loadJoinedTeamGames(ownerUid: team.createdByUid, teamId: teamId) { loadedGames in
                coachGames = loadedGames
                loaded = true
            }
        }
    }
}

// MARK: - UI tests

/// `-UITestJoinedTeam`: a Family member's view of a coach's team, in
/// memory (nobody signed in).
enum JoinedTeamDemo {
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-UITestJoinedTeam") }

    static var team: Team {
        var team = Team(name: "Reds", createdByUid: "uitest-coach")
        team.id = "uitest-joined"
        return team
    }

    static var membership: TeamMembership {
        TeamMembership(uid: "uitest-family", roles: [.parent], addedByUid: "uitest-coach")
    }

    static var players: [TeamPlayer] {
        var juju = TeamPlayer(name: "Juju", jerseyNumber: "12", createdByUid: "uitest-coach")
        juju.id = "tp-juju"
        juju.pitcherId = "p-juju"
        juju.hitterId = "h-juju"
        var maya = TeamPlayer(name: "Maya", jerseyNumber: "7", createdByUid: "uitest-coach")
        maya.id = "tp-maya"
        maya.pitcherId = "p-maya"
        maya.hitterId = "h-maya"
        return [juju, maya]
    }

    static var games: [Game] {
        var game = Game(opponent: "Storm", date: Date().addingTimeInterval(-86_400), jerseyNumbers: [])
        game.id = "uitest-joined-game"
        game.teamId = team.id
        game.us = 5
        game.them = 2
        game.finalUs = 5
        game.finalThem = 2
        game.finalizedAt = Date().addingTimeInterval(-80_000)
        game.scheduledGameId = "uitest-entry"
        return [game]
    }

    /// Juju pitches to Storm; Maya bats against Storm's pitcher (a single).
    static var events: [String: [PitchEvent]] {
        let start = Date().addingTimeInterval(-86_000)
        func pitch(_ n: Int, _ location: String, ball: Bool = false, outcome: String? = nil,
                   pitcherId: String?, hitterId: String?) -> PitchEvent {
            var e = PitchEvent(
                id: "jt-\(n)", timestamp: start.addingTimeInterval(Double(n) * 30),
                pitch: "4 Seam", location: location, codes: [],
                isStrike: !ball, isBall: ball, mode: .game, calledPitch: nil,
                batterSide: .right, templateId: nil, strikeSwinging: false, wildPitch: false, passedBall: false,
                strikeLooking: !ball && outcome == nil, outcome: outcome,
                descriptor: outcome == nil ? nil : "Line, Hit", errorOnPlay: false,
                battedBallRegion: outcome == nil ? nil : "Shallow Center",
                battedBallType: outcome == nil ? nil : "Field",
                battedBallTapX: outcome == nil ? nil : 0.5, battedBallTapY: outcome == nil ? nil : 0.36,
                gameId: games[0].id, opponentJersey: "9", opponentBatterId: nil, pitcherId: pitcherId
            )
            e.hitterId = hitterId
            if outcome == "1B" {
                e.play = BasePlay(batterCredit: "1B", moves: [RunnerMove(runner: RunnerMove.batterKey, from: 0, to: 1)])
            }
            return e
        }
        return [games[0].id ?? "": [
            pitch(1, "Ball In", ball: true, pitcherId: "p-juju", hitterId: nil),
            pitch(2, "Strike Middle", pitcherId: "p-juju", hitterId: nil),
            pitch(3, "Strike Middle", outcome: "1B", pitcherId: "p-storm", hitterId: "h-maya")
        ]]
    }

    static var source: TeamGamesSource { TeamGamesSource(ownerUid: "uitest-coach", demoEvents: events) }

    /// The parent's own game of the same scheduled game: Maya bats twice
    /// (a single, then a strikeout) - the coach only has her single.
    static var myGames: [Game] {
        var game = Game(opponent: "Storm", date: Date().addingTimeInterval(-86_400), jerseyNumbers: [])
        game.id = "uitest-my-game"
        game.teamId = team.id
        game.teamOwnerUid = "uitest-coach"
        game.scheduledGameId = "uitest-entry"
        return [game]
    }

    static var myEvents: [String: [PitchEvent]] {
        let base = events[games[0].id ?? ""] ?? []
        guard let single = base.last else { return [:] }
        var mine = single
        mine.id = "my-1"
        mine.gameId = myGames[0].id
        var k = single
        k.id = "my-2"
        k.gameId = myGames[0].id
        k.outcome = "K"
        k.descriptor = nil
        k.battedBallRegion = nil
        k.battedBallType = nil
        k.battedBallTapX = nil
        k.battedBallTapY = nil
        k.play = nil
        k.strikeSwinging = true
        return [myGames[0].id ?? "": [mine, k]]
    }
}

struct JoinedTeamUITestHarness: View {
    @EnvironmentObject var authManager: AuthManager

    var body: some View {
        TeamRosterView(selection: TeamEntrySelection(team: JoinedTeamDemo.team, membership: JoinedTeamDemo.membership))
            .environmentObject(authManager)
    }
}
