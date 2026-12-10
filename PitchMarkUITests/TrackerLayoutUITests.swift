//
//  TrackerLayoutUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-08 (the game screen redesign):
//  T2 nothing needs scrolling and nothing sits under the tab bar: the top
//     row, Switch, Stats, Map, the gear, Game | Zone and the Game panel are
//     on screen, above the tab bar.
//  T3 the Game panel is in front at the start; a chip brings the zone
//     forward; a saved pitch puts the panel back; picking Zone yourself
//     keeps the zone after a save.
//  T4 a batter button shows the player's last name under the number.
//  T5 Stats opens one sheet with Pitcher | Game.
//

import XCTest

@MainActor
final class TrackerLayoutUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ extra: [String] = []) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestTwoSides"] + extra
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["pitching.side"].waitForExistence(timeout: 20))
    }

    private var panel: XCUIElement { app.descendants(matching: .any)["tracker.gamePanel"] }

    private func savePitch() {
        app.buttons["Ball Up"].firstMatch.tap()
        sleep(1)
        app.buttons["Ball Up"].firstMatch.tap()
        let save = app.buttons["result.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        save.tap()
        if app.buttons["Save"].waitForExistence(timeout: 3) { app.buttons["Save"].tap() }
        XCTAssertTrue(save.waitForNonExistence(timeout: 8), "saved")
    }

    func testEverythingFitsAboveTheTabBar() throws {
        launch()
        // A phone too short for the game screen scrolls instead
        // (ShortPhoneUITests, 2026-12-10).
        if app.scrollViews["tracker.scroll"].exists {
            throw XCTSkip("This phone scrolls the game screen")
        }
        let window = app.windows.firstMatch.frame
        let tabTop = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY
            : app.buttons["Home"].firstMatch.frame.minY
        let checks: [(String, XCUIElement)] = [
            ("matchup", app.staticTexts["tracker.matchup"]),
            ("Switch", app.buttons["pitching.switch"]),
            ("Stats", app.buttons["Game Stats"]),
            ("Map", app.buttons["Pitch Location Map"]),
            ("gear", app.buttons["Lineup and Batter Detail"]),
            ("Game | Zone", app.segmentedControls["tracker.view"]),
            ("Game panel", panel)
        ]
        for (name, element) in checks {
            XCTAssertTrue(element.waitForExistence(timeout: 5), "\(name) exists")
            XCTAssertTrue(window.contains(element.frame), "\(name) on screen: \(element.frame)")
            XCTAssertLessThanOrEqual(element.frame.maxY, tabTop + 2, "\(name) above the tab bar")
        }
    }

    func testThePanelAndTheZoneTradePlaces() {
        launch()
        XCTAssertTrue(panel.exists, "the Game panel is in front at the start")
        app.buttons["4 Seam"].pickChip()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5), "a chip brings the zone forward")
        savePitch()
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "a saved pitch puts the panel back")

        app.showZone()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        savePitch()
        XCTAssertFalse(panel.waitForExistence(timeout: 2), "picked Zone yourself: it stays")
        app.showGamePanel()
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
    }

    func testABatterButtonShowsTheLastName() {
        continueAfterFailure = false
        app = XCUIApplication()
        // -UITestBench: Hawks #21 is "Hawk 21" on the roster.
        app.launchArguments = ["-UITestDemo", "-UITestBench"]
        app.launch()
        // The button's number and name both carry its identifier.
        let texts = app.buttons.matching(identifier: "atBat.21")
        XCTAssertTrue(texts.firstMatch.waitForExistence(timeout: 20))
        let parts = texts.allElementsBoundByIndex.sorted { $0.frame.minY < $1.frame.minY }
            // The average / game-record line on top (2026-12-10) is its own test.
            .filter { $0.label != "NA" && !$0.label.contains("-") && !$0.label.hasPrefix(".") }
        XCTAssertEqual(parts.map(\.label), ["21", "21"], "the number, then the last name under it")
        if parts.count == 2 {
            XCTAssertGreaterThan(parts[1].frame.minY, parts[0].frame.minY, "the name sits under the number")
        }
    }

    func testStatsOpensPitcherAndGameInOneSheet() {
        launch()
        app.buttons["Game Stats"].tap()
        let tabs = app.segmentedControls["stats.tab"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Pitcher Stats"].waitForExistence(timeout: 5), "opens on Pitcher")
        tabs.buttons["Game"].tap()
        XCTAssertTrue(app.staticTexts["Game Summary"].waitForExistence(timeout: 5), "Game shows the summary")
    }
}
