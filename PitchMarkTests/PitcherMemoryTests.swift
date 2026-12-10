//
//  PitcherMemoryTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-09:
//  P1 taking the other team's pitcher off the button never erases a side's
//     remembered pitcher; picking a pitcher (or no one) still updates it.
//

import XCTest
@testable import PitchMark

final class PitcherMemoryTests: XCTestCase {

    func testTakingTheOtherTeamsPitcherOffKeepsTheMemory() {
        var memory = TrackerSelectionMemory()
        memory.setPitcher("hawks-ace", for: .away)
        memory.setPitcher("our-ace", for: .home)
        // A side switch to the Hawks takes our pitcher off the button.
        memory.notePitcherOnButton(nil, side: .away, change: .offSide)
        XCTAssertEqual(memory.pitcherId(for: .away), "hawks-ace", "the Hawks' pitcher is still remembered")
        memory.notePitcherOnButton(nil, side: .home, change: .offSide)
        XCTAssertEqual(memory.pitcherId(for: .home), "our-ace")
    }

    func testAPickIsRemembered() {
        var memory = TrackerSelectionMemory()
        memory.setPitcher("hawks-ace", for: .away)
        memory.notePitcherOnButton("hawks-reliever", side: .away, change: .picked)
        XCTAssertEqual(memory.pitcherId(for: .away), "hawks-reliever")
        memory.notePitcherOnButton(nil, side: .away, change: .picked)
        XCTAssertNil(memory.pitcherId(for: .away), "choosing no one is a choice")
    }
}
