//
//  ChipPicking.swift
//  PitchMarkUITests
//
//  Tapping the picked pitch chip deselects it (2026-11-21), so a test that
//  wants a chip picked taps it only when it isn't already.
//
//  The Game panel sits over the strike zone (2026-12-08) and a chip tap
//  brings the zone forward. A chip that's already picked is tapped off and
//  on again - the same as a coach re-picking it - so the zone comes forward
//  without pinning it the way the Zone toggle does (a saved pitch then puts
//  the Game panel back, as in the app).
//

import XCTest

extension XCUIElement {
    func pickChip(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitForExistence(timeout: 15), "\(self) missing", file: file, line: line)
        if isSelected { tap() }
        tap()
    }
}

extension XCUIApplication {
    /// The Game | Zone toggle (TrackerLayout.swift).
    var trackerViewToggle: XCUIElement { segmentedControls["tracker.view"].firstMatch }

    /// The strike zone in front of the Game panel - the coach's own pick,
    /// so it stays after a pitch saves (use `showGamePanel` to go back).
    func showZone() {
        let zone = trackerViewToggle.buttons["Zone"]
        if zone.exists, !zone.isSelected { zone.tap() }
    }

    /// The Game panel in front of the strike zone.
    func showGamePanel() {
        let game = trackerViewToggle.buttons["Game"]
        if game.exists, !game.isSelected { game.tap() }
    }
}
