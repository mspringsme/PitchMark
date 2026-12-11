//
//  GameSummary.swift
//  PitchMark
//
//  A played game at a glance (2026-12-03, user's calls): shown whenever a
//  game has recorded play, not only after a final. Header, line score by
//  inning, key plays in order (extra-base hits, hits that drove in runs,
//  double plays, inning-ending strikeouts, errors that let a run score) each
//  with one sentence, and standouts (best hitting line, our pitchers'
//  lines, a top fielder). A family sees their own child first.
//
//  Sentences are simple templates - a few wordings per kind of play, the
//  same play always getting the same one. They're built from results only:
//  never a pitch call, code or key (same rule as the feeds).
//
//  Plain rules here so they can be tested.
//

import Foundation

struct GameSummaryInput {
    var pitches: [PitchEvent]
    var runners: [RunnerEvent] = []
    /// The game's own team (Game.teamId).
    var ourTeamId: String?
    var ourTeamName: String
    var opponentName: String
    /// Our roster's records - which side a pitch without a fielding team
    /// belongs to.
    var ourHitterIds: Set<String> = []
    var ourPitcherIds: Set<String> = []
    /// Hitter / pitcher id -> name, for sentences.
    var names: [String: String] = [:]
    /// A family's own children (TeamStatsBlend) - first everywhere.
    var myPlayers = TeamStatsBlend.MyPlayers()
}

struct GameSummary: Equatable {
    struct Inning: Equatable {
        var number: Int
        /// Nil = that side's half wasn't tracked.
        var us: Int?
        var them: Int?
    }

    enum PlayKind: String, Equatable {
        case double, triple, homeRun, rbiHit, doublePlay, inningEndingStrikeout, errorRun
    }

    struct KeyPlay: Equatable, Identifiable {
        var id: String          // the pitch's identity
        var inning: Int
        var weBatted: Bool
        var kind: PlayKind
        var sentence: String
        var isMine: Bool
        /// When it happened (the pitch's time) - the Plays & Clips order.
        var at: Date = .distantPast
    }

    struct HitterLine: Equatable, Identifiable {
        var id: String          // hitter id
        var name: String
        var line: HittingStatLine
        var isMine: Bool
        /// "2-3, 2B, 2 RBI"
        var text: String
    }

    struct PitcherLine: Equatable, Identifiable {
        var id: String          // pitcher id
        var name: String
        var pitches: Int
        var strikePercent: Int
        var strikeouts: Int
        var walks: Int
        var isMine: Bool
        var text: String { "\(pitches) pitch\(pitches == 1 ? "" : "es"), \(strikePercent)% strikes, \(strikeouts) K, \(walks) BB" }
    }

    struct Fielder: Equatable {
        var name: String
        var putouts: Int
        var assists: Int
        var text: String { "\(putouts) PO, \(assists) A" }
    }

    var innings: [Inning] = []
    var keyPlays: [KeyPlay] = []
    var hitters: [HitterLine] = []
    var pitchers: [PitcherLine] = []
    var topFielder: Fielder? = nil

    var hasPlay: Bool { !innings.isEmpty }
}

enum GameSummaryRules {
    // MARK: Score

    /// The header's score: the final once entered, else the scoreboard;
    /// nothing before a run or a final.
    static func score(final: FinalScore?, us: Int, them: Int) -> FinalScore? {
        if let final { return final }
        guard us + them > 0 else { return nil }
        return FinalScore(ours: us, theirs: them)
    }

    // MARK: Building

    static func summary(_ input: GameSummaryInput) -> GameSummary {
        let pitches = sortedPitches(input.pitches)
        guard !pitches.isEmpty else { return GameSummary() }
        let halves = self.halves(pitches, input)
        let thirdOutPitch = Set(halves.filter(\.endsHalf).map(\.pitchId))

        // Line score (runs scored between pitches - a steal of home -
        // count for the half they happened in, 2026-12-10).
        var byInning: [Int: GameSummary.Inning] = [:]
        func addRuns(_ runs: Int, inning n: Int, weBat: Bool) {
            var row = byInning[n] ?? GameSummary.Inning(number: n)
            if weBat { row.us = (row.us ?? 0) + runs } else { row.them = (row.them ?? 0) + runs }
            byInning[n] = row
        }
        for (pitch, place) in zip(pitches, halves) {
            addRuns(pitch.play?.runs ?? 0, inning: place.inning, weBat: place.weBat)
        }
        for (runner, place) in runnerPlaces(input.runners, pitches: pitches, halves: halves) {
            addRuns(BaseRunnerRules.apply(runner).runs, inning: place.inning, weBat: place.weBat)
        }
        let innings = byInning.keys.sorted().compactMap { byInning[$0] }

        // Key plays.
        var plays: [GameSummary.KeyPlay] = []
        for (pitch, place) in zip(pitches, halves) {
            guard let kind = kind(of: pitch, endsHalf: thirdOutPitch.contains(pitch.identity)) else { continue }
            let n = place.inning
            plays.append(GameSummary.KeyPlay(
                id: pitch.identity, inning: n, weBatted: place.weBat, kind: kind,
                sentence: sentence(for: kind, pitch: pitch, inning: n, weBatted: place.weBat, input: input),
                isMine: input.myPlayers.owns(pitch), at: pitch.timestamp))
        }
        plays = childFirst(plays, mine: \.isMine)

        // Our hitters, our pitchers, our best fielder.
        let ours = zip(pitches, halves).filter { $0.1.weBat }.map(\.0)
        let theirs = zip(pitches, halves).filter { !$0.1.weBat }.map(\.0)
        var hitters: [GameSummary.HitterLine] = Dictionary(grouping: ours.filter { $0.hitterId != nil }, by: { $0.hitterId ?? "" })
            .map { id, events in
                let line = HittingStatLine(events: events)
                return GameSummary.HitterLine(id: id, name: input.names[id] ?? "#\(events.first?.opponentJersey ?? "")",
                                              line: line, isMine: input.myPlayers.hitterIds.contains(id),
                                              text: hittingText(line))
            }
            .filter { $0.line.plateAppearances > 0 }
        hitters.sort { a, b in
            if a.line.hits != b.line.hits { return a.line.hits > b.line.hits }
            if a.line.runsBattedIn != b.line.runsBattedIn { return a.line.runsBattedIn > b.line.runsBattedIn }
            if a.line.atBats != b.line.atBats { return a.line.atBats < b.line.atBats }
            return a.name < b.name
        }
        hitters = childFirst(hitters, mine: \.isMine)

        var pitcherLines: [GameSummary.PitcherLine] = Dictionary(grouping: theirs.filter { $0.pitcherId != nil },
                                                                 by: { $0.pitcherId ?? "" })
            .map { id, events in
                let stats = PitchStatsCalculator.snapshot(for: events)
                let percent = stats.totalPitches == 0 ? 0
                    : Int((Double(stats.strikePitches) / Double(stats.totalPitches) * 100).rounded())
                return GameSummary.PitcherLine(id: id, name: input.names[id] ?? "Pitcher", pitches: stats.totalPitches,
                                               strikePercent: percent, strikeouts: stats.strikeoutCount,
                                               walks: stats.walkCount, isMine: input.myPlayers.pitcherIds.contains(id))
            }
        pitcherLines.sort { $0.pitches > $1.pitches }
        pitcherLines = childFirst(pitcherLines, mine: \.isMine)

        var fielder: GameSummary.Fielder? = nil
        let ledger = FieldingLedger(events: input.ourTeamId.map { FieldingLedger.events(theirs, fieldingFor: [$0]) } ?? theirs)
        let candidates = Set(theirs.flatMap { $0.defense ?? [] }.compactMap(\.hitterId))
        let best = candidates.map { id in (id, ledger.total(hitterIds: [id])) }
            .filter { $0.1.putouts + $0.1.assists >= 2 }
            .max { a, b in
                let ta = a.1.putouts + a.1.assists, tb = b.1.putouts + b.1.assists
                return ta == tb ? a.0 > b.0 : ta < tb
            }
        if let best {
            fielder = GameSummary.Fielder(name: input.names[best.0] ?? "A fielder",
                                          putouts: best.1.putouts, assists: best.1.assists)
        }

        return GameSummary(innings: innings, keyPlays: plays, hitters: hitters, pitchers: pitcherLines, topFielder: fielder)
    }

    // MARK: Halves (shared with the recap, GameRecap.swift)

    /// Where a pitch falls: its half (0, 1, 2 ...), inning and batting
    /// side, and whether it made the half's third out.
    struct HalfPlace: Equatable {
        var pitchId: String
        var index: Int
        var inning: Int
        var weBat: Bool
        var endsHalf: Bool
    }

    static func sortedPitches(_ pitches: [PitchEvent]) -> [PitchEvent] {
        pitches.sorted { $0.timestamp == $1.timestamp ? $0.identity < $1.identity : $0.timestamp < $1.timestamp }
    }

    /// The halves, for pitches already in time order: a new one when the
    /// batting side changes or after 3 outs. With only one side tracked,
    /// each half is an inning.
    static func halves(_ pitches: [PitchEvent], _ input: GameSummaryInput) -> [HalfPlace] {
        var places: [HalfPlace] = []
        var half = 0, outsInHalf = 0
        var previous: Bool? = nil
        for pitch in pitches {
            let weBat = weBatted(pitch, input)
            if let prev = previous, prev != weBat || outsInHalf >= 3 {
                half += 1
                outsInHalf = 0
            }
            let before = outsInHalf
            outsInHalf += GameFeedRules.outsMade(by: pitch)
            places.append(HalfPlace(pitchId: pitch.identity, index: half, inning: 0, weBat: weBat,
                                    endsHalf: before < 3 && outsInHalf >= 3))
            previous = weBat
        }
        let bothSides = Set(places.map(\.weBat)).count == 2
        for i in places.indices {
            places[i].inning = bothSides ? places[i].index / 2 + 1 : places[i].index + 1
        }
        return places
    }

    /// Each base-running play between pitches, in the half of the latest
    /// pitch before it (else the first pitch's half).
    static func runnerPlaces(_ runners: [RunnerEvent], pitches: [PitchEvent],
                             halves: [HalfPlace]) -> [(RunnerEvent, HalfPlace)] {
        guard let first = halves.first else { return [] }
        return runners.sorted { $0.timestamp < $1.timestamp }.map { runner in
            let i = pitches.lastIndex { $0.timestamp <= runner.timestamp }
            return (runner, i.map { halves[$0] } ?? first)
        }
    }

    /// Which side batted on a pitch: the fielding team when it's saved,
    /// else whose roster the batter / pitcher is on.
    static func weBatted(_ pitch: PitchEvent, _ input: GameSummaryInput) -> Bool {
        if let fielding = pitch.fieldingTeamId, !fielding.isEmpty, let ours = input.ourTeamId {
            return fielding != ours
        }
        if let hitter = pitch.hitterId, input.ourHitterIds.contains(hitter) { return true }
        if let pitcher = pitch.pitcherId, input.ourPitcherIds.contains(pitcher) { return false }
        return false
    }

    /// The kind of key play a pitch is, if it is one.
    static func kind(of pitch: PitchEvent, endsHalf: Bool) -> GameSummary.PlayKind? {
        let line = HittingStatLine(events: [pitch])
        if line.homeRuns > 0 { return .homeRun }
        if line.triples > 0 { return .triple }
        if line.doubles > 0 { return .double }
        if line.hits > 0, HittingStatLine.runsBattedIn(for: pitch) > 0 { return .rbiHit }
        if GameFeedRules.outsMade(by: pitch) >= 2 { return .doublePlay }
        if pitch.atBatEnd == .strikeout, endsHalf { return .inningEndingStrikeout }
        if pitch.errorOnPlay, (pitch.play?.runs ?? 0) > 0 { return .errorRun }
        return nil
    }

    static func childFirst<T>(_ items: [T], mine: KeyPath<T, Bool>) -> [T] {
        items.filter { $0[keyPath: mine] } + items.filter { !$0[keyPath: mine] }
    }

    // MARK: Sentences

    /// "2-3, 2B, 2 RBI"
    static func hittingText(_ line: HittingStatLine) -> String {
        var parts = ["\(line.hits)-\(line.atBats)"]
        if line.doubles > 0 { parts.append(line.doubles == 1 ? "2B" : "\(line.doubles) 2B") }
        if line.triples > 0 { parts.append(line.triples == 1 ? "3B" : "\(line.triples) 3B") }
        if line.homeRuns > 0 { parts.append(line.homeRuns == 1 ? "HR" : "\(line.homeRuns) HR") }
        if line.runsBattedIn > 0 { parts.append("\(line.runsBattedIn) RBI") }
        if line.walks > 0 { parts.append(line.walks == 1 ? "BB" : "\(line.walks) BB") }
        return parts.joined(separator: ", ")
    }

    static func ordinal(_ n: Int) -> String {
        let suffix: String
        switch (n % 10, n % 100) {
        case (_, 11...13): suffix = "th"
        case (1, _): suffix = "st"
        case (2, _): suffix = "nd"
        case (3, _): suffix = "rd"
        default: suffix = "th"
        }
        return "\(n)\(suffix)"
    }

    /// "a run" / "2 runs"
    static func runsText(_ n: Int) -> String { n == 1 ? "a run" : "\(n) runs" }

    /// The batter's name: our roster's, else the opponent's number.
    static func batterName(_ pitch: PitchEvent, weBatted: Bool, input: GameSummaryInput) -> String {
        if let id = pitch.hitterId, let name = input.names[id], !name.isEmpty { return name }
        let jersey = (pitch.opponentJersey ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        if jersey.isEmpty { return weBatted ? "A \(input.ourTeamName) batter" : "A \(input.opponentName) batter" }
        return weBatted ? "#\(jersey)" : "\(input.opponentName)'s #\(jersey)"
    }

    /// The wordings for each kind of play. `{b}` batter, `{p}` pitcher,
    /// `{f}` fielding team, `{i}` inning, `{r}` runs, `{d}` " to drive in …".
    static let templates: [GameSummary.PlayKind: [String]] = [
        .double: [
            "{b} doubled{d} in the {i}.",
            "{b} lined a double{d} in the {i}.",
            "{b} came through with a double{d} in the {i}.",
            "{b} split the gap for a double{d} in the {i}.",
            "{b} drilled one into the gap for two bases{d} in the {i}.",
            "{b} hustled into second with a double{d} in the {i}.",
            "{b} found the gap{d} and pulled into second in the {i}.",
            "{b} ripped a double{d} in the {i}.",
            "{b} sent one to the outfield for a stand-up double{d} in the {i}.",
            "{b} came up big with a double{d} in the {i}.",
            "{b} smacked a two-bagger{d} in the {i}.",
            "{b} doubled down the line{d} in the {i}."
        ],
        .triple: [
            "{b} tripled{d} in the {i}.",
            "{b} legged out a triple{d} in the {i}.",
            "{b} ripped a triple{d} in the {i}.",
            "{b} raced all the way to third{d} in the {i}.",
            "{b} turned on the jets for a triple{d} in the {i}.",
            "{b} motored into third with a triple{d} in the {i}.",
            "{b} sent one deep and wound up on third{d} in the {i}.",
            "{b} slid into third with a triple{d} in the {i}.",
            "{b} hit one where they ain't for a triple{d} in the {i}.",
            "{b} stretched it into a triple{d} in the {i}.",
            "{b} came through with a three-bagger{d} in the {i}.",
            "{b} didn't stop until third{d} in the {i}."
        ],
        .homeRun: [
            "{b} homered{d} in the {i}!",
            "{b} went deep{d} in the {i}!",
            "{b} cleared the fence{d} in the {i}!",
            "{b} sent one over the fence{d} in the {i}!",
            "{b} launched a home run{d} in the {i}!",
            "{b} crushed a homer{d} in the {i}!",
            "{b} took one deep{d} in the {i}!",
            "{b} rounded the bases after a home run{d} in the {i}!",
            "{b} hit it out{d} in the {i}!",
            "{b} sent a no-doubter over the fence{d} in the {i}!",
            "{b} went yard{d} in the {i}!",
            "{b} put one over the wall{d} in the {i}!"
        ],
        .rbiHit: [
            "{b} singled in {r} in the {i}.",
            "{b}'s single brought home {r} in the {i}.",
            "{b} drove in {r} with a single in the {i}.",
            "{b} came up clutch, singling in {r} in the {i}.",
            "{b} poked a single to bring in {r} in the {i}.",
            "{b} delivered a run-scoring single in the {i}.",
            "{b} lined a single to drive in {r} in the {i}.",
            "{b} found a hole and {r} came around in the {i}.",
            "{b} cashed in {r} with a single in the {i}.",
            "{b} came through with a single that scored {r} in the {i}.",
            "{b} plated {r} with a base hit in the {i}.",
            "{b} singled and {r} crossed the plate in the {i}."
        ],
        .doublePlay: [
            "{f} turned a double play in the {i}.",
            "A double play got {f} out of trouble in the {i}.",
            "{f} turned two in the {i}.",
            "{f} turned two to escape the {i}.",
            "{f} got two outs on one play in the {i}.",
            "A slick double play by {f} in the {i}.",
            "{f}'s infield turned a double play in the {i}.",
            "Two outs, one swing - {f} turned two in the {i}.",
            "{f} erased a runner with a double play in the {i}.",
            "{f} came up with a big double play in the {i}.",
            "A double play by {f} quieted things down in the {i}.",
            "{f} turned the double play in the {i}."
        ],
        .inningEndingStrikeout: [
            "{p} struck out {b} to end the {i}.",
            "{p} closed the {i} with a strikeout of {b}.",
            "{b} went down on strikes to end the {i}.",
            "{p} rang up {b} to end the {i}.",
            "{p} got {b} on strikes to finish the {i}.",
            "{p} finished off the {i} with a strikeout.",
            "{p} struck out {b} to strand the runners in the {i}.",
            "{p} slammed the door on the {i} with a strikeout.",
            "{p} got the third out on strikes in the {i}.",
            "{b} struck out to end the {i}.",
            "{p} put away {b} on strikes to close the {i}.",
            "Strike three to {b} ended the {i}."
        ],
        .errorRun: [
            "{r} scored on an error in the {i}.",
            "An error let {r} score in the {i}.",
            "{f}'s error let {r} in during the {i}.",
            "A misplay let {r} cross the plate in the {i}.",
            "{r} came home on an error in the {i}.",
            "{f} couldn't make the play and {r} scored in the {i}.",
            "An error opened the door for {r} in the {i}.",
            "{r} scored when {f} bobbled one in the {i}.",
            "A miscue by {f} let {r} in during the {i}.",
            "{r} scored on a misplay in the {i}.",
            "{f} gave up {r} on an error in the {i}.",
            "The ball got away and {r} scored in the {i}."
        ]
    ]

    /// Same play, same wording: picked by the pitch's id.
    static func variant(_ count: Int, id: String) -> Int {
        guard count > 0 else { return 0 }
        return id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff } % count
    }

    static func sentence(for kind: GameSummary.PlayKind, pitch: PitchEvent, inning: Int, weBatted: Bool,
                         input: GameSummaryInput) -> String {
        let options = templates[kind] ?? ["{b} in the {i}."]
        var text = options[variant(options.count, id: pitch.identity)]
        let rbi = HittingStatLine.runsBattedIn(for: pitch)
        let runs = pitch.play?.runs ?? max(rbi, 0)
        let pitcherName = pitch.pitcherId.flatMap { input.names[$0] }
            ?? (weBatted ? "\(input.opponentName)'s pitcher" : "\(input.ourTeamName)'s pitcher")
        let drive = kind == .homeRun && rbi <= 1 ? "" : (rbi > 0 ? " to drive in \(runsText(rbi))" : "")
        let replacements: [String: String] = [
            "{b}": batterName(pitch, weBatted: weBatted, input: input),
            "{p}": pitcherName,
            "{f}": weBatted ? input.opponentName : input.ourTeamName,
            "{i}": ordinal(inning),
            "{r}": runsText(max(runs, 1)),
            "{d}": drive
        ]
        for (key, value) in replacements { text = text.replacingOccurrences(of: key, with: value) }
        // Capitalize a sentence that opens with a lowercase word ("a run").
        if let first = text.first, first.isLowercase { text = first.uppercased() + text.dropFirst() }
        return text
    }
}
