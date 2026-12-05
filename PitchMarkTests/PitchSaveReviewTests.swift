//
//  PitchSaveReviewTests.swift
//  PitchMarkTests
//
//  Save Result saves at once; the review only when a play probably needs
//  a look (2026-12-04, approved list, user's call A + C).
//

import XCTest
@testable import PitchMark

@MainActor
final class PitchSaveReviewTests: XCTestCase {
    typealias Facts = PitchSaveReview.Facts

    // 1
    func testRoutinePitchesSaveWithoutTheReview() {
        XCTAssertFalse(PitchSaveReview.needsReview(Facts()), "a ball, strike or foul")
        XCTAssertFalse(PitchSaveReview.needsReview(Facts(runnersOn: true)), "a pitch with runners on")
        XCTAssertFalse(PitchSaveReview.needsReview(Facts(batterAutoPlaced: true)), "a clean single, bases empty")
        XCTAssertFalse(PitchSaveReview.needsReview(Facts(countEndsAtBat: true)), "a strikeout or walk by the count")
        XCTAssertFalse(PitchSaveReview.needsReview(Facts(outsMade: 1)), "an out, bases empty")
    }

    // 2
    func testEachSafetyNetCaseShowsTheReview() {
        XCTAssertTrue(PitchSaveReview.needsReview(Facts(runnersOn: true, batterAutoPlaced: true)), "a guessed runner move")
        XCTAssertTrue(PitchSaveReview.needsReview(Facts(runnersOn: true, outsMade: 1, canCreditFielders: true)),
                      "an out with runners on and nobody credited")
        XCTAssertFalse(PitchSaveReview.needsReview(Facts(runnersOn: true, outsMade: 1, fieldersCredited: true,
                                                         canCreditFielders: true)), "credited")
        XCTAssertFalse(PitchSaveReview.needsReview(Facts(runnersOn: true, outsMade: 1, canCreditFielders: false)),
                       "no defense set - nothing to credit")
        XCTAssertTrue(PitchSaveReview.needsReview(Facts(countEndsAtBat: true, countChangedByHand: true)),
                      "a walk/strikeout through a count changed by hand")
        XCTAssertFalse(PitchSaveReview.needsReview(Facts(countChangedByHand: true)), "a hand count that didn't end it")
    }

    /// An instant save saves exactly what an untouched review would.
    func testTheInstantSaveIsTheUntouchedReview() {
        var walk = Fixture.pitch(isBall: true, outcome: "Walk", balls: 0, strikes: 0)
        walk.atBatBalls = 0
        let saved = SavedPlayReviewSheetView.untouchedReview(walk)
        XCTAssertEqual(saved.outcome, "Walk")
        XCTAssertEqual(saved.isBall, true)
        let strike = Fixture.pitch(isStrike: true, strikeSwinging: true, balls: 1, strikes: 1)
        let savedStrike = SavedPlayReviewSheetView.untouchedReview(strike)
        XCTAssertTrue(savedStrike.isStrike)
        XCTAssertTrue(savedStrike.strikeSwinging)
        XCTAssertEqual(savedStrike.location, strike.location)
    }
}
