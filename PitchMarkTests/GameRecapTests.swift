//
//  GameRecapTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-10 (R1-R6): the coach's inning-by-inning recap
//  (GameRecap.swift), and the Player Stats rows spelled out (S1, unit
//  half).
//

import XCTest
@testable import PitchMark

@MainActor
final class GameRecapTests: XCTestCase {
    private static var clock: TimeInterval = 50_000

    /// Reds (us) bat when Storm field, and the other way round.
    private func pitch(_ batter: String?, us: Bool, outcome: String? = nil, play: BasePlay? = nil,
                       descriptor: String? = nil, swinging: Bool = false, looking: Bool = false,
                       pitcher: String? = nil, bases: BaseOccupancy? = nil, jersey: String = "9") -> PitchEvent {
        Self.clock += 10
        var e = Fixture.pitch(timestamp: Date(timeIntervalSince1970: Self.clock), isStrike: true,
                              strikeSwinging: swinging, outcome: outcome, balls: 0, strikes: 0,
                              jersey: jersey, hitterId: batter, play: play, basesBefore: bases)
        e.strikeLooking = looking
        e.descriptor = descriptor
        e.fieldingTeamId = us ? "storm" : "reds"
        e.pitcherId = pitcher ?? (us ? "p-storm" : "p-juju")
        return e
    }

    private func moves(_ list: [(String, Int, Int)]) -> [RunnerMove] {
        list.map { RunnerMove(runner: $0.0, from: $0.1, to: $0.2) }
    }

    private func groundOut(_ batter: String?, us: Bool, bases: BaseOccupancy? = .empty) -> PitchEvent {
        var e = pitch(batter, us: us, outcome: "Out", descriptor: "Grounder", bases: bases)
        e.fieldingOuts = [FieldingOut(runner: FieldingPlay.batterKey, positions: ["SS", "1B"])]
        return e
    }

    private func input(_ pitches: [PitchEvent], runners: [RunnerEvent] = []) -> GameSummaryInput {
        GameSummaryInput(pitches: pitches, runners: runners, ourTeamId: "reds", ourTeamName: "Reds",
                         opponentName: "Storm", ourHitterIds: ["h-maya", "h-zoe"], ourPitcherIds: ["p-juju"],
                         names: ["h-maya": "Maya", "h-zoe": "Zoe", "p-juju": "Juju"])
    }

    private func runner(_ id: String) -> BaseRunner { BaseRunner(id: id, label: "#\(id)") }

    // R1
    func testEveryAtBatHasOneLineInItsInningAndSide() {
        let pitches = [
            pitch("h-maya", us: true, isBallOnly: true),           // a ball: no line
            pitch("h-maya", us: true, outcome: "K", swinging: true),
            groundOut("h-zoe", us: true), groundOut("h-zoe", us: true),
            groundOut(nil, us: false), groundOut(nil, us: false), groundOut(nil, us: false),
            pitch("h-maya", us: true, outcome: "Walk")
        ]
        let recap = GameRecapRules.recap(input(pitches))
        XCTAssertEqual(recap.halves.map(\.inning), [1, 1, 2])
        XCTAssertEqual(recap.halves.map(\.weBatted), [true, false, true])
        XCTAssertEqual(recap.halves[0].lines.map(\.who), ["Maya", "Zoe", "Zoe"], "one line per at-bat, in order")
        XCTAssertEqual(recap.halves[1].lines.filter { !$0.isPitcherLine }.count, 3)
        XCTAssertEqual(recap.halves[2].lines.map(\.who), ["Maya"])
    }

    // R2
    func testTheBoldReasonForEachKindOfResult() {
        func bold(_ e: PitchEvent) -> (String, String) {
            let line = GameRecapRules.line(for: e, defense: false, input: input([e]))
            return (line?.lead ?? "", line?.bold ?? "")
        }
        XCTAssertTrue(bold(pitch("h-maya", us: true, outcome: "ꓘ", looking: true)) == ("Strikeout ", "Looking"))
        XCTAssertTrue(bold(pitch("h-maya", us: true, outcome: "K", swinging: true)) == ("Strikeout ", "Swinging"))
        for (tag, word) in [("Grounder", "Ground out"), ("Fly", "Fly out"), ("Line", "Line out"), ("Pop", "Pop out"), ("Bunt", "Bunt out")] {
            XCTAssertTrue(bold(pitch("h-maya", us: true, outcome: "Out", descriptor: tag)) == ("Out ", word), word)
        }
        XCTAssertTrue(bold(pitch("h-maya", us: true, outcome: "Out")) == ("", "Out"), "no ball type picked")
        for (credit, word, to) in [("1B", "Single", 1), ("2B", "Double", 2), ("3B", "Triple", 3), ("HR", "Home run", Base.scored)] {
            let play = BasePlay(batterCredit: credit, moves: moves([(RunnerMove.batterKey, 0, to)]))
            XCTAssertEqual(bold(pitch("h-maya", us: true, outcome: credit, play: play, bases: .empty)).1, word)
        }
        XCTAssertEqual(bold(pitch("h-maya", us: true, outcome: "Walk")).1, "Walk")
        XCTAssertEqual(bold(pitch("h-maya", us: true, outcome: "HBP")).1, "Hit by pitch")
        let roe = BasePlay(batterCredit: "ROE", moves: moves([(RunnerMove.batterKey, 0, 1)]))
        XCTAssertTrue(bold(pitch("h-maya", us: true, outcome: "ROE", play: roe)) == ("Reached on ", "Error"))
        let fc = BasePlay(batterCredit: "FC", moves: moves([(RunnerMove.batterKey, 0, 1), ("r1", 1, Base.out)]))
        XCTAssertEqual(bold(pitch("h-maya", us: true, outcome: "FC", play: fc)).1, "Fielder's choice")
        // A strikeout with a runner moving is still a strikeout.
        let kPlay = BasePlay(batterCredit: "OUT", moves: moves([(RunnerMove.batterKey, 0, Base.out), ("r1", 1, 2)]))
        XCTAssertTrue(bold(pitch("h-maya", us: true, outcome: "K", play: kPlay, swinging: true)) == ("Strikeout ", "Swinging"))
    }

    // R3
    func testDefenseShowsTheFieldersAndThePitcher() {
        let ground = groundOut(nil, us: false)
        var error = pitch(nil, us: false, outcome: "ROE",
                          play: BasePlay(batterCredit: "ROE", moves: moves([(RunnerMove.batterKey, 0, 1)])), bases: .empty)
        error.errorOnPlay = true
        error.errorPositions = ["SS"]
        var fly = pitch(nil, us: false, outcome: "Out", descriptor: "Fly", bases: .empty)
        fly.fieldingOuts = [FieldingOut(runner: FieldingPlay.batterKey, positions: ["CF"])]
        let recap = GameRecapRules.recap(input([ground, error, fly]))
        let lines = recap.halves[0].lines
        XCTAssertTrue(lines[0].isPitcherLine)
        XCTAssertEqual(lines[0].who, "Juju", "who's pitching")
        XCTAssertEqual(lines[1].text, "#9 — Out Ground out 6-3")
        XCTAssertEqual(lines[2].text, "#9 — Reached on Error E6")
        XCTAssertEqual(lines[3].text, "#9 — Out Fly out F8", "in the order they happened")
        // Our own at-bats never carry the other team's fielders.
        XCTAssertEqual(GameRecapRules.line(for: groundOut("h-zoe", us: true), defense: false, input: input([]))?.trail, "")
    }

    // R4
    func testRunsRBIAndBaseRunningPlaysLandOnTheRightLine() {
        let onFirst = BaseOccupancy(first: runner("r1"))
        let double = pitch("h-maya", us: true, outcome: "2B",
                           play: BasePlay(batterCredit: "2B", moves: moves([(RunnerMove.batterKey, 0, 2), ("r1", 1, Base.scored)])),
                           bases: onFirst)
        var steal = RunnerEvent(id: "s1", timestamp: double.timestamp.addingTimeInterval(5), kind: "SB",
                                from: 2, to: 3, runner: BaseRunner(id: "m", label: "#7", hitterId: "h-maya"),
                                basesBefore: BaseOccupancy(second: BaseRunner(id: "m", label: "#7", hitterId: "h-maya")))
        steal.gameId = "g"
        let recap = GameRecapRules.recap(input([double], runners: [steal]))
        let lines = recap.halves[0].lines
        XCTAssertEqual(lines.map(\.text), ["Maya — Double · 1 RBI", "Maya — Stolen base 3rd"])
        XCTAssertTrue(recap.halves[0].summary.contains("1 run"))
    }

    // R5
    func testEachHalfEndsWithItsLine() {
        let onFirst = BaseOccupancy(first: runner("r1"))
        let single = pitch("h-maya", us: true, outcome: "1B",
                           play: BasePlay(batterCredit: "1B", moves: moves([(RunnerMove.batterKey, 0, 1), ("r1", 1, 3)])),
                           bases: onFirst)
        let three = [groundOut("h-zoe", us: true, bases: .empty), groundOut("h-zoe", us: true, bases: .empty),
                     single, groundOut("h-zoe", us: true, bases: BaseOccupancy(first: runner("b"), third: runner("r1")))]
        let done = GameRecapRules.recap(input(three + [groundOut(nil, us: false)]))
        XCTAssertEqual(done.halves[0].summary, "No runs · 1 hit · left on 1st and 3rd")

        let inProgress = GameRecapRules.recap(input([single]))
        XCTAssertEqual(inProgress.halves[0].summary, "In progress · no runs yet", "the half being played")

        // Saved before runners were tracked: no left-on-base guess.
        let old = [pitch("h-maya", us: true, outcome: "1B"), pitch("h-zoe", us: true, outcome: "Out"),
                   pitch("h-zoe", us: true, outcome: "Out"), pitch("h-zoe", us: true, outcome: "Out"),
                   pitch(nil, us: false, outcome: "Out")]
        XCTAssertEqual(GameRecapRules.recap(input(old)).halves[0].summary, "No runs · 1 hit")

        XCTAssertEqual(GameRecapRules.summary(runs: 2, hits: 3, errors: 1, leftOn: .empty, inProgress: false),
                       "2 runs · 3 hits · 1 error · nobody left on")
    }

    // R6
    func testNeverACallCodeOrKey() {
        var e = pitch("h-maya", us: true, outcome: "K", swinging: true)
        e.codes = ["X7Q"]
        e.calledPitch = PitchCall(pitch: "Drop Curve", location: "Strike Low", isStrike: true, codes: ["X7Q"])
        e.templateId = "secret-key"
        e.pitch = "Drop Curve"
        let text = GameRecapRules.recap(input([e])).halves.flatMap { $0.lines.map(\.text) + [$0.summary] }.joined()
        for leak in ["X7Q", "Drop Curve", "secret-key", "Strike Low"] {
            XCTAssertFalse(text.contains(leak), "\(leak) leaked into: \(text)")
        }
    }

    // S1 (unit half): every row is value + full name.
    func testStatRowsAreSpelledOut() {
        let rows = StatLineRows.rows(HittingStatLine(events: []))
        XCTAssertEqual(rows.first?.name, "Batting Average")
        XCTAssertEqual(rows.map(\.id), ["AVG", "OBP", "SLG", "PA", "AB", "R", "H", "1B", "2B", "3B", "HR", "RBI",
                                        "BB", "HBP", "K", "ROE", "SB", "CS", "PO"])
        for row in rows {
            XCTAssertFalse(row.name == row.id, "\(row.id) is spelled out")
            XCTAssertTrue(row.name.contains(" ") || row.name.count >= 4, row.name)
        }
        XCTAssertEqual(rows.first { $0.id == "2B" }?.name, "Doubles", "plural for 0")
    }
}

private extension GameRecapTests {
    func pitch(_ batter: String?, us: Bool, isBallOnly: Bool) -> PitchEvent {
        Self.clock += 10
        var e = Fixture.pitch(timestamp: Date(timeIntervalSince1970: Self.clock), isBall: true,
                              balls: 1, strikes: 0, hitterId: batter)
        e.fieldingTeamId = us ? "storm" : "reds"
        e.pitcherId = us ? "p-storm" : "p-juju"
        return e
    }
}
