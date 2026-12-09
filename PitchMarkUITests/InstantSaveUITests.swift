//
//  InstantSaveUITests.swift
//  PitchMarkUITests
//
//  Save Result saves at once with "Saved · Undo · Edit" (2026-12-04,
//  approved, user's call A + C).
//

import XCTest

@MainActor
final class InstantSaveUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo"]
        app.launch()
    }

    private func saveBall() {
        let chip = app.buttons["4 Seam"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        chip.pickChip()
        app.buttons["Ball Up"].tap()
        sleep(1)
        app.buttons["Ball Up"].firstMatch.tap()
        let save = app.buttons["result.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        save.tap()
    }

    private func dot(_ kind: String, _ index: Int) -> XCUIElement { app.buttons["count.\(kind).\(index)"] }

    private func openCount() {
        let box = app.trackerViewToggle.buttons["Game"]
        for _ in 0..<3 where !box.isHittable { app.swipeDown() }
        XCTAssertTrue(box.waitForExistence(timeout: 8))
        box.tap()
        XCTAssertTrue(dot("B", 0).waitForExistence(timeout: 5))
    }

    func testABallSavesAtOnceAndUndoTakesItBack() {
        saveBall()
        let toast = app.descendants(matching: .any)["savedToast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5), "Saved · Undo · Edit")
        XCTAssertFalse(app.staticTexts["Save Pitch"].exists, "no review for a routine pitch")
        app.buttons["savedToast.undo"].tap()
        XCTAssertTrue(toast.waitForNonExistence(timeout: 5))
        openCount()
        XCTAssertEqual(dot("B", 0).value as? String, "off", "the ball is taken back")
    }

    func testEditReopensTheReviewAndKeepsOnePitch() {
        saveBall()
        let edit = app.buttons["savedToast.edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        let save = app.buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 8), "the review, on that pitch")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8))
        openCount()
        XCTAssertEqual(dot("B", 0).value as? String, "on", "one ball")
        XCTAssertEqual(dot("B", 1).value as? String, "off", "not two")
    }

    /// 2026-12-08: the saved bar is always in view and never covers the
    /// toggle or the zone's spots - over the panel's top when the panel is in
    /// front, under the zone when the zone is.
    func testTheSavedBarSitsUnderTheToggle() {
        let toggle = app.trackerViewToggle
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        let row = toggle.frame
        saveBall()
        let toast = app.descendants(matching: .any)["savedToast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(toast.frame.minY, row.maxY - 1, "below the toggle, which stays usable")
        XCTAssertGreaterThanOrEqual(toast.frame.width + 4, row.width, "as wide as the toggle")
        XCTAssertTrue(toast.waitForNonExistence(timeout: 10), "gone after its few seconds")

        // The zone picked to stay in front: the bar goes under the zone,
        // clear of its spots (over them it hid the top row, 2026-12-08).
        app.showZone()
        saveBall()
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        for spot in ["Ball Up", "Ball ↓", "Strike Up"] {
            let element = app.buttons[spot].firstMatch
            if element.exists {
                XCTAssertFalse(toast.frame.intersects(element.frame), "never over \(spot)")
            }
        }
        XCTAssertGreaterThanOrEqual(toast.frame.width + 4, row.width, "as wide as the toggle")
    }
}
