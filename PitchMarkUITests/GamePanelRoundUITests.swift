//
//  GamePanelRoundUITests.swift
//  PitchMarkUITests
//
//  2026-12-09 (proposed, awaiting OK):
//  F1 Fielders on the runners card opens the fielding team's positions;
//     placing a player puts their number on the runners card's field.
//  F2 the clip row sits at the bottom of the Game panel, below the runners.
//

import XCTest

@MainActor
final class GamePanelRoundUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // -UITestBench: Hawks bat, Lightning (in the field) has #5.
        app.launchArguments = ["-UITestDemo", "-UITestBench"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["pitching.side"].waitForExistence(timeout: 20))
        app.showGamePanel()
    }

    func testFieldersPutsANumberOnTheField() {
        XCTAssertFalse(app.descendants(matching: .any)["runners.fielder.SS"].exists)
        let fielders = app.buttons["runners.fielders"]
        XCTAssertTrue(fielders.waitForExistence(timeout: 5))
        fielders.tap()
        XCTAssertTrue(app.navigationBars["Lightning"].waitForExistence(timeout: 5), "the team in the field")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'SS'")).firstMatch.tap()
        let five = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '#5'")).firstMatch
        XCTAssertTrue(five.waitForExistence(timeout: 3))
        five.tap()
        app.buttons["Done"].tap()
        let onField = app.descendants(matching: .any)["runners.fielder.SS"]
        XCTAssertTrue(onField.waitForExistence(timeout: 5), "#5 shows at short on the runners card")
        XCTAssertEqual(onField.label, "#5")
    }

    func testClipsSitBelowTheRunners() {
        let clip = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Clip'")).firstMatch
        let second = app.buttons["runners.bag.2"]
        XCTAssertTrue(clip.waitForExistence(timeout: 5) && second.exists)
        XCTAssertGreaterThan(clip.frame.minY, second.frame.maxY, "clips at the bottom")
        let tabBar = app.tabBars.firstMatch
        if tabBar.exists {
            XCTAssertLessThan(tabBar.frame.minY - clip.frame.maxY, 120, "down by the tab bar")
        }
    }
}
