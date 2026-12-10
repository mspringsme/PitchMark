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

/// P2 (approved 2026-12-09): putting each side's pitcher back after a
/// relaunch - the opponent's pitcher was forgotten after a force quit.
final class SidePitcherRestoreTests: XCTestCase {
    private let hawksAce = "hawks-ace", ourAce = "our-ace"
    private func belongsToHawks(_ id: String) -> Bool { id == "hawks-ace" || id == "hawks-p" }

    func testRememberedBeatsP() {
        XCTAssertEqual(SidePitcherRestore.pitcherToRestore(remembered: hawksAce, atP: "hawks-p",
                                                           belongs: belongsToHawks, loaded: [hawksAce, "hawks-p"]), hawksAce)
    }

    func testPWhenNothingIsRemembered() {
        XCTAssertEqual(SidePitcherRestore.pitcherToRestore(remembered: nil, atP: "hawks-p",
                                                           belongs: belongsToHawks, loaded: ["hawks-p"]), "hawks-p")
    }

    func testTheOtherSidesPitcherIsNeverPutBack() {
        XCTAssertEqual(SidePitcherRestore.pitcherToRestore(remembered: ourAce, atP: "hawks-p",
                                                           belongs: belongsToHawks, loaded: [ourAce, "hawks-p"]), "hawks-p",
                       "our pitcher in the Hawks' memory is skipped; their P comes back")
    }

    func testNothingUntilTheyHaveLoaded() {
        XCTAssertNil(SidePitcherRestore.pitcherToRestore(remembered: hawksAce, atP: nil,
                                                         belongs: belongsToHawks, loaded: [ourAce]),
                     "not loaded yet: wait, don't pick someone else")
        XCTAssertFalse(SidePitcherRestore.sidesKnown(hasAwayTeam: true, awayPitchersLoadedForThisGame: false))
        XCTAssertTrue(SidePitcherRestore.sidesKnown(hasAwayTeam: true, awayPitchersLoadedForThisGame: true))
        XCTAssertTrue(SidePitcherRestore.sidesKnown(hasAwayTeam: false, awayPitchersLoadedForThisGame: false))
    }

    func testOnlyTheCoachsPickIsRemembered() {
        var memory = TrackerSelectionMemory()
        memory.setPitcher(hawksAce, for: .away)
        memory.notePitcherOnButton(ourAce, side: .away, change: .restored)
        XCTAssertEqual(memory.pitcherId(for: .away), hawksAce,
                       "an app restore (a launch-time pick) never saves over the opponent's pitcher")
        memory.notePitcherOnButton("hawks-p", side: .away, change: .picked)
        XCTAssertEqual(memory.pitcherId(for: .away), "hawks-p")
    }
}
