//
//  TrackerLayoutTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-08 (the game screen redesign, T1):
//  - the two columns and margins add up to the screen width on every
//    iPhone width, and the right column stays wide enough for the zone;
//  - with no game (no at-bat column) the right column takes the width;
//  - a batter button's name is the last word of the player's name, none
//    for a number-only player or an empty name.
//

import XCTest
@testable import PitchMark

final class TrackerLayoutTests: XCTestCase {

    func testTheColumnsFillTheScreenOnEveryIPhone() {
        // SE / 16e / 17 / 17 Pro Max widths.
        for width: CGFloat in [375, 390, 402, 440] {
            let right = TrackerLayout.rightColumnWidth(screenWidth: width, hasLeftColumn: true)
            let used = TrackerLayout.sideMargin * 2 + TrackerLayout.leftColumnWidth + TrackerLayout.gap + right
            XCTAssertEqual(used, width, accuracy: 0.5, "columns add up on a \(width) pt screen")
            XCTAssertGreaterThanOrEqual(right, 250, "room for the zone's five circles on a \(width) pt screen")
        }
    }

    func testWithNoGameTheRightColumnTakesTheWidth() {
        XCTAssertEqual(TrackerLayout.rightColumnWidth(screenWidth: 402, hasLeftColumn: false),
                       402 - TrackerLayout.sideMargin * 2)
    }

    func testABatterButtonShowsTheLastName() {
        XCTAssertEqual(TrackerLayout.batterLastName("Kenzie Smith"), "Smith")
        XCTAssertEqual(TrackerLayout.batterLastName("  Mary Ann  Jones "), "Jones")
        XCTAssertEqual(TrackerLayout.batterLastName("Maya"), "Maya", "a one-word name is itself")
        XCTAssertNil(TrackerLayout.batterLastName("#12"), "number-only: just the number")
        XCTAssertNil(TrackerLayout.batterLastName("   "))
    }
}
