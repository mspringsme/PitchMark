//
//  ScheduleAndPlayersUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-11-30, on Home with -UITestHomeSchedule (in memory: the
//  Reds, an upcoming Scrimmage tomorrow, a tourney game, and Kenzie #8 on
//  the Reds): a practice added from + shows on the Games list and in the
//  Next tile; a player row has no Stats or gear button, and a tap opens
//  their stats with the gear's actions stacked along the top and the
//  photo circle above the name.
//

import XCTest

@MainActor
final class ScheduleAndPlayersUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestHomeSchedule"]
        app.launch()
        if app.buttons["Skip for Now"].waitForExistence(timeout: 10) { app.buttons["Skip for Now"].tap() }
        if app.buttons["Home"].waitForExistence(timeout: 10) { app.buttons["Home"].tap() }
    }

    private func reveal(_ element: XCUIElement) {
        for _ in 0..<6 where !element.isHittable { app.swipeUp(velocity: .slow) }
    }

    func testAPracticeAddedFromPlusShowsOnTheListAndTheTile() {
        let tile = app.buttons["home.nextUp"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "the Next tile")
        // Seeded: the Scrimmage tomorrow is next.
        let seeded = NSPredicate(format: "label CONTAINS 'Storm' OR label CONTAINS 'Hawks'")
        XCTAssertTrue(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: seeded, object: tile)], timeout: 8) == .completed,
                      "the Scrimmage first: \(tile.label)")

        let add = app.buttons["home.games.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let kinds = app.segmentedControls["newGame.kindOfNew"]
        XCTAssertTrue(kinds.waitForExistence(timeout: 5))
        kinds.buttons["Practice"].tap()
        let next = app.buttons["newGame.eventNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()

        let title = app.textFields["teamEvent.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "the practice editor")
        title.tap()
        title.typeText("Hitting")
        app.buttons["teamEvent.save"].tap()

        // Starts at the next hour - sooner than tomorrow's Scrimmage.
        let practice = NSPredicate(format: "label CONTAINS 'Hitting'")
        XCTAssertTrue(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: practice, object: tile)], timeout: 8) == .completed,
                      "the tile shows the practice: \(tile.label)")
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Hitting'")).matching(NSPredicate(format: "identifier != 'home.nextUp'")).firstMatch
        reveal(row)
        XCTAssertTrue(row.exists, "on the Games list")

        // The tile opens the practice's card - no Start Tracking.
        app.swipeDown(velocity: .fast)
        tile.tap()
        XCTAssertTrue(app.descendants(matching: .any)["teamEvent.card"].waitForExistence(timeout: 5), "its card")
        XCTAssertFalse(app.buttons["upcoming.start"].exists, "a practice is never tracked")
    }

    func testAPlayerRowOpensStatsWithTheGearActionsOnTop() {
        let header = app.buttons["home.players.header"]
        reveal(header)
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        header.tap()
        let row = app.buttons["home.player.Kenzie"]
        reveal(row)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Kenzie's row")
        XCTAssertFalse(app.buttons["Stats"].exists, "no Stats button on the rows")
        XCTAssertFalse(app.buttons["gearshape"].exists, "no gear button on the rows")
        row.tap()

        let actions = app.descendants(matching: .any)["playerHub.actions"]
        XCTAssertTrue(actions.waitForExistence(timeout: 8), "the gear's actions along the top")
        XCTAssertTrue(app.buttons["Archive"].exists, "Archive along the top")
        // Pitcher sharing was removed (2026-11-30).
        for gone in ["Share Pitcher", "Reclaim", "Copy", "Stop Sharing"] {
            XCTAssertFalse(app.buttons[gone].exists, "no \(gone)")
        }
        XCTAssertFalse(app.buttons["Image"].exists, "no Image button - the photo circle edits the photo")
        let portrait = app.buttons["playerHub.portrait"]
        XCTAssertTrue(portrait.waitForExistence(timeout: 8), "the photo circle above the name")
        let name = app.staticTexts["Kenzie"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        XCTAssertLessThan(portrait.frame.maxY, name.frame.maxY, "the circle sits above the name")
        // Every action is in view - stacked, not scrolled sideways.
        let archive = app.buttons["Archive"]
        XCTAssertTrue(archive.isHittable, "no sideways scroll needed")

        // 2026-11-30 layout: Done above the actions, no stats title, and
        // Open Roster on the photo circle's row, right-justified.
        let done = app.buttons["playerHub.done"]
        XCTAssertTrue(done.exists, "Done")
        XCTAssertLessThan(done.frame.maxY, archive.frame.minY, "Done above the actions")
        XCTAssertFalse(app.staticTexts["Pitcher Stats"].exists, "no stats title")
        XCTAssertFalse(app.staticTexts["Player Stats"].exists, "no stats title")
        let roster = app.buttons["playerHub.roster"]
        XCTAssertTrue(roster.exists, "Open Reds Roster")
        XCTAssertLessThan(abs(roster.frame.midY - portrait.frame.midY), 20, "on the photo's row")
        XCTAssertGreaterThan(roster.frame.minX, portrait.frame.maxX, "to the right of the photo")
        XCTAssertGreaterThan(roster.frame.maxX, app.windows.firstMatch.frame.width * 0.8, "right-justified")
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "SHOT_hub"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        done.tap()
        XCTAssertTrue(app.buttons["home.player.Kenzie"].waitForExistence(timeout: 5), "Done closes the sheet")
        XCTAssertTrue(app.staticTexts["Kenzie"].firstMatch.waitForExistence(timeout: 8), "their stats screen")
    }
}
