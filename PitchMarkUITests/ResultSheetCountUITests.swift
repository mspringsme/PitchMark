//
//  ResultSheetCountUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-11-28 (6), on the demo game: a Ball spot opens the result
//  sheet with Ball on, and Refresh clears the picks but never the count.
//

import XCTest

@MainActor
final class ResultSheetCountUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestReviewEveryPitch"]
        app.launch()
    }

    private func openResultOnABallSpot() {
        let chip = app.buttons["4 Seam"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        chip.pickChip()
        app.buttons["Ball Up"].tap()
        sleep(1)
        app.buttons["Ball Up"].firstMatch.tap()
        XCTAssertTrue(app.buttons["result.save"].waitForExistence(timeout: 8))
    }

    private func countLabel() -> String {
        let label = app.staticTexts["result.count"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        return label.label
    }

    func testABallSpotStartsWithBallOnAndRefreshKeepsTheCount() {
        // First pitch: Ball is already on, so saving needs no pick.
        openResultOnABallSpot()
        let ball = app.buttons["Ball"].firstMatch
        XCTAssertTrue(ball.isSelected, "a Ball spot starts with Ball on")
        XCTAssertEqual(countLabel(), "Count: 1-0")
        app.buttons["result.save"].tap()
        let confirm = app.buttons["Save"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["result.save"].waitForNonExistence(timeout: 8), "saved")

        // Next pitch starts from 1-0; Refresh drops Ball but keeps 1-0.
        openResultOnABallSpot()
        XCTAssertTrue(app.buttons["Ball"].firstMatch.isSelected)
        XCTAssertEqual(countLabel(), "Count: 2-0")
        app.buttons["Refresh"].firstMatch.tap()
        XCTAssertFalse(app.buttons["Ball"].firstMatch.isSelected, "Refresh clears the picks")
        XCTAssertEqual(countLabel(), "Count: 1-0", "Refresh never clears the count")
    }
}
