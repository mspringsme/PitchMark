//
//  LineupSelectAndFieldReplayTests.swift
//  PitchMarkTests
//
//  Approved 2026-11-29: the lineup sheet's Select mode (several players to
//  the bench or into the game at once) and the coach's Play button, which
//  replays a card's field animation - pitch cards and base-running cards.
//

import XCTest
@testable import PitchMark

final class LineupBatchSelectionTests: XCTestCase {
    private let a = JerseyCell(jerseyNumber: "1"), b = JerseyCell(jerseyNumber: "2"), c = JerseyCell(jerseyNumber: "3")
    private let bench = [
        LineupBenchPlayer(id: "tp-4", label: "4", name: "Ava", hasHitterRecord: true),
        LineupBenchPlayer(id: "tp-5", label: "5", name: "Bea", hasHitterRecord: true),
        LineupBenchPlayer(id: "tp-6", label: "6", name: "Cy", hasHitterRecord: true)
    ]

    func testTappingChecksAndUnchecks() {
        var selection = LineupBatchSelection()
        selection.toggle(cell: a.id)
        selection.toggle(bench: "tp-5")
        XCTAssertEqual(selection.cellIds, [a.id])
        XCTAssertEqual(selection.benchIds, ["tp-5"])
        selection.toggle(cell: a.id)
        XCTAssertTrue(selection.cellIds.isEmpty)
        XCTAssertFalse(selection.isEmpty)
    }

    func testAllChecksEveryoneThenNone() {
        var selection = LineupBatchSelection()
        selection.toggle(bench: "tp-4")
        selection.toggleAll(bench: bench.map(\.id))
        XCTAssertEqual(selection.benchIds, ["tp-4", "tp-5", "tp-6"], "All fills in the rest")
        selection.toggleAll(bench: bench.map(\.id))
        XCTAssertTrue(selection.benchIds.isEmpty, "then None clears them")
        selection.toggleAll(cells: [a.id, b.id])
        XCTAssertEqual(selection.cellIds, [a.id, b.id])
    }

    func testBenchTakesOnlyCheckedRosterPlayersInBattingOrder() {
        var selection = LineupBatchSelection()
        selection.toggle(cell: c.id)
        selection.toggle(cell: a.id)
        selection.toggle(cell: b.id)
        // b is a bare jersey number - it has no bench to go to.
        let benched = selection.cellsToBench(from: [a, b, c], benchable: [a.id, c.id])
        XCTAssertEqual(benched.map(\.id), [a.id, c.id])
    }

    func testPutInTakesCheckedBenchPlayersOnceInBenchOrder() {
        var selection = LineupBatchSelection()
        selection.toggle(bench: "tp-6")
        selection.toggle(bench: "tp-4")
        // The same player listed twice (on both teams' benches) goes in once.
        let putIn = selection.playersToPutIn(from: bench + [bench[0]])
        XCTAssertEqual(putIn.map(\.id), ["tp-4", "tp-6"])
    }

    func testSomeoneWhoMovedIsDropped() {
        var selection = LineupBatchSelection()
        selection.toggle(cell: a.id)
        selection.toggle(bench: "tp-4")
        selection.keepOnly(cells: [b.id], bench: ["tp-5"])
        XCTAssertTrue(selection.isEmpty)
    }

    func testEachPlayerGoesInOnceAndNoOneAlreadyIn() {
        func p(_ id: String, hitter: String?) -> TeamPlayer {
            TeamPlayer(id: id, name: id, jerseyNumber: nil, pitcherId: nil, playerId: nil, hitterId: hitter,
                       positions: nil, createdByUid: "me", createdAt: Date())
        }
        let players = [p("x", hitter: "h-1"), p("y", hitter: "h-2"), p("y2", hitter: "h-2"), p("z", hitter: nil), p("w", hitter: "h-3")]
        let adding = LineupBatchSelection.notYetInGame(players, inGameHitterIds: ["h-3"])
        XCTAssertEqual(adding.map(\.id), ["x", "y"])
    }
}

final class FieldReplayTests: XCTestCase {
    private static var clock: TimeInterval = 4_000_000

    private func pitch(_ location: String, isBall: Bool = false, outcome: String? = nil, foul: Bool = false,
                       field: (Double, Double)? = nil, play: BasePlay? = nil) -> PitchEvent {
        Self.clock += 10
        var e = PitchEvent(
            id: UUID().uuidString, timestamp: Date(timeIntervalSince1970: Self.clock),
            pitch: "Rise", location: location, codes: [],
            isStrike: !isBall, isBall: isBall, mode: .game,
            calledPitch: nil,
            batterSide: .right, templateId: nil, strikeSwinging: false, wildPitch: false, passedBall: false,
            strikeLooking: false, outcome: outcome, descriptor: field == nil ? nil : "Line, Hit", errorOnPlay: false,
            battedBallRegion: field == nil ? nil : "Shallow Center", battedBallType: field == nil ? (foul ? "Foul" : nil) : "Field",
            battedBallTapX: field?.0, battedBallTapY: field?.1,
            gameId: "g1", opponentJersey: "7", opponentBatterId: nil, pitcherId: "p1"
        )
        e.play = play
        return e
    }

    func testAHitHasAPlayAndRunsItsRunners() throws {
        let hit = pitch("Strike Middle", outcome: "1B", field: (0.5, 0.36),
                        play: BasePlay(batterCredit: "1B", moves: [RunnerMove(runner: RunnerMove.batterKey, from: 0, to: 1)]))
        let plan = try XCTUnwrap(CardReplayRules.fieldPlan(for: hit, in: [hit]))
        XCTAssertNotNil(plan.ball, "the ball flies")
        XCTAssertFalse(plan.runners.isEmpty, "and the batter runs")
    }

    func testABallStrikeOrFoulHasNoPlay() {
        let ball = pitch("Ball In", isBall: true)
        let strike = pitch("Strike In")
        let foul = pitch("Strike Up", outcome: "Foul", foul: true)
        for event in [ball, strike, foul] {
            XCTAssertNil(CardReplayRules.fieldPlan(for: event, in: [ball, strike, foul]), event.location)
        }
    }

    func testTheReplaySheetGetsAFieldPlayForEachPitchThatHadOne() {
        let ball = pitch("Ball In", isBall: true)
        let hit = pitch("Strike Middle", outcome: "1B", field: (0.5, 0.36),
                        play: BasePlay(batterCredit: "1B", moves: [RunnerMove(runner: RunnerMove.batterKey, from: 0, to: 1)]))
        let atBat = ReplayAtBat(id: "ab", pitches: [
            ReplayPitch(id: ball.identity, location: ReplayLocation.all[0], result: .ball, resultText: "Ball", batterOnRight: true),
            ReplayPitch(id: hit.identity, location: ReplayLocation.all[0], result: .inPlay, resultText: "Hit", batterOnRight: true)
        ])
        let plays = CardReplayRules.fieldPlays(for: [atBat], in: [ball, hit])
        XCTAssertEqual(Set(plays.keys), [hit.identity], "the hit has a play; the ball doesn't")
    }

    func testAStealHasAPlayWithEveryRunner() throws {
        let r1 = BaseRunner(id: "cell-1", label: "#1", hitterId: "h1")
        let r3 = BaseRunner(id: "cell-3", label: "#3", hitterId: "h3")
        var bases = BaseOccupancy()
        bases[1] = r1
        bases[3] = r3
        let steal = RunnerEvent(id: "s1", timestamp: Date(), kind: RunnerEventKind.stolenBase.rawValue,
                                from: 1, to: 2, runner: r1, basesBefore: bases)
        let plan = try XCTUnwrap(CardReplayRules.fieldPlan(for: steal))
        XCTAssertNil(plan.ball, "no batted ball on a steal")
        XCTAssertEqual(plan.runners.count, 2, "the runner who stole and the one who held at 3rd")
    }
}
