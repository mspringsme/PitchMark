//
//  ClipMarkReviewUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-01: reviewing a clip's tap marks on the game screen.
//  There's no camera in the simulator, so -UITestClipMarks seeds the marks
//  (Ball at 0:03, Swinging Strike at 0:08, a run for Us at 0:10). One zone
//  tap opens the result sheet with the mark's result already on; Save
//  saves the pitch and moves on; a run mark adds to Us; Skip and Stop.
//

import XCTest

@MainActor
final class ClipMarkReviewUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestClipMarks", "-UITestReviewEveryPitch"]
        app.launch()
        return app
    }

    private func waitForMark(_ app: XCUIApplication, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let mark = app.descendants(matching: .any)["clipReview.mark"]
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: mark)], timeout: 10)
        XCTAssertEqual(result, .completed, "mark shows '\(text)', was '\(mark.label)'", file: file, line: line)
    }

    private func tapZone(_ app: XCUIApplication, _ spot: String) {
        let chip = app.buttons["4 Seam"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        chip.pickChip()
        let zone = app.buttons[spot].firstMatch
        XCTAssertTrue(zone.waitForExistence(timeout: 5))
        zone.tap()
    }

    private func save(_ app: XCUIApplication) {
        let save = app.buttons["result.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        save.tap()
        let confirm = app.buttons["Save"]
        if confirm.waitForExistence(timeout: 5) { confirm.tap() }
        XCTAssertTrue(save.waitForNonExistence(timeout: 8), "saved")
    }

    func testTheReviewWalksTheMarksWithEachResultAlreadyOn() {
        let app = launch()
        waitForMark(app, "Ball · 0:03")

        // One tap on a strike spot: the sheet opens with Ball on (the
        // mark, not the spot), and saving moves to the next mark.
        tapZone(app, "Strike Middle")
        XCTAssertTrue(app.buttons["result.save"].waitForExistence(timeout: 8), "the result sheet, straight away")
        XCTAssertTrue(app.buttons["Ball"].firstMatch.isSelected, "Ball already on")
        save(app)

        waitForMark(app, "Swinging Strike · 0:08")
        tapZone(app, "Strike Middle")
        XCTAssertTrue(app.buttons["result.save"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Swinging"].firstMatch.isSelected, "Swinging already on")
        XCTAssertFalse(app.buttons["Ball"].firstMatch.isSelected)
        save(app)

        // The run: added to Us, never a pitch.
        waitForMark(app, "Run · Us")
        let score = app.descendants(matching: .any)["score.home"]
        let before = Int(score.value as? String ?? "") ?? -1
        app.buttons["clipReview.addRun"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["clipReview.panel"].waitForNonExistence(timeout: 5), "review done")
        XCTAssertEqual(Int(score.value as? String ?? ""), before + 1, "a run for Us")
    }

    func testSkipAndStop() {
        let app = launch()
        waitForMark(app, "Ball · 0:03")
        app.buttons["clipReview.skip"].tap()
        waitForMark(app, "Swinging Strike")
        app.buttons["clipReview.stop"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["clipReview.panel"].waitForNonExistence(timeout: 5), "stopped")
        // The game screen is back to normal: a zone tap is a regular call.
        XCTAssertFalse(app.buttons["result.save"].exists)
    }
}
