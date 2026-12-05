//
//  BatterPromptUITests.swift
//  PitchMarkUITests
//
//  2026-12-01 (device report): saving a result with no batter picked asks
//  "No batter selected" with a jersey scroll - it listed both teams. Only
//  the team at bat belongs there. -UITestBench: Hawks bat (#21, #22, plus
//  the demo's bare #1); Lightning's #5 is in the game but in the field.
//

import XCTest

@MainActor
final class BatterPromptUITests: XCTestCase {
    func testTheNoBatterPromptListsOnlyTheTeamAtBat() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestBench", "-UITestNoBatter", "-UITestReviewEveryPitch"]
        app.launch()

        let chip = app.buttons["4 Seam"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        chip.pickChip()
        app.buttons["Ball Up"].tap()
        sleep(1)
        app.buttons["Ball Up"].firstMatch.tap()
        let save = app.buttons["result.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        save.tap()

        XCTAssertTrue(app.staticTexts["No batter selected"].waitForExistence(timeout: 5), "the prompt")
        XCTAssertTrue(app.buttons["batterPrompt.21"].exists, "the Hawks at bat")
        XCTAssertTrue(app.buttons["batterPrompt.22"].exists)
        XCTAssertFalse(app.buttons["batterPrompt.5"].exists, "Lightning are in the field, not at bat")
    }
}
