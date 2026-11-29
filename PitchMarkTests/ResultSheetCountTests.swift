//
//  ResultSheetCountTests.swift
//  PitchMarkTests
//
//  Approved 2026-11-28: the result sheet keeps the count a final pitch was
//  thrown at on screen, the review sheet opens on it, an unsaved close puts
//  the main screen's count back, a Ball spot starts with Ball on, and
//  Swinging / Looking / Ball never lock each other out.
//

import XCTest
@testable import PitchMark

private typealias Facts = AtBatCountRules.PitchFacts

private func count(_ balls: Int, _ strikes: Int) -> AtBatCount {
    AtBatCount(balls: balls, strikes: strikes)
}

final class ResultSheetCountTests: XCTestCase {
    // (1) A walk, a strikeout and a hit keep the count they were thrown at
    // on screen; the saved pitch still stores the reset 0-0.
    func testAFinalPitchKeepsItsCountOnScreen() {
        let cases: [(AtBatCount, Facts, AtBatTerminal)] = [
            (count(3, 1), Facts(isBall: true), .walk),
            (count(1, 2), Facts(strikeSwinging: true), .strikeout),
            (count(2, 2), Facts(strikeLooking: true), .strikeout),
            (count(2, 1), Facts(outcome: "1B"), .hit),
        ]
        for (seed, facts, terminal) in cases {
            var draft = CountDraft()
            draft.open(seed: seed)
            XCTAssertEqual(draft.terminal(facts), terminal)
            XCTAssertEqual(draft.shown(facts), seed, "\(terminal) shows the count it was thrown at")
            var pitch = Fixture.pitch()
            pitch.applyCount(draft.resolved(facts), terminal: draft.terminal(facts), before: draft.seed)
            XCTAssertEqual(pitch.atBatBalls, 0)
            XCTAssertEqual(pitch.atBatStrikes, 0)
            XCTAssertEqual(pitch.storedCountBefore, seed)
        }
        // Not a final pitch: the circles show the new count.
        var draft = CountDraft()
        draft.open(seed: count(2, 1))
        XCTAssertEqual(draft.shown(Facts(isBall: true)), count(3, 1))
    }

    // (2) The review sheet opens on that count for a pitch that ended the
    // at-bat, and on the saved count otherwise.
    func testTheReviewOpensOnTheCountItWasThrownAt() {
        var walk = Fixture.pitch(isBall: true, outcome: "Walk")
        walk.applyCount(.start, terminal: .walk, before: count(3, 1))
        XCTAssertEqual(ReviewCount.initial(for: walk), count(3, 1))

        var ball = Fixture.pitch(isBall: true)
        ball.applyCount(count(2, 1), terminal: nil, before: count(1, 1))
        XCTAssertEqual(ReviewCount.initial(for: ball), count(2, 1), "a pitch that didn't end it shows its own count")

        // An older final pitch with no count-before shows what it stored.
        var old = Fixture.pitch(isBall: true, outcome: "Walk")
        old.applyCount(.start, terminal: .walk)
        XCTAssertEqual(ReviewCount.initial(for: old), .start)
    }

    // (3) Closing unsaved puts back the main screen's count - not when the
    // main screen has moved on to something newer, and not after a save.
    func testClosingUnsavedPutsTheCountBack() {
        // Opened at 3-1, a strike previewed 3-2, then closed: back to 3-1.
        XCTAssertEqual(CountDraft.restoreOnClose(opened: count(3, 1), lastPublished: count(3, 2), trackerNow: count(3, 2)),
                       count(3, 1))
        // A partner's pitch moved the main screen meanwhile: keep it.
        XCTAssertNil(CountDraft.restoreOnClose(opened: count(3, 1), lastPublished: count(3, 2), trackerNow: count(0, 0)))
        // Nothing previewed (or a save cleared it): nothing to put back.
        XCTAssertNil(CountDraft.restoreOnClose(opened: count(3, 1), lastPublished: nil, trackerNow: count(3, 1)))
        XCTAssertNil(CountDraft.restoreOnClose(opened: nil, lastPublished: count(3, 2), trackerNow: count(3, 2)))
        // The preview never moved it.
        XCTAssertNil(CountDraft.restoreOnClose(opened: count(3, 1), lastPublished: count(3, 1), trackerNow: count(3, 1)))
    }

    // (4) A Ball spot starts the sheet with Ball on; a Strike spot, or a
    // sheet where something is already picked, doesn't.
    func testABallSpotStartsWithBallOn() {
        XCTAssertTrue(PitchResultToggle.startsAsBall(locationLabel: "Ball Up", hasSelection: false))
        XCTAssertTrue(PitchResultToggle.startsAsBall(locationLabel: " Ball Down & In ", hasSelection: false))
        XCTAssertFalse(PitchResultToggle.startsAsBall(locationLabel: "Strike Middle", hasSelection: false))
        XCTAssertFalse(PitchResultToggle.startsAsBall(locationLabel: "Ball Up", hasSelection: true))
        XCTAssertFalse(PitchResultToggle.startsAsBall(locationLabel: nil, hasSelection: false))
    }

    // (5) With one of Swinging / Looking / Ball on, the other two stay
    // enabled; HBP, Walk and plays still lock them.
    func testSwingingLookingAndBallNeverLockEachOther() {
        let three: [PitchResultToggle] = [.swinging, .looking, .ball]
        for on in three {
            var s = PitchResultToggle.State()
            switch on {
            case .swinging: s.swinging = true
            case .looking: s.looking = true
            default: s.ball = true
            }
            for other in three {
                XCTAssertFalse(other.isDisabled(in: s), "\(other) with \(on) on")
            }
        }
        XCTAssertTrue(PitchResultToggle.swinging.isDisabled(in: .init(hitBatter: true)))
        XCTAssertTrue(PitchResultToggle.looking.isDisabled(in: .init(walk: true)))
        XCTAssertTrue(PitchResultToggle.ball.isDisabled(in: .init(foul: true)))
        XCTAssertTrue(PitchResultToggle.ball.isDisabled(in: .init(grounderRow: true)))
        XCTAssertTrue(PitchResultToggle.hitBatter.isDisabled(in: .init(ball: true)))
        XCTAssertTrue(PitchResultToggle.passedBall.isDisabled(in: .init(wildPitch: true)))
    }
}
