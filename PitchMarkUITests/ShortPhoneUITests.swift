//
//  ShortPhoneUITests.swift
//  PitchMarkUITests
//
//  2026-12-10 (user's OK, option 1): a phone too short for the game screen
//  (iPhone SE) scrolls to reach the bottom row; a phone that fits (16e and
//  up) doesn't scroll at all.
//

import XCTest

@MainActor
final class ShortPhoneUITests: XCTestCase {
    func testTheBottomRowCanBeReachedOrFits() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestBench"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["atBat.21"].waitForExistence(timeout: 20))
        app.showZone()
        let height = Int(app.descendants(matching: .any)["tracker.fitHeight"].value as? String ?? "") ?? 0
        let scroll = app.scrollViews["tracker.scroll"]
        let batting = app.buttons["batterTools.stats"]
        let tabTop = app.tabBars.firstMatch.frame.minY
        if height >= 714 {
            XCTAssertFalse(scroll.exists, "fits: no scrolling")
            XCTAssertLessThanOrEqual(batting.frame.maxY, tabTop + 1, "above the tab bar")
        } else {
            XCTAssertTrue(scroll.exists, "too short: the game screen scrolls")
            for _ in 0..<3 where batting.frame.maxY > tabTop { scroll.swipeUp(velocity: .slow) }
            XCTAssertLessThanOrEqual(batting.frame.maxY, tabTop + 1, "scrolled into reach")
            batting.tap()
            XCTAssertTrue(app.buttons["batterTools.21"].waitForExistence(timeout: 5), "and it works")
        }
    }
}
