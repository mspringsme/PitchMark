//
//  RestoredSideTests.swift
//  PitchMarkTests
//
//  Approved 2026-11-28: a game reopens on the side that was pitching -
//  from Home and on a relaunch into an open game alike (the relaunch path
//  used to come back on Home every time).
//

import XCTest
@testable import PitchMark

final class RestoredSideTests: XCTestCase {
    func testAGameReopensOnTheSideThatWasPitching() {
        var memory = TrackerSelectionMemory()
        memory.setPitchingSide(.away)
        XCTAssertEqual(memory.restoredSide(hasAwayTeam: true), .away, "Away was pitching")
        XCTAssertEqual(memory.restoredSide(hasAwayTeam: false), .home, "no away team any more")

        memory.setPitchingSide(.home)
        XCTAssertEqual(memory.restoredSide(hasAwayTeam: true), .home)

        XCTAssertEqual(TrackerSelectionMemory().restoredSide(hasAwayTeam: true), .home, "no memory yet")
    }

    func testTheSideSurvivesASaveAndLoad() {
        let defaults = UserDefaults(suiteName: "RestoredSideTests")!
        defaults.removePersistentDomain(forName: "RestoredSideTests")
        TrackerSelectionMemory.update(gameId: "g1", defaults: defaults) { $0.setPitchingSide(.away) }
        let loaded = TrackerSelectionMemory.load(gameId: "g1", defaults: defaults)
        XCTAssertEqual(loaded.restoredSide(hasAwayTeam: true), .away)
        XCTAssertEqual(TrackerSelectionMemory.load(gameId: "other", defaults: defaults)
            .restoredSide(hasAwayTeam: true), .home, "another game has its own memory")
        defaults.removePersistentDomain(forName: "RestoredSideTests")
    }
}
