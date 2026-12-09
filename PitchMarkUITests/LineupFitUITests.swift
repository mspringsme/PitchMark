//
//  LineupFitUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-07:
//  L1 with both teams' lineups filled (-UITestBench: Hawks #21-22, Light
//     #5), the lineup sheet fits inside the screen - both teams' Position /
//     Order rows (field map, arrows, rules), the Guide's ?, and Select. A
//     "?" in each team's row once made the two columns wider than the
//     phone and clipped the whole sheet.
//

import XCTest

@MainActor
final class LineupFitUITests: XCTestCase {
    func testTheLineupSheetFitsWithBothTeamsInTheGame() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestBench"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["atBat.21"].waitForExistence(timeout: 20), "demo game, Hawks batting")
        app.buttons["Lineup and Batter Detail"].tap()
        XCTAssertTrue(app.buttons["lineup.select"].waitForExistence(timeout: 8), "the lineup sheet")
        sleep(1)

        let window = app.windows.firstMatch.frame
        let maps = app.buttons.matching(NSPredicate(format: "label == 'Field positions'")).allElementsBoundByIndex
        XCTAssertEqual(maps.count, 2, "both teams' Position / Order rows")
        var checked: [(String, XCUIElement)] = [("Select", app.buttons["lineup.select"]),
                                                ("?", app.buttons["guide.link.lineup-gear-sheet"])]
        checked += maps.enumerated().map { ("field map \($0.offset + 1)", $0.element) }
        checked += app.buttons.matching(NSPredicate(format: "label == 'Move batter down'")).allElementsBoundByIndex
            .enumerated().map { ("down arrow \($0.offset + 1)", $0.element) }
        for (name, element) in checked {
            XCTAssertTrue(element.exists, "\(name) exists")
            XCTAssertTrue(window.contains(element.frame), "\(name) inside the screen: \(element.frame) in \(window)")
        }
    }
}
