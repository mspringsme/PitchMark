//
//  GameSummaryViews.swift
//  PitchMark
//
//  The game summary on the past-game card and a joined team's game
//  (GameSummary.swift has the rules).
//

import SwiftUI
import FirebaseAuth

/// Loads a game's pitches and names, then shows its summary. `source` is
/// set for a team you joined (the coach's game).
struct GameSummaryLoader: View {
    let game: Game
    let ownerUid: String?
    var source: TeamGamesSource? = nil
    let ourTeamName: String
    let opponentName: String

    @EnvironmentObject var authManager: AuthManager
    @ObservedObject private var myPlayersStore = MyPlayersStore.shared
    @State private var pitches: [PitchEvent] = []
    @State private var runners: [RunnerEvent] = []
    @State private var roster: [TeamPlayer] = []
    @State private var opponents: [TeamPlayer] = []
    @State private var clips: [Moment] = []
    @State private var loaded = false
    /// The family's own games of the same scheduled game - their clips
    /// belong to this recap too.
    var relatedGameIds: [String] = []

    private var input: GameSummaryInput {
        var names: [String: String] = [:]
        for player in roster + opponents {
            if let id = player.hitterId { names[id] = player.name }
            if let id = player.pitcherId { names[id] = player.name }
        }
        let mine = myPlayersStore.ids(teamId: game.teamId)
        return GameSummaryInput(
            pitches: pitches, runners: runners, ourTeamId: game.teamId,
            ourTeamName: ourTeamName.isEmpty ? "Our team" : ourTeamName,
            opponentName: opponentName.isEmpty ? "Opponent" : opponentName,
            ourHitterIds: Set(roster.compactMap(\.hitterId)), ourPitcherIds: Set(roster.compactMap(\.pitcherId)),
            names: names,
            myPlayers: TeamStatsBlend.MyPlayers(rosterRows: roster.filter { mine.contains($0.id ?? "") }))
    }

    var body: some View {
        Group {
            if loaded {
                GameSummarySection(summary: GameSummaryRules.summary(input), allPitches: pitches,
                                   ourTeamName: input.ourTeamName, opponentName: input.opponentName,
                                   clips: clips)
            } else {
                Section("Summary") { ProgressView() }
            }
        }
        // The replay sheet is presented by the screen's root
        // (CardReplayPresenter on PastGameCard / the summary screen) - a
        // sheet from inside a List section didn't open.
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        myPlayersStore.load(uid: authManager.user?.uid)
        if GameSummaryDemo.isOn {
            pitches = GameSummaryDemo.pitches
            roster = GameSummaryDemo.roster
            clips = ClipRecapDemo.moments
            loaded = true
            return
        }
        // This phone's clips of the game (ClipRecap.swift).
        let gameIds = Set(([game.id].compactMap { $0 }) + relatedGameIds)
        authManager.loadMoments { moments in
            clips = ClipRecapRules.gameClips(moments, gameIds: gameIds)
        }
        guard let gameId = game.id else { loaded = true; return }
        let group = DispatchGroup()
        let pitchSource = source ?? ownerUid.map { TeamGamesSource(ownerUid: $0) }
        if let pitchSource {
            group.enter()
            pitchSource.pitchEvents(gameIds: [gameId], authManager: authManager) { events in
                pitches = events
                group.leave()
            }
            group.enter()
            pitchSource.runnerEvents(gameIds: [gameId]) { events in
                runners = events
                group.leave()
            }
        }
        if let teamId = game.teamId, !teamId.isEmpty {
            group.enter()
            authManager.loadTeamPlayers(teamId: teamId) { players in
                roster = players
                group.leave()
            }
        }
        if let awayId = game.awayTeamId, !awayId.isEmpty {
            group.enter()
            authManager.loadTeamPlayers(teamId: awayId) { players in
                opponents = players
                group.leave()
            }
        }
        group.notify(queue: .main) { loaded = true }
    }
}

struct GameSummarySection: View {
    let summary: GameSummary
    let allPitches: [PitchEvent]
    let ourTeamName: String
    let opponentName: String
    var clips: [Moment] = []
    @Environment(\.openGameClip) private var openClip

    var body: some View {
        if summary.hasPlay {
            Section("Line Score") {
                LineScoreView(innings: summary.innings, ourTeamName: ourTeamName, opponentName: opponentName)
            }
            if !summary.keyPlays.isEmpty {
                Section("Key Plays") {
                    ForEach(summary.keyPlays) { play in
                        KeyPlayRow(play: play, pitch: allPitches.first { $0.identity == play.id }, allPitches: allPitches,
                                   clip: ClipRecapRules.clip(forPitch: play.id, in: clips)
                                       .map { ClipTarget(momentId: $0.moment.id ?? "", seconds: $0.seconds) })
                    }
                }
            }
            if !summary.hitters.isEmpty || !summary.pitchers.isEmpty || summary.topFielder != nil {
                Section("Standouts") {
                    ForEach(summary.hitters.prefix(3)) { hitter in
                        standout(hitter.name, hitter.text, systemImage: "figure.baseball", mine: hitter.isMine)
                    }
                    ForEach(summary.pitchers) { pitcher in
                        standout(pitcher.name, pitcher.text, systemImage: "baseball", mine: pitcher.isMine)
                    }
                    if let fielder = summary.topFielder {
                        standout(fielder.name, fielder.text, systemImage: "baseball.diamond.bases", mine: false)
                    }
                }
            }
        }
        GameClipsSection(clips: clips, open: Binding(get: { nil }, set: { target in
            if let target { openClip?(target) }
        }))
    }

    private func standout(_ name: String, _ text: String, systemImage: String, mine: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Label(name, systemImage: systemImage)
                .font(.subheadline.weight(mine ? .bold : .semibold))
            Spacer()
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("summary.standout")
    }
}

struct LineScoreView: View {
    let innings: [GameSummary.Inning]
    let ourTeamName: String
    let opponentName: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .center, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    Text("").gridColumnAlignment(.leading)
                    ForEach(innings, id: \.number) { Text("\($0.number)").foregroundStyle(.secondary) }
                    Text("R").bold()
                }
                row(ourTeamName, innings.map(\.us))
                row(opponentName, innings.map(\.them))
            }
            .font(.subheadline.monospacedDigit())
            .padding(.vertical, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summary.lineScore")
    }

    private func row(_ name: String, _ runs: [Int?]) -> some View {
        GridRow {
            Text(name).lineLimit(1).frame(maxWidth: 110, alignment: .leading)
            ForEach(Array(runs.enumerated()), id: \.offset) { Text($0.element.map(String.init) ?? "–") }
            Text("\(runs.compactMap { $0 }.reduce(0, +))").bold()
        }
    }
}

struct KeyPlayRow: View {
    let play: GameSummary.KeyPlay
    let pitch: PitchEvent?
    let allPitches: [PitchEvent]
    var clip: ClipTarget? = nil
    @Environment(\.pitchCardReplay) private var replay
    @Environment(\.openGameClip) private var openClip

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(GameSummaryRules.ordinal(play.inning))
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .leading)
            Text(play.sentence)
                .font(.subheadline.weight(play.isMine ? .semibold : .regular))
                .frame(maxWidth: .infinity, alignment: .leading)
            if let clip, let openClip {
                Button {
                    openClip(clip)
                } label: {
                    Label("Clip", systemImage: "video.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.bordered)
                .tint(Color.pitchMarkActiveGray)
                .accessibilityIdentifier("summary.clip")
            }
            if let pitch, let replay, replay.canReplay(pitch, allPitches) {
                Button {
                    replay.open(pitch, allPitches)
                } label: {
                    Label("Replay", systemImage: "play.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.bordered)
                .tint(Color.pitchMarkActiveGray)
                .accessibilityIdentifier("summary.replay")
            }
        }
        // Contain, or the row's id hides the Replay button's own.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summary.keyPlay")
    }
}

// MARK: - UI tests

/// `-UITestGameSummary`: the past-game card's summary from in-memory
/// pitches (Reds vs. Storm: Maya doubles in two in the 1st; a 6-4-3 double
/// play ends the Storm's 1st).
enum GameSummaryDemo {
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-UITestGameSummary") }

    static var roster: [TeamPlayer] {
        var maya = TeamPlayer(name: "Maya", jerseyNumber: "7", createdByUid: "coach")
        maya.id = "tp-maya"; maya.hitterId = "h-maya"; maya.pitcherId = "p-maya"
        var juju = TeamPlayer(name: "Juju", jerseyNumber: "12", createdByUid: "coach")
        juju.id = "tp-juju"; juju.hitterId = "h-juju"; juju.pitcherId = "p-juju"
        return [maya, juju]
    }

    static var pitches: [PitchEvent] {
        let start = Date().addingTimeInterval(-86_400)
        func pitch(_ n: Int, outcome: String?, hitter: String?, pitcher: String, fielding: String,
                   play: BasePlay? = nil, location: String = "Strike Middle") -> PitchEvent {
            var e = PitchEvent(
                id: "gs-\(n)", timestamp: start.addingTimeInterval(Double(n) * 30),
                pitch: "4 Seam", location: location, codes: ["X7"], isStrike: true, isBall: false, mode: .game,
                calledPitch: nil, batterSide: .right, templateId: nil, strikeSwinging: false, wildPitch: false,
                passedBall: false, strikeLooking: false, outcome: outcome,
                descriptor: outcome == nil ? nil : "Line, Hit", errorOnPlay: false,
                battedBallRegion: outcome == nil ? nil : "Deep Left", battedBallType: outcome == nil ? nil : "Field",
                battedBallTapX: outcome == nil ? nil : 0.3, battedBallTapY: outcome == nil ? nil : 0.25,
                gameId: "ui-summary", opponentJersey: "9", opponentBatterId: nil, pitcherId: pitcher)
            e.hitterId = hitter
            e.fieldingTeamId = fielding
            e.play = play
            return e
        }
        let double = BasePlay(batterCredit: "2B", moves: [
            RunnerMove(runner: RunnerMove.batterKey, from: 0, to: 2),
            RunnerMove(runner: "r1", from: 1, to: Base.scored),
            RunnerMove(runner: "r2", from: 2, to: Base.scored)])
        let dp = BasePlay(batterCredit: "OUT", moves: [
            RunnerMove(runner: RunnerMove.batterKey, from: 0, to: Base.out),
            RunnerMove(runner: "r1", from: 1, to: Base.out)])
        return [
            pitch(1, outcome: "2B", hitter: "h-maya", pitcher: "p-storm", fielding: "storm", play: double),
            pitch(2, outcome: "Out", hitter: nil, pitcher: "p-juju", fielding: "ui-reds", play: dp)
        ]
    }
}
