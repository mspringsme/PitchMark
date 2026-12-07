//
//  GuideLinkUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-05 (the Guide, phase 2):
//  G14 the result sheet's "?" opens the Guide on "The result sheet";
//      closing it goes back to the result sheet with the picks kept.
//  G15 the lineup sheet's "?" opens "The lineup sheet"; closing it goes
//      back to the lineup sheet.
//

import XCTest

@MainActor
final class GuideLinkUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo"]
        app.launch()
    }

    private func assertArticle(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let heading = app.staticTexts["guide.article.title"]
        XCTAssertTrue(heading.waitForExistence(timeout: 8), "the Guide opened on an article", file: file, line: line)
        XCTAssertEqual(heading.label, title, file: file, line: line)
    }

    func testTheResultSheetsHelpOpensItsArticle() {
        let chip = app.buttons["4 Seam"]
        chip.pickChip()
        app.buttons["Ball Up"].tap()
        sleep(1)
        app.buttons["Ball Up"].firstMatch.tap()

        let field = app.otherElements["result.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the result sheet")
        field.tapField(at: CGVector(dx: 0.40, dy: 0.40), scrolling: app.scrollViews["result.scroll"])
        let out = app.buttons["Out"].firstMatch
        out.tap()
        XCTAssertEqual(out.value as? String, "selected")

        let help = app.buttons["guide.link.result-sheet"]
        for _ in 0..<4 where !help.isHittable { app.scrollViews["result.scroll"].swipeUp(velocity: .slow) }
        XCTAssertTrue(help.isHittable, "the ? beside Refresh")
        help.tap()
        assertArticle("The result sheet")

        app.buttons["guide.done"].tap()
        XCTAssertTrue(app.buttons["guide.done"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(field.exists, "back on the result sheet")
        XCTAssertEqual(app.buttons["Out"].firstMatch.value as? String, "selected", "the picks are kept")
    }

    func testTheLineupSheetsHelpOpensItsArticle() {
        XCTAssertTrue(app.descendants(matching: .any)["atBat.1"].waitForExistence(timeout: 20), "demo game open")
        app.buttons["Lineup and Batter Detail"].tap()
        let help = app.buttons["guide.link.lineup-gear-sheet"].firstMatch
        XCTAssertTrue(help.waitForExistence(timeout: 8), "the ? on the Position / Order row")
        help.tap()
        assertArticle("The lineup sheet")

        app.buttons["guide.done"].tap()
        XCTAssertTrue(app.buttons["guide.done"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["lineup.batter.1"].waitForExistence(timeout: 5), "back on the lineup sheet")
    }
}
