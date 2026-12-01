//
//  ResultSheetLayoutUITests.swift
//  PitchMarkUITests
//
//  The result sheet's layout (approved 2026-11-29) on the demo game:
//  Fielded by is always shown, above the field and grayed out until the
//  play needs it; Refresh is under the field; there's no "Batter result"
//  label; and a field tap offers a tappable Suggested hint that fills the
//  row only when tapped.
//

import XCTest

@MainActor
final class ResultSheetLayoutUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo"]
        app.launch()
    }

    private func tapWhenHittable(_ element: XCUIElement, in scroll: XCUIElement? = nil,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 8), "\(element) missing", file: file, line: line)
        var attempts = 0
        while !element.isHittable && attempts < 8 {
            (scroll ?? app.scrollViews.firstMatch).swipeUp(velocity: .slow)
            attempts += 1
        }
        XCTAssertTrue(element.isHittable, "\(element) never became tappable", file: file, line: line)
        element.tap()
    }

    private func openResultSheet() -> XCUIElement {
        app.buttons["4 Seam"].pickChip()
        tapWhenHittable(app.buttons["Ball Up"])
        sleep(1)
        tapWhenHittable(app.buttons["Ball Up"].firstMatch)
        XCTAssertTrue(app.buttons["Save Result"].waitForExistence(timeout: 8), "result sheet")
        return app.scrollViews["result.scroll"]
    }

    func testFieldedByIsAboveTheFieldRefreshBelowAndNoBatterResultLabel() {
        let sheet = openResultSheet()
        let fieldedBy = app.otherElements["result.fieldedBy"]
        let field = app.otherElements["result.field"]
        let refresh = app.buttons["result.refresh"]
        XCTAssertTrue(fieldedBy.waitForExistence(timeout: 5), "Fielded by is always shown")
        XCTAssertTrue(app.otherElements["fielding.inactive"].exists, "grayed out with nothing to credit")
        XCTAssertFalse(app.buttons["fielding.inactive.SS"].isEnabled, "and not tappable")
        XCTAssertTrue(field.exists)
        XCTAssertTrue(refresh.exists)
        XCTAssertLessThan(fieldedBy.frame.minY, field.frame.minY, "Fielded by above the field")
        XCTAssertLessThan(field.frame.minY, refresh.frame.minY, "Refresh below the field")
        for label in ["Batter result", "Ball in play location"] {
            XCTAssertFalse(app.staticTexts[label].exists, "no \"\(label)\" label")
        }
        // Every position is in view at once - no sideways scroll.
        for position in ["P", "C", "1B", "2B", "3B", "SS", "LF", "CF", "RF"] {
            XCTAssertTrue(app.buttons["fielding.inactive.\(position)"].exists, position)
        }
        _ = sheet
    }

    func testAFieldTapOffersAHintThatFillsTheRowOnlyWhenTapped() {
        let sheet = openResultSheet()
        let field = app.otherElements["result.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // The shortstop area - clearly fair (FieldTap.swift scrolls the point
        // itself into view; 0.62 sat beside the plate and turned foul, 0.48
        // is inside the 3rd-base bag's tap area).
        field.tapField(at: CGVector(dx: 0.40, dy: 0.40), scrolling: sheet)
        sheet.swipeDown(velocity: .fast)
        tapWhenHittable(app.buttons["Out"].firstMatch, in: sheet)

        let hint = app.buttons["fielding.batter.suggestion"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "a Suggested hint")
        let sequence = app.staticTexts["fielding.batter.sequence"]
        XCTAssertEqual(sequence.value as? String, "none", "a hint is never applied by itself")
        let suggested = hint.value as? String
        XCTAssertEqual(suggested, "6-3", "a ball to short, batter out at 1st")
        tapWhenHittable(hint, in: sheet)
        XCTAssertEqual(sequence.value as? String, suggested, "tapping the hint fills the row")
        XCTAssertFalse(hint.exists, "the hint goes once the row is filled")
    }
}
