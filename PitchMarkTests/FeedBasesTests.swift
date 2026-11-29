//
//  FeedBasesTests.swift
//  PitchMarkTests
//
//  Approved 2026-11-28: the feed card's bases after each play, and
//  base-running plays (steals, pickoffs...) in the feed.
//

import XCTest
@testable import PitchMark

final class FeedBasesTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_900_000_000)
    private let r1 = BaseRunner(id: "cell-1", label: "#1", hitterId: "h1")
    private let r2 = BaseRunner(id: "cell-2", label: "#2", hitterId: "h2")

    private func play(_ kind: String, moves: [FeedMove], zone: String? = "sm") -> GameFeedEvent {
        var e = GameFeedEvent(id: "p", at: t0, inning: 1, half: nil, batter: "Juju", kind: kind, text: kind, runs: 0)
        e.moves = moves
        e.zone = zone
        return e
    }

    private func pitch(_ id: String, at seconds: TimeInterval, outcome: String? = nil, isBall: Bool = true) -> PitchEvent {
        PitchEvent(
            id: id, timestamp: t0.addingTimeInterval(seconds), pitch: "Rise", location: "Ball In",
            codes: [], isStrike: !isBall, isBall: isBall, mode: .game, calledPitch: nil,
            batterSide: .right, templateId: nil, strikeSwinging: false, wildPitch: false, passedBall: false,
            strikeLooking: false, outcome: outcome, descriptor: nil, errorOnPlay: false,
            battedBallRegion: nil, battedBallType: nil, battedBallTapX: nil, battedBallTapY: nil,
            gameId: "g1", opponentJersey: "7", opponentBatterId: nil, pitcherId: "p1"
        )
    }

    private func runnerEvent(_ id: String, at seconds: TimeInterval, _ kind: RunnerEventKind, from: Int, to: Int,
                             runner: BaseRunner? = nil, before: BaseOccupancy? = nil) -> RunnerEvent {
        let who = runner ?? r1
        var bases = before ?? BaseOccupancy()
        if before == nil { bases[from] = who }
        return RunnerEvent(id: id, timestamp: t0.addingTimeInterval(seconds), kind: kind.rawValue,
                           from: from, to: to, runner: who, basesBefore: bases)
    }

    // (1) The bases after a play.
    func testTheBasesAfterAPlay() {
        // A single, the runner from 2nd scores: only 1st is occupied.
        XCTAssertEqual(play("hit", moves: [FeedMove(from: 0, to: 1), FeedMove(from: 2, to: 4)]).basesAfter, [1])
        // A ball with runners on 1st and 3rd who held.
        XCTAssertEqual(play("ball", moves: [FeedMove(from: 1, to: 1), FeedMove(from: 3, to: 3)]).basesAfter, [1, 3])
        // The batter out, nobody on: no dots, but the field still shows.
        XCTAssertEqual(play("out", moves: [FeedMove(from: 0, to: -1)]).basesAfter, [])
        // A home run clears the bases.
        XCTAssertEqual(play("hit", moves: [FeedMove(from: 0, to: 4), FeedMove(from: 1, to: 4)]).basesAfter, [])
        // A pitch with nobody on (replay facts, no moves): empty bases.
        XCTAssertEqual(play("ball", moves: []).basesAfter, [])
        // A play written before any of this: no field at all.
        XCTAssertNil(play("ball", moves: [], zone: nil).basesAfter)
    }

    // (2) A base-running play as a feed card.
    func testABaseRunningPlayAsAFeedCard() {
        var before = BaseOccupancy()
        before.first = r1
        before.third = r2
        let steal = runnerEvent("s", at: 5, .stolenBase, from: 1, to: 2, before: before)
        let e = GameFeedRules.event(from: steal, id: "runner-s", situation: .init(inning: 2),
                                    runnerName: "Juju Smith", showLastNames: false)
        XCTAssertEqual(e.kind, "runner")
        XCTAssertEqual(e.kindLabel, "Base Running")
        XCTAssertEqual(e.text, "Steals 2nd")
        XCTAssertEqual(e.batter, "Juju", "first name only by default")
        XCTAssertEqual(e.runs, 0)
        XCTAssertEqual(Set(e.moves), [FeedMove(from: 1, to: 2), FeedMove(from: 3, to: 3)], "the runner moves, 3rd holds")
        XCTAssertEqual(e.basesAfter, [2, 3])
        XCTAssertNotNil(PlayAnimationPlan.make(for: e), "it animates")
        XCTAssertTrue(Set(e.firestoreData.keys).isSubset(of: GameFeedEvent.allowedKeys))

        let home = GameFeedRules.event(from: runnerEvent("h", at: 6, .stolenBase, from: 3, to: Base.scored),
                                       id: "runner-h", situation: .init(inning: 2), runnerName: "Juju Smith",
                                       showLastNames: true)
        XCTAssertEqual(home.text, "Steals home")
        XCTAssertEqual(home.runs, 1)
        XCTAssertEqual(home.batter, "Juju Smith", "last names when the feed shows them")

        let caught = GameFeedRules.event(from: runnerEvent("c", at: 7, .caughtStealing, from: 1, to: Base.out),
                                         id: "runner-c", situation: .init(inning: 2), runnerName: nil,
                                         showLastNames: false)
        XCTAssertEqual(caught.text, "Caught stealing at 1st")
        XCTAssertEqual(caught.batter, "#1", "no name: the runner's number")
        XCTAssertEqual(caught.basesAfter, [])
    }

    private func wanted(pitches: [PitchEvent], runners: [RunnerEvent], scope: GameFeedScope = .everything,
                        mine: Set<String> = []) -> [GameFeedEvent] {
        var places: [String: GameFeedRules.Situation] = [:]
        return GameFeedRules.wanted(pitches: pitches, runners: runners,
                                    now: .init(inning: 1, batting: "Hawks", ourScore: 0, theirScore: 0, outs: 0),
                                    places: &places, scope: scope, myHitterIds: mine,
                                    names: [:], showLastNames: false, ourName: "Hawks")
    }

    // (3) The scorer's phone merges base-running plays with pitches by time;
    // a caught stealing raises the outs on its card and after; "my players"
    // keeps only your own runners.
    func testRunnerPlaysMergeWithPitchesByTime() {
        let p1 = pitch("p1", at: 10)
        let cs = runnerEvent("cs", at: 15, .caughtStealing, from: 1, to: Base.out)
        let p2 = pitch("p2", at: 20)
        let events = wanted(pitches: [p2, p1], runners: [cs])
        let byId = Dictionary(uniqueKeysWithValues: events.map { ($0.id, $0) })
        XCTAssertEqual(byId["p1"]?.outs, 0)
        XCTAssertEqual(byId["runner-cs"]?.outs, 1, "the caught stealing made an out")
        XCTAssertEqual(byId["p2"]?.outs, 1, "and the pitch after keeps it")

        let steal = runnerEvent("sb", at: 12, .stolenBase, from: 3, to: Base.scored)
        let scored = Dictionary(uniqueKeysWithValues: wanted(pitches: [p1, p2], runners: [steal]).map { ($0.id, $0) })
        XCTAssertEqual(scored["runner-sb"]?.ourScore, 1, "a steal of home scores for the batting side")
        // Later plays take the score the phone showed when it first saw
        // them (the scoreboard has the run by then) - outs carry, runs don't.
        XCTAssertEqual(scored["runner-sb"]?.runs, 1)

        let theirs = runnerEvent("t", at: 16, .stolenBase, from: 1, to: 2, runner: r2)
        let mineOnly = wanted(pitches: [p1], runners: [cs, theirs], scope: .myPlayers, mine: ["h1"])
        XCTAssertTrue(mineOnly.contains { $0.id == "runner-cs" }, "my runner (h1)")
        XCTAssertFalse(mineOnly.contains { $0.id == "runner-t" }, "not someone else's")
    }

    // (4) Undoing a steal removes its card.
    func testUndoingASteaRemovesItsCard() {
        let p1 = pitch("p1", at: 10)
        let sb = runnerEvent("sb", at: 12, .stolenBase, from: 1, to: 2)
        let first = wanted(pitches: [p1], runners: [sb])
        let current = Dictionary(uniqueKeysWithValues: first.map { ($0.id, $0) })
        let after = wanted(pitches: [p1], runners: [])
        let diff = GameFeedRules.diff(current: current, wanted: after, lastWantedIds: Set(first.map(\.id)))
        XCTAssertEqual(diff.delete, ["runner-sb"])
    }
}
