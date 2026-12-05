//
//  LineupRulesUITests.swift
//  PitchMarkUITests
//
//  DP/Flex (softball) in the lineup sheet and its "i" guide (2026-12-04,
//  approved). `-UITestBench`: the Hawks bat with #21 and #22 in the game.
//

import XCTest

@MainActor
final class LineupRulesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestBench", "-pitchReplaySport", "softball"]
        app.launch()
    }

    private func reveal(_ element: XCUIElement) {
        for _ in 0..<6 where !element.isHittable { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
    }

    func testAFlexLeavesTheBattingOrderAndTheGuideIsSoftballs() {
        // #21 in the At Bat scroll before.
        XCTAssertTrue(app.buttons["21"].firstMatch.waitForExistence(timeout: 15))

        app.buttons["Lineup and Batter Detail"].tap()
        let position = app.buttons["Field position for batter 21: none"]
        XCTAssertTrue(position.waitForExistence(timeout: 8))
        reveal(position)
        position.tap()
        let flex = app.buttons["Flex - Not Batting"]
        XCTAssertTrue(flex.waitForExistence(timeout: 5), "softball offers the Flex")
        XCTAssertTrue(app.buttons["DP"].exists, "and DP")
        XCTAssertFalse(app.buttons["DH"].exists, "not DH")
        flex.tap()

        let info = app.buttons["lineup.rulesInfo"].firstMatch
        reveal(info)
        XCTAssertTrue(info.waitForExistence(timeout: 5))
        info.tap()
        XCTAssertTrue(app.staticTexts["Before the game"].waitForExistence(timeout: 5), "the guide")
        XCTAssertTrue(app.navigationBars["DP / Flex"].exists, "softball's")
        app.buttons["Done"].firstMatch.tap()

        // Close the sheet: #21 is no longer in the At Bat scroll.
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.buttons["21"].firstMatch)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(app.buttons["22"].firstMatch.exists, "#22 still bats")
    }
}
