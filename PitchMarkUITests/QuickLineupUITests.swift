//
//  QuickLineupUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-09:
//  O1 (UI) an opponent's team screen grays the coach-only sections with a
//     note; our own team's doesn't.
//  Q2 in a game with an empty opponent, the lineup sheet's Quick lineup
//     fills their batting order with #1-#9.
//

import XCTest

@MainActor
final class QuickLineupUITests: XCTestCase {

    private func roster(opponent: Bool) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITestRoster", "-UITestRosterOpponent", opponent ? "YES" : "NO"]
        app.launch()
        return app
    }

    func testAnOpponentsCoachOnlySectionsAreGrayed() {
        let app = roster(opponent: true)
        let schedule = app.buttons["team.schedule"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 15))
        XCTAssertFalse(schedule.isEnabled, "Team Schedule is for your own teams")
        XCTAssertTrue(app.descendants(matching: .any)["team.coachOnlyNote"].exists, "says why")
        XCTAssertTrue(app.buttons["team.battingStats"].isEnabled, "stats still open")
    }

    func testOurTeamsSectionsAreOpen() {
        let app = roster(opponent: false)
        let schedule = app.buttons["team.schedule"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 15))
        XCTAssertTrue(schedule.isEnabled)
        XCTAssertFalse(app.descendants(matching: .any)["team.coachOnlyNote"].exists)
    }

    func testTheLineupSheetFillsAnEmptyOpponent() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestTwoSides"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["pitching.side"].waitForExistence(timeout: 20))
        if app.buttons["Keep No Key"].waitForExistence(timeout: 2) { app.buttons["Keep No Key"].tap() }
        XCTAssertFalse(app.descendants(matching: .any)["atBat.9"].exists)
        app.buttons["Lineup and Batter Detail"].tap()
        let quick = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lineup.quickLineup.'")).firstMatch
        XCTAssertTrue(quick.waitForExistence(timeout: 8), "an empty opponent column offers it")
        quick.tap()
        XCTAssertTrue(quick.waitForNonExistence(timeout: 5), "gone once the column has batters")
        app.swipeDown(velocity: .fast)
        for jersey in ["1", "5", "9"] {
            XCTAssertTrue(app.descendants(matching: .any)["atBat.\(jersey)"].waitForExistence(timeout: 5),
                          "#\(jersey) in the batting order")
        }
    }
}
