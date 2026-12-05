//
//  NoKeyEstimateUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-11-21, on the demo game:
//  item 7/8 - the Key sheet offers No Key; with it every pitch type is a
//  chip and a zone tap shows no code.
//  item 9 - Catcher's estimate panel: REMOVED 2026-11-28 (user's call). A
//  Catcher call now goes straight to the result.
//

import XCTest

@MainActor
final class NoKeyEstimateUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestReviewEveryPitch"]
        app.launch()
    }

    func testNoKeyShowsEveryPitchTypeAndNoCode() {
        let keyMenu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Key'")).firstMatch
        XCTAssertTrue(keyMenu.waitForExistence(timeout: 15))
        keyMenu.tap()
        let keyItem = app.buttons["Key"]
        XCTAssertTrue(keyItem.waitForExistence(timeout: 5))
        keyItem.tap()
        let noKey = app.buttons["No Key"]
        XCTAssertTrue(noKey.waitForExistence(timeout: 5), "No Key in the key sheet")
        noKey.tap()
        if app.buttons["Close"].waitForExistence(timeout: 2) { app.buttons["Close"].tap() }

        for pitch in ["Screw", "Pipe", "Drop"] {
            XCTAssertTrue(app.buttons[pitch].waitForExistence(timeout: 5), "\(pitch) is a chip with No Key")
        }
        app.buttons["Screw"].pickChip()
        let spot = app.buttons["Strike Up"].firstMatch
        XCTAssertTrue(spot.isHittable, "no spot greyed out")
        spot.tap()
        // 2026-11-21 (#58): the called pitch shows with "Tap Location" and no
        // code - hiding the card left only a blurred, empty sheet.
        let panel = app.descendants(matching: .any)["tracker.codePanel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 8), "the called pitch card")
        XCTAssertTrue(panel.staticTexts["Tap Location"].exists, "it says what to do next")
        XCTAssertTrue(panel.staticTexts["Screw"].exists, "the called pitch")
        XCTAssertFalse(panel.staticTexts["Code"].exists, "no code with No Key")
        XCTAssertTrue(panel.staticTexts["No key – tap where the pitch went"].exists, "not an error message")

        // The next tap is where it went: the result opens.
        app.buttons["Ball Up"].firstMatch.tap()
        XCTAssertTrue(app.buttons["result.save"].waitForExistence(timeout: 8), "on to the result")
    }

    /// 2026-11-28 (user's call, replaces item 9's panel tests): a Catcher
    /// call asks no estimate - its zone tap is where the pitch went and the
    /// result sheet opens straight away. Track Game's panel is covered in
    /// TrackGameEstimateUITests.
    func testACatcherCallGoesStraightToTheResult() {
        let catcher = app.buttons["Catcher"]
        XCTAssertTrue(catcher.waitForExistence(timeout: 15))
        catcher.pickChip()
        app.buttons["Ball Up"].firstMatch.tap()
        XCTAssertTrue(app.buttons["result.save"].waitForExistence(timeout: 8), "on to the result")
        XCTAssertFalse(app.descendants(matching: .any)["estimate.panel"].exists, "no estimate panel")
        XCTAssertFalse(app.buttons["Skip"].exists, "no Skip")
    }
}
