//
//  GameRecapUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-10: R7 - the inning-by-inning recap is on your own
//  game's summary, never on a joined team's view of the coach's game;
//  S1 - Player Stats rows read value then full name.
//

import XCTest

@MainActor
final class GameRecapUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    // R7 (own game)
    func testYourGamesSummaryHasTheRecap() {
        let app = launch(["-UITestHomeSchedule", "-UITestLastLive", "-UITestGameSummary"])
        if app.buttons["Skip for Now"].waitForExistence(timeout: 8) { app.buttons["Skip for Now"].tap() }
        if app.buttons["Home"].waitForExistence(timeout: 8) { app.buttons["Home"].tap() }
        let last = app.buttons["home.lastLive"]
        XCTAssertTrue(last.waitForExistence(timeout: 10))
        last.tap()
        XCTAssertTrue(app.descendants(matching: .any)["summary.lineScore"].waitForExistence(timeout: 10))
        let inning = app.descendants(matching: .any)["recap.inning.1"].firstMatch
        for _ in 0..<4 where !inning.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(inning.waitForExistence(timeout: 5), "Inning 1")
        let double = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'recap.line' AND label CONTAINS 'Maya' AND label CONTAINS 'Double'")).firstMatch
        XCTAssertTrue(double.waitForExistence(timeout: 5), "Maya's double, with its reason")
        XCTAssertTrue(app.descendants(matching: .any)["recap.halfSummary"].firstMatch.exists, "each half's last line")
    }

    // R7 (a family's view of the coach's game)
    func testAJoinedTeamsGameHasNoRecap() {
        let app = launch(["-UITestJoinedTeam"])
        XCTAssertTrue(app.staticTexts["Juju"].waitForExistence(timeout: 10))
        let game = app.buttons["joinedTeam.game"].firstMatch
        for _ in 0..<6 where !game.isHittable { app.swipeUp(velocity: .slow) }
        game.tap()
        let summary = app.buttons["joinedGame.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 8))
        summary.tap()
        XCTAssertTrue(app.descendants(matching: .any)["summary.lineScore"].waitForExistence(timeout: 10), "the summary")
        XCTAssertFalse(app.descendants(matching: .any)["recap.inning.1"].exists, "no recap on the coach's game")
    }

    // S1
    func testPlayerStatsRowsReadValueThenFullName() {
        let app = launch(["-UITestJoinedTeam"])
        XCTAssertTrue(app.staticTexts["Juju"].waitForExistence(timeout: 10))
        let buttons = app.buttons.matching(identifier: "joinedTeam.hitting")
        let avg = app.descendants(matching: .any)["hitter.row.AVG"]
        for i in 0..<buttons.count {
            buttons.element(boundBy: i).tap()
            if avg.waitForExistence(timeout: 6) { break }
            app.buttons["Done"].firstMatch.tap()
        }
        XCTAssertTrue(avg.exists, "a player with at-bats")
        XCTAssertTrue(avg.label.hasSuffix("Batting Average"), avg.label)
        XCTAssertTrue(avg.label.first.map { $0 == "." || $0.isNumber } ?? false, "the value comes first: \(avg.label)")
        let rbi = app.descendants(matching: .any)["hitter.row.RBI"]
        for _ in 0..<4 where !rbi.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(rbi.label.contains("Runs Batted In") || rbi.label.contains("Run Batted In"), rbi.label)
        XCTAssertFalse(app.staticTexts["AVG"].exists, "no abbreviations")
    }
}
