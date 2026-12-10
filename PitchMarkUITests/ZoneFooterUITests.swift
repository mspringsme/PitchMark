//
//  ZoneFooterUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-09:
//  K1 (UI) switching to the opponent pitching asks No Key once; after OK a
//     second trip doesn't ask.
//  U1 the count sits in the zone card under the lowest ball spots; the
//     recent pitches and the clock sit under the zone and above the tab
//     bar, and a saved pitch shows in the strip.
//  U2 a new batter flashes the selected batter-side button.
//

import XCTest

@MainActor
final class ZoneFooterUITests: XCTestCase {
    private func launch(_ extra: [String]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITestDemo"] + extra
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["pitching.side"].waitForExistence(timeout: 20))
        return app
    }

    func testTheOpponentHalfInningAssumesNoKeyOnce() {
        let app = launch(["-UITestTwoSides", "-UITestKeyMemory"])
        if app.buttons["Keep No Key"].waitForExistence(timeout: 3) { app.buttons["Keep No Key"].tap() }
        app.setPitchingSide("away")
        let ok = app.buttons["opponentKey.ok"]
        XCTAssertTrue(ok.waitForExistence(timeout: 5), "asks the first time")
        XCTAssertTrue(app.buttons["opponentKey.useKey"].exists)
        XCTAssertFalse(app.buttons["Keep No Key"].exists, "not the per-pitcher pop-up as well")
        ok.tap()
        XCTAssertTrue(ok.waitForNonExistence(timeout: 3))
        app.setPitchingSide("home")
        if app.buttons["Keep"].waitForExistence(timeout: 2) { app.buttons["Keep"].tap() }
        app.setPitchingSide("away")
        if app.buttons["Keep"].waitForExistence(timeout: 2) { app.buttons["Keep"].tap() }
        XCTAssertFalse(ok.waitForExistence(timeout: 3), "only once per game")
        XCTAssertFalse(app.buttons["Keep No Key"].exists, "the opponent's pitcher isn't asked")
    }

    func testTheStripClockAndCountSitUnderTheZone() {
        let app = launch([])
        app.showZone()
        app.buttons["4 Seam"].pickChip()
        app.buttons["Ball Up"].firstMatch.tap(); sleep(1); app.buttons["Ball Up"].firstMatch.tap()
        let save = app.buttons["result.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 8)); save.tap()
        app.showZone()
        let tally = app.staticTexts["recent.tally"]
        XCTAssertTrue(tally.waitForExistence(timeout: 5))
        XCTAssertEqual(tally.label, "Last 1: 0 strikes · 1 ball")
        let zoneSpot = app.buttons["Ball ↓"].firstMatch
        XCTAssertGreaterThan(tally.frame.minY, zoneSpot.frame.maxY, "under the zone")
        let clock = app.buttons["gameClock"]
        let count = app.staticTexts["zone.countLine"]
        XCTAssertTrue(clock.exists && count.exists)
        XCTAssertEqual(count.label, "Balls 1   Strikes 0   Outs 0")
        XCTAssertGreaterThan(count.frame.minY, zoneSpot.frame.maxY, "the count under the lowest ball spots")
        XCTAssertLessThan(count.frame.maxY, tally.frame.minY, "inside the zone card")
        XCTAssertGreaterThan(clock.frame.minY, tally.frame.maxY)
        XCTAssertLessThanOrEqual(clock.frame.maxY, app.tabBars.firstMatch.frame.minY + 1, "above the tab bar")
        clock.tap()
        let start = app.buttons["gameClock.startPause"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        // A clock from an earlier run of this demo game is kept on the phone.
        let reset = app.buttons["Reset"]
        if reset.isEnabled { reset.tap() }
        start.tap()
        XCTAssertTrue(app.staticTexts["gameClock.left"].label.hasPrefix("1:"), "counting down from the limit")
    }

    func testANewBatterFlashesTheBatterSide() {
        let app = launch(["-UITestBench"])
        app.showZone()
        let next = app.descendants(matching: .any).matching(identifier: "atBat.22").firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        next.tap()
        let flashing = NSPredicate(format: "value == 'flashing'")
        let either = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'batterSide.'"))
        var saw = false
        saw = either.matching(flashing).firstMatch.waitForExistence(timeout: 1.2)
        XCTAssertTrue(saw, "the selected side flashes")
    }
}

/// R2 (2026-12-09, user): a pitch that lands in the ball area but is fouled
/// or hit still sits in the ball area on its small zone, and its word says
/// Foul / Hit - the location and the result are read separately.
@MainActor
final class RecentPitchResultUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestReviewEveryPitch"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["pitching.side"].waitForExistence(timeout: 20))
        app.showZone()
    }

    private func tapWhenHittable(_ element: XCUIElement, in scroll: XCUIElement? = nil) {
        XCTAssertTrue(element.waitForExistence(timeout: 8), "\(element)")
        var attempts = 0
        while !element.isHittable && attempts < 6 {
            scroll?.swipeUp(velocity: .slow)
            attempts += 1
        }
        element.tap()
    }

    private func openSheet(at spot: String) -> XCUIElement {
        app.showZone()
        app.buttons["4 Seam"].pickChip()
        tapWhenHittable(app.buttons[spot].firstMatch)
        sleep(1)
        tapWhenHittable(app.buttons[spot].firstMatch)
        XCTAssertTrue(app.buttons["Save Result"].waitForExistence(timeout: 8), "result sheet")
        return app.scrollViews["result.scroll"]
    }

    private func save(_ sheet: XCUIElement) {
        let save = app.buttons["Save Result"]
        sheet.swipeDown(velocity: .fast)
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertTrue(save.isEnabled, "Save enabled")
        save.tap()
        let confirm = app.buttons["Save"]
        if confirm.waitForExistence(timeout: 4) { confirm.tap() }
        sleep(2)
    }

    private func newest(_ index: Int) -> (zone: String, word: String) {
        app.showZone()
        let zone = app.descendants(matching: .any)["recent.zone.\(index)"]
        let word = app.staticTexts["recent.result.\(index)"]
        XCTAssertTrue(zone.waitForExistence(timeout: 8) && word.exists)
        return (zone.value as? String ?? "", word.label)
    }

    func testAFouledOrHitBallStaysInTheBallArea() {
        // 1: high, out of the zone, fouled off.
        var sheet = openSheet(at: "Ball Up")
        // A ball spot opens with Ball on, which greys out Foul (as on the
        // phone): Ball off first, then Foul.
        let foul = app.buttons["Foul"].firstMatch
        XCTAssertTrue(foul.waitForExistence(timeout: 5))
        XCTAssertFalse(foul.isEnabled, "Foul is off while Ball is on")
        tapWhenHittable(app.buttons["Ball"].firstMatch, in: sheet)
        XCTAssertTrue(foul.isEnabled)
        tapWhenHittable(foul, in: sheet)
        save(sheet)
        var shown = newest(0)
        XCTAssertEqual(shown.zone, "ball zone 2,0", "sits above the strike box")
        XCTAssertEqual(shown.word, "Foul")

        // 2: low and inside, out of the zone, hit into the field.
        sheet = openSheet(at: "Ball ↓ & In")
        tapWhenHittable(app.buttons["Hit"].firstMatch, in: sheet)
        let field = app.otherElements["result.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "field")
        var attempts = 0
        while !field.isHittable && attempts < 6 { sheet.swipeUp(velocity: .slow); attempts += 1 }
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.35)).tap()
        save(sheet)
        shown = newest(1)
        XCTAssertTrue(shown.zone.hasPrefix("ball zone"), "still in the ball area: \(shown.zone)")
        XCTAssertTrue(["Hit", "1B"].contains(shown.word), "a hit, not Ball: \(shown.word)")

        // The first one is unchanged beside it.
        XCTAssertEqual(newest(0).word, "Foul")
    }
}

/// I1 (UI): tapping an inning circle twice goes top, then bottom.
@MainActor
final class InningHalfUITests: XCTestCase {
    func testTwoTapsTopThenBottom() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITestDemo"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["pitching.side"].waitForExistence(timeout: 20))
        app.showGamePanel()
        let three = app.buttons["inning.3"]
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        three.tap()
        XCTAssertEqual(three.value as? String, "top", "first tap: top of the 3rd")
        XCTAssertEqual(app.buttons["inning.2"].value as? String, "full")
        XCTAssertEqual(app.buttons["inning.4"].value as? String, "empty")
        three.tap()
        XCTAssertEqual(three.value as? String, "bottom", "second tap: bottom of the 3rd")
        app.buttons["inning.4"].tap()
        XCTAssertEqual(app.buttons["inning.4"].value as? String, "top", "the next inning starts at the top")
    }
}
