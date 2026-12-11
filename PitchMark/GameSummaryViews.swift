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
                // The inning-by-inning recap is for games you tracked -
                // never a joined team's view of the coach's game (`source`).
                GameSummarySection(summary: GameSummaryRules.summary(input), allPitches: pitches,
                                   ourTeamName: input.ourTeamName, opponentName: input.opponentName,
                                   clips: clips,
                                   recap: source == nil ? GameRecapRules.recap(input) : nil)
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
    /// The coach's inning-by-inning recap (GameRecap.swift), when shown.
    var recap: GameRecap? = nil
    @Environment(\.openGameClip) private var openClip

    var body: some View {
        if summary.hasPlay {
            Section("Line Score") {
                LineScoreView(innings: summary.innings, ourTeamName: ourTeamName, opponentName: opponentName)
            }
            if let recap, !recap.halves.isEmpty {
                GameRecapSections(recap: recap, ourTeamName: ourTeamName, opponentName: opponentName)
            }
            // Key plays and clips together, in the order they happened
            // (2026-12-04); a clip tied to a play is on that play's row.
            let timeline = PlaysAndClips.timeline(plays: summary.keyPlays, clips: clips)
            if !timeline.isEmpty {
                Section("Plays & Clips") {
                    ForEach(timeline) { item in
                        switch item {
                        case .play(let play, let clip):
                            KeyPlayRow(play: play, pitch: allPitches.first { $0.identity == play.id },
                                       allPitches: allPitches, clip: clip)
                        case .clip(let moment):
                            ClipTimelineRow(moment: moment) {
                                openClip?(ClipTarget(momentId: moment.id ?? "", seconds: 0))
                            }
                        }
                    }
                }
            }
            if !summary.hitters.isEmpty || !summary.pitchers.isEmpty || summary.topFielder != nil {
                Section("Standouts") {
                    ForEach(summary.hitters.prefix(3)) { hitter in
                        standout(hitter.name, hitter.text, systemImage: "figure.baseball", mine: hitter.isMine,
                                 clip: PlaysAndClips.standoutClip(playerId: hitter.id, isPitcher: false, plays: summary.keyPlays,
                                                                  pitches: allPitches, clips: clips))
                    }
                    ForEach(summary.pitchers) { pitcher in
                        standout(pitcher.name, pitcher.text, systemImage: "baseball", mine: pitcher.isMine,
                                 clip: PlaysAndClips.standoutClip(playerId: pitcher.id, isPitcher: true, plays: summary.keyPlays,
                                                                  pitches: allPitches, clips: clips))
                    }
                    if let fielder = summary.topFielder {
                        standout(fielder.name, fielder.text, systemImage: "baseball.diamond.bases", mine: false)
                    }
                }
            }
        }
        if !summary.hasPlay, !clips.isEmpty {
            // No plays recorded yet: just this phone's clips.
            Section("Plays & Clips") {
                ForEach(clips, id: \.id) { moment in
                    ClipTimelineRow(moment: moment) { openClip?(ClipTarget(momentId: moment.id ?? "", seconds: 0)) }
                }
            }
        }
    }

    private func standout(_ name: String, _ text: String, systemImage: String, mine: Bool,
                          clip: ClipTarget? = nil) -> some View {
        HStack(alignment: .center) {
            Label(name, systemImage: systemImage)
                .font(.subheadline.weight(mine ? .bold : .semibold))
            // Why they're first: your ♡ on the roster (My Kid, 2026-12-06).
            if mine {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(.pink)
                    .accessibilityLabel("My Kid")
            }
            Spacer()
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
            // Their play on video, when a clip is tied to it (2026-12-04).
            if let clip, let openClip {
                Button { openClip(clip) } label: {
                    Image(systemName: "video.fill").foregroundStyle(.primary)
                }
                .buttonStyle(.bordered)
                .tint(Color.pitchMarkActiveGray)
                .accessibilityLabel("\(name)'s clip")
                .accessibilityIdentifier("summary.standoutClip")
            }
        }
        .accessibilityElement(children: .contain)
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
            if play.isMine {
                Image(systemName: "heart.fill")
                    .font(.caption2)
                    .foregroundStyle(.pink)
                    .accessibilityLabel("My Kid")
            }
            // Compact icons, so the sentence keeps the room.
            if let clip, let openClip {
                Button {
                    openClip(clip)
                } label: {
                    Image(systemName: "video.fill").foregroundStyle(.primary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.bordered)
                .tint(Color.pitchMarkActiveGray)
                .accessibilityLabel("Clip")
                .accessibilityIdentifier("summary.clip")
            }
            if let pitch, let replay, replay.canReplay(pitch, allPitches) {
                Button {
                    replay.open(pitch, allPitches)
                } label: {
                    Image(systemName: "play.fill").foregroundStyle(.primary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.bordered)
                .tint(Color.pitchMarkActiveGray)
                .accessibilityLabel("Replay")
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


/// A clip in Plays & Clips that isn't tied to a play.
struct ClipTimelineRow: View {
    let moment: Moment
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 10) {
                Text(PlaysAndClips.start(of: moment).formatted(date: .omitted, time: .shortened))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 54, alignment: .leading)
                Image(systemName: "video.fill").foregroundStyle(.secondary)
                Text(moment.gameContext?.batterName.map { "Clip · \($0) at bat" } ?? "Clip")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "play.circle").foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("summary.yourClip")
    }
}

/// Inning by inning (GameRecap.swift): a section per inning, each half
/// with its at-bats and its one-line ending.
struct GameRecapSections: View {
    let recap: GameRecap
    let ourTeamName: String
    let opponentName: String

    var body: some View {
        ForEach(recap.innings, id: \.number) { inning in
            Section {
                ForEach(inning.halves) { half in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(half.weBatted ? "Offense · \(ourTeamName) batting" : "Defense · \(opponentName) batting")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        ForEach(half.lines) { line in
                            row(line)
                        }
                        Text(half.summary)
                            .font(.subheadline.italic())
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("recap.halfSummary")
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Inning \(inning.number)")
                    .accessibilityIdentifier("recap.inning.\(inning.number)")
            }
        }
    }

    @ViewBuilder
    private func row(_ line: GameRecap.Line) -> some View {
        if line.isPitcherLine {
            Label("\(line.who) pitching", systemImage: "baseball")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(line.who)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(minWidth: 56, alignment: .leading)
                if line.isMine {
                    Image(systemName: "heart.fill")
                        .font(.caption2)
                        .foregroundStyle(.pink)
                        .accessibilityLabel("My Kid")
                }
                (Text(line.lead) + Text(line.bold).bold() + Text(line.trail))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("recap.line")
        }
    }
}
