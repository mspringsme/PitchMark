//
//  FeedBasesUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-11-28 (6): the sample feed (-UITestPlayAnimations) shows
//  the small field on plays with runners, in the same spot on each card.
//

import XCTest

@MainActor
final class FeedBasesUITests: XCTestCase {
    func testTheFieldSitsInTheSameSpotOnEachCard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITestPlayAnimations"]
        app.launch()
        let fields = app.descendants(matching: .any).matching(identifier: "feed.bases")
        XCTAssertTrue(fields.firstMatch.waitForExistence(timeout: 15), "a card's field")
        // Let the opening animations finish (the field hides while they play).
        sleep(12)
        let frames = fields.allElementsBoundByIndex.filter(\.exists).map(\.frame)
        XCTAssertGreaterThanOrEqual(frames.count, 3, "several cards show it")
        let x = frames[0].minX
        for f in frames { XCTAssertEqual(f.minX, x, accuracy: 1, "same spot on every card") }
        XCTAssertTrue(app.descendants(matching: .any)["Runners on 1st"].exists
                      || fields.allElementsBoundByIndex.contains { $0.label.hasPrefix("Runners on") },
                      "a play with a runner names the base")
    }
}
