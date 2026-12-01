//
//  LineupSelectUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-11-29: the lineup sheet's Select mode moves several
//  players at once. `-UITestBench` seeds the demo game with Hawks #21 and
//  #22 in the game and #23 and #24 on the bench. (A new game's starting
//  lineup needs sign-in to create; NewGameLineupTests covers it.)
//

import XCTest

@MainActor
final class LineupSelectUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestBench"]
        app.launch()
    }

    private func tapWhenHittable(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 8), "\(element) missing", file: file, line: line)
        var attempts = 0
        while !element.isHittable && attempts < 6 {
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
            attempts += 1
        }
        XCTAssertTrue(element.isHittable, "\(element) never became tappable", file: file, line: line)
        element.tap()
    }

    func testSelectBenchesTwoAndPutsTwoInAtOnce() {
        let gear = app.buttons["Lineup and Batter Detail"]
        XCTAssertTrue(gear.waitForExistence(timeout: 15))
        gear.tap()

        // Before: #21 and #22 in the game, #23 and #24 on the bench.
        XCTAssertTrue(app.buttons["lineup.batter.21"].waitForExistence(timeout: 8), "#21 in the game")
        XCTAssertTrue(app.buttons["lineup.bench.23"].exists, "#23 on the bench")

        tapWhenHittable(app.buttons["lineup.select"])
        XCTAssertFalse(app.buttons["lineup.batchBench"].isEnabled, "nothing checked yet")
        app.buttons["lineup.batter.21"].tap()
        app.buttons["lineup.batter.22"].tap()
        app.buttons["lineup.bench.23"].tap()
        app.buttons["lineup.bench.24"].tap()
        XCTAssertEqual(app.buttons["lineup.batter.21"].value as? String, "checked")
        XCTAssertEqual(app.buttons["lineup.bench.24"].value as? String, "checked")

        // The bare number #1 (no roster player) can't be checked.
        let one = app.buttons["lineup.batter.1"]
        if one.exists {
            one.tap()
            XCTAssertNotEqual(one.value as? String, "checked", "a bare number has no bench")
        }

        let putIn = app.buttons["lineup.batchPutIn"]
        XCTAssertTrue(putIn.label.contains("2"), putIn.label)
        tapWhenHittable(putIn)

        // #23 and #24 are in; Select mode closed, #21/#22 untouched yet.
        XCTAssertTrue(app.buttons["lineup.batter.23"].waitForExistence(timeout: 5), "#23 in the game")
        XCTAssertTrue(app.buttons["lineup.batter.24"].exists, "#24 in the game")
        XCTAssertFalse(app.buttons["lineup.bench.23"].exists)

        tapWhenHittable(app.buttons["lineup.select"])
        app.buttons["lineup.batter.21"].tap()
        app.buttons["lineup.batter.22"].tap()
        let bench = app.buttons["lineup.batchBench"]
        XCTAssertTrue(bench.label.contains("2"), bench.label)
        tapWhenHittable(bench)

        XCTAssertTrue(app.buttons["lineup.bench.21"].waitForExistence(timeout: 5), "#21 on the bench")
        XCTAssertTrue(app.buttons["lineup.bench.22"].exists, "#22 on the bench")
        XCTAssertFalse(app.buttons["lineup.batter.21"].exists)
        XCTAssertTrue(app.buttons["lineup.batter.23"].exists, "#23 still in")
    }

    func testAllChecksTheWholeBench() {
        let gear = app.buttons["Lineup and Batter Detail"]
        XCTAssertTrue(gear.waitForExistence(timeout: 15))
        gear.tap()
        XCTAssertTrue(app.buttons["lineup.bench.23"].waitForExistence(timeout: 8))
        tapWhenHittable(app.buttons["lineup.select"])
        let all = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "lineup.allBench.")).firstMatch
        tapWhenHittable(all)
        XCTAssertEqual(app.buttons["lineup.bench.23"].value as? String, "checked")
        XCTAssertEqual(app.buttons["lineup.bench.24"].value as? String, "checked")
        XCTAssertEqual(all.label, "None")
    }
}
