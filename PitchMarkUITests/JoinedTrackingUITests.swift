//
//  JoinedTrackingUITests.swift
//  PitchMarkUITests
//
//  A parent tracking a game for a team they joined (2026-12-02, approved):
//  the Reds' roster pitchers (never the parent's own), and a one-tap 1-9
//  lineup for an opponent with no roster. `-UITestJoinedGame` seeds the
//  demo game as Reds (the coach's roster) vs. Sycos.
//

import XCTest

@MainActor
final class JoinedTrackingUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo", "-UITestJoinedGame"]
        app.launch()
    }

    func testTheJoinedTeamsPitchersAndAQuickOpponent() {
        // The demo's own pitcher came off: he isn't a Red.
        let picker = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Select a pitcher'")).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 15), "no leftover pitcher")
        picker.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Maya'")).firstMatch
            .waitForExistence(timeout: 5), "the Reds' pitcher")
        app.buttons["picker.scope.teamPlayers"].firstMatch.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Juju'")).firstMatch
            .waitForExistence(timeout: 5), "and the Reds' players")
        XCTAssertFalse(app.buttons["picker.topAction"].exists, "no adding to the coach's roster")
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Maya'")).firstMatch.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Maya'")).firstMatch
            .waitForExistence(timeout: 5), "Maya is pitching")
        XCTAssertFalse(app.buttons["Keep No Key"].waitForExistence(timeout: 2), "no key question for a family's game")

        // Track Game is the only mode.
        let keyMenu = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Track Game'")).firstMatch
        XCTAssertTrue(keyMenu.waitForExistence(timeout: 5), "the Key menu reads Track Game")
        keyMenu.tap()
        XCTAssertFalse(app.buttons["Call Pitches"].waitForExistence(timeout: 2), "no Call Pitches to pick")
        app.swipeDown(velocity: .fast)   // close the menu
        // The Key menu grew (Guide…, 2026-12-05) and the swipe no longer
        // closes it; a tap on the lineup column's empty space (outside the
        // menu, nothing to press there) does.
        if app.buttons["Open Call Sheet"].exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.55)).tap()
        }
        XCTAssertTrue(app.buttons["Open Call Sheet"].waitForNonExistence(timeout: 3), "the menu closed")

        // Sycos have no roster: one tap gives them batters 1-9.
        let opponent = app.buttons["Opponent pitching"].firstMatch
        for _ in 0..<3 where !opponent.isHittable { app.swipeDown() }
        opponent.tap()
        let quick = app.buttons["opponent.quickLineup"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        quick.tap()
        XCTAssertTrue(quick.waitForNonExistence(timeout: 5), "the sheet closes")

        // Reds pitching: the Sycos bat - 1 through 9, none of the Reds' 7 or 12.
        let ours = app.buttons["Our team pitching"].firstMatch
        for _ in 0..<3 where !ours.isHittable { app.swipeDown() }
        ours.tap()
        XCTAssertTrue(app.buttons["9"].firstMatch.waitForExistence(timeout: 5), "Sycos #9")
        XCTAssertTrue(app.buttons["1"].firstMatch.exists)
        XCTAssertFalse(app.buttons["12"].exists, "Juju (12) isn't batting for the Sycos")

        // Their pitcher: any of the quick batters (Players - nobody is at P).
        let opp = app.buttons["Opponent pitching"].firstMatch
        for _ in 0..<3 where !opp.isHittable { app.swipeDown() }
        opp.tap()
        let theirPicker = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Select a pitcher'")).firstMatch
        XCTAssertTrue(theirPicker.waitForExistence(timeout: 5))
        theirPicker.tap()
        let four = app.buttons.containing(NSPredicate(format: "label CONTAINS '#4'")).firstMatch
        XCTAssertTrue(four.waitForExistence(timeout: 5), "the quick batters, ready to pitch")
        XCTAssertTrue(app.buttons["picker.topAction"].exists, "and a new pitcher from scratch")
        four.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS '#4'")).firstMatch
            .waitForExistence(timeout: 5), "#4 is pitching")
    }
}
