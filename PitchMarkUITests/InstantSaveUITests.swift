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
        let box = app.buttons["Edit Count, Inning, Runners and Score"]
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

    /// 2026-12-04: the saved bar lands exactly over the count / Cards /
    /// score bar.
    func testTheSavedBarCoversTheCountBar() {
        let countBox = app.buttons["Edit Count, Inning, Runners and Score"]
        XCTAssertTrue(countBox.waitForExistence(timeout: 15))
        let barTop = countBox.frame.minY
        saveBall()
        let toast = app.descendants(matching: .any)["savedToast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        XCTAssertEqual(toast.frame.minY, barTop, accuracy: 4, "same top as the bar")
        let away = app.descendants(matching: .any)["score.away"].firstMatch
        if away.exists {
            XCTAssertGreaterThanOrEqual(toast.frame.maxX + 2, away.frame.maxX, "covers the score too")
        }
    }
}
