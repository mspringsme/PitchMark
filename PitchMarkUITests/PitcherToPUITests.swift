//
//  PitcherToPUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-10 (F3): picking a pitcher in the tracker shows them
//  at P in the lineup sheet straight away.
//

import XCTest

@MainActor
final class PitcherToPUITests: XCTestCase {
    func testPickingAPitcherPutsThemAtP() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestBench", "-UITestPitcherToP"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["atBat.21"].waitForExistence(timeout: 20))
        // `-UITestPitcherToP` picks Light 5 through the picker's own path
        // (choosePitcherForActiveSide): the demo's picker lists only a
        // signed-in account's pitchers.
        let picked = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Light 5'")).firstMatch
        XCTAssertTrue(picked.waitForExistence(timeout: 8), "Light 5 is pitching")
        if app.buttons["Keep No Key"].waitForExistence(timeout: 2) { app.buttons["Keep No Key"].tap() }
        app.buttons["Lineup and Batter Detail"].tap()
        XCTAssertTrue(app.buttons["lineup.select"].waitForExistence(timeout: 8), "the lineup sheet")
        // Light 5's own row in the sheet (not the pitcher button behind it),
        // and a "P" on that row.
        sleep(1)
        let sheetNames = app.staticTexts.matching(NSPredicate(format: "label == 'Light 5'")).allElementsBoundByIndex
            .filter { $0.frame.minY < 500 && $0.frame.minX > 150 }
        guard let row = sheetNames.first else { return XCTFail("Light 5's row in the lineup sheet") }
        let onRow = app.staticTexts.matching(NSPredicate(format: "label == 'P'")).allElementsBoundByIndex
            .filter { abs($0.frame.midY - row.frame.midY) < 12 }
        XCTAssertFalse(onRow.isEmpty, "Light 5 shows P")
    }
}
