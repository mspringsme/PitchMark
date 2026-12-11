//
//  GameRecap.swift
//  PitchMark
//
//  The coach's inning-by-inning recap (2026-12-10, user's call): every
//  at-bat, with the result and its reason in bold ("Strikeout **Looking**",
//  "Out **Ground out** 6-3", "**Single** · 1 RBI"), and the base-running
//  plays between pitches, grouped by inning - our half (Offense) and theirs
//  (Defense, with who pitched and who fielded). Each half ends with one
//  line: "1 run · 2 hits · left on 1st and 3rd".
//
//  Shown on the summary of a game you tracked, never on a joined team's
//  view of the coach's game. Built from results only - never a pitch
//  call, code or key (same rule as the feeds and the summary).
//  Halves come from GameSummaryRules.halves, so the recap and the line
//  score always agree.
//

import Foundation

struct GameRecap: Equatable {
    /// One recap line: who, then the result with its bold reason.
    struct Line: Equatable, Identifiable {
        var id: String
        var who: String
        /// Plain words before the bold reason ("Strikeout ", "Out ").
        var lead: String = ""
        var bold: String
        /// After it (" 6-3", " · 1 RBI").
        var trail: String = ""
        var isMine: Bool = false
        /// A pitching change on defense - drawn as a small header.
        var isPitcherLine: Bool = false

        /// The whole line as plain text (tests, accessibility).
        var text: String { "\(who) — \(lead)\(bold)\(trail)" }
    }

    struct Half: Equatable, Identifiable {
        var id: Int             // the half's index
        var inning: Int
        var weBatted: Bool
        var lines: [Line]
        var summary: String
    }

    var halves: [Half] = []

    /// The halves of one inning, in the order they were played.
    var innings: [(number: Int, halves: [Half])] {
        Dictionary(grouping: halves, by: \.inning).keys.sorted().map { n in
            (n, halves.filter { $0.inning == n })
        }
    }
}

enum GameRecapRules {
    static func recap(_ input: GameSummaryInput) -> GameRecap {
        let pitches = GameSummaryRules.sortedPitches(input.pitches)
        guard !pitches.isEmpty else { return GameRecap() }
        let places = GameSummaryRules.halves(pitches, input)

        // Every pitch and base-running play, in time order, in its half.
        enum Item {
            case pitch(PitchEvent)
            case runner(RunnerEvent)
            var time: Date {
                switch self {
                case .pitch(let p): return p.timestamp
                case .runner(let r): return r.timestamp
                }
            }
        }
        var byHalf: [Int: [Item]] = [:]
        var placeOf: [Int: GameSummaryRules.HalfPlace] = [:]
        var outsByHalf: [Int: Int] = [:]
        for (pitch, place) in zip(pitches, places) {
            byHalf[place.index, default: []].append(.pitch(pitch))
            placeOf[place.index] = placeOf[place.index] ?? place
            outsByHalf[place.index, default: 0] += GameFeedRules.outsMade(by: pitch)
        }
        for (runner, place) in GameSummaryRules.runnerPlaces(input.runners, pitches: pitches, halves: places) {
            byHalf[place.index, default: []].append(.runner(runner))
            outsByHalf[place.index, default: 0] += BaseRunnerRules.apply(runner).outs
        }
        let lastHalf = places.last?.index ?? 0

        let halves: [GameRecap.Half] = byHalf.keys.sorted().compactMap { index in
            guard let place = placeOf[index] else { return nil }
            let items = (byHalf[index] ?? []).enumerated()
                .sorted { $0.element.time == $1.element.time ? $0.offset < $1.offset : $0.element.time < $1.element.time }
                .map(\.element)
            var lines: [GameRecap.Line] = []
            var runs = 0, hits = 0, errors = 0
            var bases: BaseOccupancy? = .empty
            var pitcher: String? = nil
            for item in items {
                switch item {
                case .pitch(let pitch):
                    // Defense: who's pitching, at the start and on a change.
                    if !place.weBat, let id = pitch.pitcherId, id != pitcher {
                        pitcher = id
                        lines.append(GameRecap.Line(id: "p-" + pitch.identity, who: input.names[id] ?? "Pitcher",
                                                    bold: "Pitching", isMine: input.myPlayers.pitcherIds.contains(id),
                                                    isPitcherLine: true))
                    }
                    runs += pitch.play?.runs ?? 0
                    bases = basesAfter(pitch, startingFrom: bases)
                    if let line = line(for: pitch, defense: !place.weBat, input: input) {
                        lines.append(line)
                        hits += HittingStatLine(events: [pitch]).hits
                        if FieldingPlay.hasError(errorOnPlay: pitch.errorOnPlay, play: pitch.play) { errors += 1 }
                    }
                case .runner(let runner):
                    let result = BaseRunnerRules.apply(runner)
                    runs += result.runs
                    bases = result.after
                    lines.append(line(for: runner, input: input))
                }
            }
            let complete = (outsByHalf[index] ?? 0) >= 3 || index != lastHalf
            return GameRecap.Half(id: index, inning: place.inning, weBatted: place.weBat, lines: lines,
                                  summary: summary(runs: runs, hits: hits, errors: errors,
                                                   leftOn: bases, inProgress: !complete))
        }
        return GameRecap(halves: halves)
    }

    // MARK: Lines

    /// A pitch's line, when it ended an at-bat or moved runners (a wild
    /// pitch); nil for a ball, strike or foul that did neither.
    static func line(for pitch: PitchEvent, defense: Bool, input: GameSummaryInput) -> GameRecap.Line? {
        let who = name(of: pitch, input: input)
        let mine = input.myPlayers.owns(pitch)
        let fielding = defense
            ? FieldingPlay.summary(outs: pitch.fieldingOuts, errors: pitch.errorPositions, descriptor: pitch.descriptor)
            : nil
        var line = GameRecap.Line(id: pitch.identity, who: who, bold: "", isMine: mine)
        let play = pitch.play

        if let play, play.isRunnersOnly {
            // Runners moved with no result for the batter: a wild pitch,
            // a passed ball.
            let reasons = Set(play.moves.compactMap { $0.extraBasesOn.flatMap(ExtraBasesReason.init(rawValue:)) })
            line.who = "Runners"
            line.bold = reasons.count == 1 ? reasons.first!.label : "Runners moved"
            line.trail = extras(play: play, rbi: 0, fielding: fielding)
            return line
        }

        // The batter's saved credit wins (a reached-on-error pitch can
        // still look like a strike on the count), except on a strikeout -
        // a K, or a strike-three with nothing but an out credited -
        // which stays a strikeout even when runners moved on it.
        let outcome = (pitch.outcome ?? "").trimmingCharacters(in: .whitespaces)
        let isStrikeout = outcome == "K" || outcome == "ꓘ"
            || (pitch.atBatEnd == .strikeout && (play?.credit == nil || play?.credit == .out))
        let credit = isStrikeout ? nil : play?.credit
        switch credit {
        case .single?, .double?, .triple?, .homeRun?:
            line.bold = hitWord(credit!)
        case .reachedOnError?:
            line.lead = "Reached on "
            line.bold = "Error"
        case .fieldersChoice?:
            line.bold = "Fielder's choice"
        case .walk?:
            line.bold = "Walk"
        case .hitByPitch?:
            line.bold = "Hit by pitch"
        case .out?:
            setOut(&line, pitch)
        case nil:
            switch isStrikeout ? .strikeout : pitch.atBatEnd {
            case .strikeout?:
                if pitch.strikeLooking {
                    line.lead = "Strikeout "
                    line.bold = "Looking"
                } else if pitch.strikeSwinging {
                    line.lead = "Strikeout "
                    line.bold = "Swinging"
                } else {
                    line.bold = "Strikeout"
                }
            case .walk?: line.bold = "Walk"
            case .hitByPitch?: line.bold = "Hit by pitch"
            case .out?:
                if pitch.errorOnPlay {
                    line.lead = "Reached on "
                    line.bold = "Error"
                } else {
                    setOut(&line, pitch)
                }
            case .hit?:
                let one = HittingStatLine(events: [pitch])
                line.bold = one.homeRuns > 0 ? "Home run" : one.triples > 0 ? "Triple"
                    : one.doubles > 0 ? "Double" : one.singles > 0 ? "Single" : "Hit"
            case nil:
                return nil
            }
        }
        let rbi = defense ? 0 : HittingStatLine.runsBattedIn(for: pitch)
        line.trail = extras(play: play, rbi: rbi, fielding: fielding)
        if play == nil, pitch.atBatEnd == .hit, HittingStatLine(events: [pitch]).homeRuns > 0, !defense {
            line.trail = " · 1 RBI"   // a solo home run saved before plays existed
        }
        return line
    }

    /// "Out **Ground out**" / "Out **Fly out**", or a bare **Out** when the
    /// ball type wasn't picked.
    private static func setOut(_ line: inout GameRecap.Line, _ pitch: PitchEvent) {
        let kind: String? = {
            switch GameFeedRules.ballType(of: pitch) {
            case "grounder": return "Ground out"
            case "fly": return "Fly out"
            case "line": return "Line out"
            case "pop": return "Pop out"
            case "bunt": return "Bunt out"
            default: return nil
            }
        }()
        if let kind {
            line.lead = "Out "
            line.bold = kind
        } else {
            line.bold = "Out"
        }
    }

    static func hitWord(_ credit: BatterCredit) -> String {
        switch credit {
        case .single: return "Single"
        case .double: return "Double"
        case .triple: return "Triple"
        case .homeRun: return "Home run"
        default: return credit.rawValue
        }
    }

    /// " 6-3 · 2 RBI · runner out" - fielders (defense), RBI (offense), or
    /// runs scored on defense, runners put out, a double play.
    private static func extras(play: BasePlay?, rbi: Int, fielding: String?) -> String {
        var parts: [String] = []
        if let play, play.outs >= 2 { parts.append(play.outs == 3 ? "triple play" : "double play") }
        if rbi > 0 {
            parts.append("\(rbi) RBI")
        } else if let runs = play?.runs, runs > 0 {
            parts.append(runs == 1 ? "1 run scores" : "\(runs) runs score")
        }
        if let play, play.outs < 2 {
            let runnerOuts = play.runnerMoves.filter { $0.to == Base.out }.count
            if runnerOuts > 0 { parts.append(runnerOuts == 1 ? "runner out" : "\(runnerOuts) runners out") }
        }
        var text = fielding.map { " " + $0 } ?? ""
        if !parts.isEmpty { text += " · " + parts.joined(separator: " · ") }
        return text
    }

    /// A base-running play between pitches: "Juju — **Stolen base** 2nd".
    static func line(for runner: RunnerEvent, input: GameSummaryInput) -> GameRecap.Line {
        let who = runner.runner.hitterId.flatMap { input.names[$0] } ?? runner.runner.label
        var line = GameRecap.Line(id: "r-" + runner.id, who: who.isEmpty ? "Runner" : who, bold: "",
                                  isMine: input.myPlayers.hitterIds.contains(runner.runner.hitterId ?? ""))
        switch runner.kindValue {
        case .stolenBase?:
            line.bold = "Stolen base"
            line.trail = " " + (runner.to == Base.scored ? "home" : Base.name(runner.to))
        case .caughtStealing?:
            line.bold = "Caught stealing"
            line.trail = " at " + Base.name(runner.to == Base.out ? runner.from + 1 : runner.to)
        case .pickedOff?:
            line.bold = "Picked off"
            line.trail = " at " + Base.name(runner.from)
        case .advanced?:
            line.bold = runner.to == Base.scored ? "Scored" : "Advanced"
            if runner.to != Base.scored { line.trail = " to " + Base.name(runner.to) }
        case .substitution?:
            line.bold = "Pinch runner"
            line.trail = " at " + Base.name(runner.from)
        case nil:
            line.bold = "Runner"
        }
        if runner.to == Base.scored, runner.kindValue != .advanced { line.trail += " · 1 run scores" }
        return line
    }

    /// Our roster's name, else the batter's jersey ("#12").
    static func name(of pitch: PitchEvent, input: GameSummaryInput) -> String {
        if let id = pitch.hitterId, let name = input.names[id], !name.isEmpty { return name }
        let jersey = (pitch.opponentJersey ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        return jersey.isEmpty ? "Batter" : "#\(jersey)"
    }

    // MARK: Bases and the half's last line

    /// The bases after a pitch: its saved bases-before (when it has them)
    /// moved by its play. A strikeout or an out with nobody on moves no
    /// one; any other result without a saved play leaves them unknown
    /// (nil) rather than guessed.
    static func basesAfter(_ pitch: PitchEvent, startingFrom current: BaseOccupancy?) -> BaseOccupancy? {
        let bases = pitch.basesBefore ?? current
        if let play = pitch.play {
            guard var after = bases else { return nil }
            for move in play.moves where (Base.first...Base.third).contains(move.from) {
                after[move.from] = nil
            }
            for move in play.moves where (Base.first...Base.third).contains(move.to) {
                after[move.to] = bases?[move.from] ?? BaseRunner(id: move.runner, label: "R")
            }
            return after
        }
        switch pitch.atBatEnd {
        case nil, .strikeout?: return bases
        case .out?: return pitch.errorOnPlay ? nil : bases
        default: return nil
        }
    }

    /// "1 run · 2 hits · left on 1st and 3rd", "No runs · no hits ·
    /// nobody left on", or "In progress · 1 run so far".
    static func summary(runs: Int, hits: Int, errors: Int, leftOn bases: BaseOccupancy?, inProgress: Bool) -> String {
        let runText = runs == 0 ? "No runs" : runs == 1 ? "1 run" : "\(runs) runs"
        if inProgress { return "In progress · " + (runs == 0 ? "no runs yet" : "\(runText.lowercased()) so far") }
        var parts = [runText, hits == 0 ? "no hits" : hits == 1 ? "1 hit" : "\(hits) hits"]
        if errors > 0 { parts.append(errors == 1 ? "1 error" : "\(errors) errors") }
        if let bases {
            let on = [Base.first, Base.second, Base.third].filter { bases[$0] != nil }.map(Base.name)
            switch on.count {
            case 0: parts.append("nobody left on")
            case 1: parts.append("left on \(on[0])")
            case 2: parts.append("left on \(on[0]) and \(on[1])")
            default: parts.append("left the bases loaded")
            }
        }
        return parts.joined(separator: " · ")
    }
}
