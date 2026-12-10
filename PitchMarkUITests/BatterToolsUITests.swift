//
//  BatterToolsUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-10 (B3): Batting -> a batter -> Player Stats; Spray -> a
//  batter -> this game's spray chart. (Signed out, the demo has no stored
//  pitches, so the stats sheet shows its header, not the table.)
//

import XCTest

@MainActor
final class BatterToolsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestBench"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["atBat.21"].waitForExistence(timeout: 20))
        app.showZone()
    }

    func testBattingOpensTheBattersStats() {
        let batting = app.buttons["batterTools.stats"]
        XCTAssertTrue(batting.waitForExistence(timeout: 5), "beside the clock")
        batting.tap()
        let row = app.buttons["batterTools.21"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the batter list")
        XCTAssertTrue(app.staticTexts["Hawks"].exists, "the team at bat")
        row.tap()
        XCTAssertTrue(app.staticTexts["Hawk 21"].waitForExistence(timeout: 8), "their Player Stats")
        XCTAssertTrue(app.staticTexts["Hitting"].exists)
    }

    func testSprayOpensThisGamesChart() {
        let spray = app.buttons["batterTools.spray"]
        XCTAssertTrue(spray.waitForExistence(timeout: 5))
        spray.tap()
        let row = app.buttons["batterTools.22"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let count = app.staticTexts["spray.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 8), "the spray chart sheet")
        XCTAssertEqual(count.label, "0 balls in play this game")
    }
}
