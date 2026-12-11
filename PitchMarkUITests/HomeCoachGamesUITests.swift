//
//  HomeCoachGamesUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-10 (C6): a family's Home Games list shows the joined
//  team's coach's tracked game, and it opens view only.
//

import XCTest

@MainActor
final class HomeCoachGamesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testTheCoachsGameIsOnHomeAndOpensViewOnly() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestHomeSchedule", "-UITestJoinedTeam"]
        app.launch()
        if app.buttons["Skip for Now"].waitForExistence(timeout: 10) { app.buttons["Skip for Now"].tap() }
        if app.buttons["Home"].waitForExistence(timeout: 10) { app.buttons["Home"].tap() }

        let add = app.buttons["home.games.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()   // opens the Games section
        app.buttons["Cancel"].firstMatch.tap()

        let row = app.buttons["home.games.coach"].firstMatch
        for _ in 0..<8 where !row.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the coach's game is on Home's list")
        XCTAssertTrue(row.label.contains("Storm"), row.label)
        XCTAssertFalse(row.label.contains("Add final"), "a family can't finalize the coach's game")
        XCTAssertTrue(row.label.contains("5") && row.label.contains("2"), "with its final: \(row.label)")

        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["joinedGame.screen"].waitForExistence(timeout: 8),
                      "opens the coach's game")
        XCTAssertTrue(app.staticTexts["View only"].exists)
        XCTAssertTrue(app.buttons["joinedGame.summary"].exists)
        XCTAssertFalse(app.buttons["upcoming.start"].exists, "never offers to track it")
    }
}
