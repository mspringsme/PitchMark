//
//  FinalScoreUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-01: final scores and the team record on the team page
//  (in memory, -UITestTeamPage -UITestFinalScores: a 5-2 win over the
//  Comets, a lost Scrimmage that never counts, and yesterday's Storm game
//  with no final). A Scheduler adds Storm's final and sees "W 5–3" and the
//  record go to 2-0; a Family sees the official scores and the record,
//  with nothing to change.
//

import XCTest

@MainActor
final class FinalScoreUITests: XCTestCase {
    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestTourneys", "-UITestTourneysOpen", "-UITestTeamPage", "-UITestFinalScores"] + extra
        app.launch()
        return app
    }

    private func reveal(_ app: XCUIApplication, _ element: XCUIElement) {
        for _ in 0..<8 where !element.isHittable { app.swipeUp(velocity: .slow) }
    }

    private func openPast(_ app: XCUIApplication) {
        let past = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Past'")).firstMatch
        XCTAssertTrue(past.waitForExistence(timeout: 10), "the Past section")
        reveal(app, past)
        past.tap()
    }

    func testASchedulerAddsAFinalAndTheRecordMoves() {
        let app = launch(["-UITestTeamPageEdit"])
        let record = app.staticTexts["teamSchedule.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        XCTAssertEqual(record.label, "Record 1-0", "the Comets win; the Scrimmage never counts")
        openPast(app)

        let add = app.buttons["gameRow.addFinal"]
        reveal(app, add)
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Storm has no final yet")
        add.tap()
        let us = app.steppers["finalScore.us"]
        XCTAssertTrue(us.waitForExistence(timeout: 5), "the Final Score sheet")
        // A stepper's + is its second button (or its right half).
        func increment(_ stepper: XCUIElement) {
            let buttons = stepper.buttons
            if buttons.count >= 2 { buttons.element(boundBy: 1).tap() }
            else { stepper.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap() }
        }
        for _ in 0..<5 { increment(us) }
        for _ in 0..<3 { increment(app.steppers["finalScore.them"]) }
        XCTAssertEqual(app.staticTexts["finalScore.result"].label, "W 5–3")
        app.buttons["finalScore.save"].tap()

        let storm = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'W 5–3'")).firstMatch
        XCTAssertTrue(storm.waitForExistence(timeout: 5), "Storm shows W 5–3")
        XCTAssertEqual(app.staticTexts["teamSchedule.record"].label, "Record 2-0")
        let after = app.staticTexts.matching(NSPredicate(format: "label == 'After: 2-0'")).firstMatch
        XCTAssertTrue(after.exists, "the record after Storm")
    }

    func testAFamilySeesOfficialScoresAndTheRecordOnly() {
        let app = launch([])
        let record = app.staticTexts["teamSchedule.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        XCTAssertEqual(record.label, "Record 1-0")
        openPast(app)
        let comets = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'W 5–2'")).firstMatch
        reveal(app, comets)
        XCTAssertTrue(comets.exists, "the official Comets score")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'L 1–8'")).firstMatch.exists,
                      "the Scrimmage's score shows, it just doesn't count")
        XCTAssertFalse(app.buttons["gameRow.addFinal"].exists, "a Family can't add a final")
    }
}
