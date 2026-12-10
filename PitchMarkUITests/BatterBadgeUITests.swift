//
//  BatterBadgeUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-10 (A3): a batter button shows NA and 0-0, then 1-1
//  (and 1.000) after a recorded single.
//

import XCTest

@MainActor
final class BatterBadgeUITests: XCTestCase {
    func testASingleShowsOnTheBattersButton() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestBench"]
        app.launch()
        let button = app.buttons.matching(identifier: "atBat.21").firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        // The button's texts carry its identifier: the record has a dash,
        // the average is NA or a rate.
        func parts() -> (avg: String?, game: String?) {
            let labels = app.descendants(matching: .any).matching(identifier: "atBat.21").allElementsBoundByIndex.map(\.label)
            return (labels.first { $0 == "NA" || $0.hasPrefix(".") || $0.hasPrefix("1.") },
                    labels.first { $0.contains("-") })
        }
        XCTAssertEqual(parts().game, "0-0")
        XCTAssertEqual(parts().avg, "NA")

        button.tap()
        app.showZone()
        app.buttons["4 Seam"].pickChip()
        app.buttons["Strike Middle"].firstMatch.tap(); sleep(1); app.buttons["Strike Middle"].firstMatch.tap()
        let sheet = app.scrollViews["result.scroll"]
        let hit = app.buttons["Hit"].firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 8))
        hit.tap()
        let field = app.otherElements["result.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        var tries = 0
        while !field.isHittable && tries < 6 { sheet.swipeUp(velocity: .slow); tries += 1 }
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.40)).tap()
        sheet.swipeDown(velocity: .fast)
        let save = app.buttons["Save Result"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        if app.buttons["Save"].waitForExistence(timeout: 3) { app.buttons["Save"].tap() }
        sleep(2)

        XCTAssertEqual(parts().game, "1-1", "this game: 1 for 1")
        XCTAssertEqual(parts().avg, "1.000")
    }
}
