//
//  ClipAndHeatmapFixesUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-08:
//  S2 in Who Gets Clips, tapping someone already on the list and then
//     adding new people keeps everyone: four in, four listed.
//  H1 (UI part) Map opens the heat map on All pitches, showing the
//     batter's side.
//

import XCTest

@MainActor
final class ClipAndHeatmapFixesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["pitching.side"].waitForExistence(timeout: 20))
    }

    private func add(_ name: String, _ address: String) {
        let nameField = app.textFields["quickSend.name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap(); nameField.typeText(name)
        let addressField = app.textFields["quickSend.address"]
        addressField.tap(); addressField.typeText(address)
        app.buttons["quickSend.save"].tap()
    }

    func testTappingSomeoneThenAddingKeepsEveryone() {
        let open = app.buttons["clipBar.addRecipients"].exists ? app.buttons["clipBar.addRecipients"] : app.buttons["clipBar.editRecipients"]
        XCTAssertTrue(open.waitForExistence(timeout: 8), "the clip row's Who gets clips")
        open.tap()
        add("Grandma", "5551112222")
        add("Papa", "5553334444")
        // Tap Grandma (it used to turn the form into Edit Grandma), back out.
        // Her row in the list (name + number), not her chip on the clip row behind.
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Grandma' AND label CONTAINS '555'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "Grandma opens in her own Edit sheet")
        cancel.tap()
        add("Aunt", "aunt@example.com")
        add("Coach", "5556667777")
        for name in ["Grandma", "Papa", "Aunt", "Coach"] {
            XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
                .waitForExistence(timeout: 5), "\(name) is still on the list")
        }
    }

    func testMapOpensOnAllPitchesWithTheBattersSide() {
        // A saved pitch, so the batter has a map.
        app.buttons["4 Seam"].pickChip()
        app.buttons["Ball Up"].firstMatch.tap(); sleep(1); app.buttons["Ball Up"].firstMatch.tap()
        let save = app.buttons["result.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 8)); save.tap()
        if app.buttons["Save"].waitForExistence(timeout: 3) { app.buttons["Save"].tap() }
        app.showZone()
        let map = app.buttons["Pitch Location Map"]
        XCTAssertTrue(map.waitForExistence(timeout: 8))
        map.tap()
        let all = app.buttons["heatmap.all"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        XCTAssertTrue(all.isSelected, "opens on All pitches")
        XCTAssertTrue(app.descendants(matching: .any)["heatmap.batterSide"].exists, "shows which side the batter stands")

        // Calling a pitch from the map brings the zone forward (2026-12-08).
        app.showGamePanel()
        app.buttons["Pitch Location Map"].tap()
        XCTAssertTrue(all.waitForExistence(timeout: 5)); sleep(1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.578)).tap(); sleep(1)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '4 Seam'")).allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(all.waitForNonExistence(timeout: 5), "the map closes")
        XCTAssertTrue(app.descendants(matching: .any)["tracker.gamePanel"].waitForNonExistence(timeout: 3),
                      "the zone is in front for the called pitch")
    }
}
