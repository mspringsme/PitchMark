//
//  PitcherToPTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-10 (F2): picking a pitcher who's in the lineup sets
//  them to P and takes P off the old one - that team only; a pitcher not in
//  the lineup changes nothing; who isn't batting is kept.
//

import XCTest
@testable import PitchMark

final class PitcherToPTests: XCTestCase {
    private let kenzie = UUID(), maci = UUID(), theirP = UUID(), bench = UUID()

    func testThePickedPitcherGoesToP() {
        let positions: [UUID: String] = [maci: "P", kenzie: "SS", theirP: "P"]
        let ours: Set<UUID> = [kenzie, maci]
        let next = PitcherPositionRule.placingPitcher(cellId: kenzie, positions: positions, teamCellIds: ours)
        XCTAssertEqual(next?[kenzie], "P")
        XCTAssertNil(next?[maci], "the old P loses it")
        XCTAssertEqual(next?[theirP], "P", "the other team's P is theirs")
    }

    func testNotInTheLineupChangesNothing() {
        XCTAssertNil(PitcherPositionRule.placingPitcher(cellId: nil, positions: [maci: "P"], teamCellIds: [maci]))
        XCTAssertNil(PitcherPositionRule.placingPitcher(cellId: bench, positions: [maci: "P"], teamCellIds: [maci]),
                     "a cell that isn't this team's")
        XCTAssertNil(PitcherPositionRule.placingPitcher(cellId: maci, positions: [maci: "P"], teamCellIds: [maci]),
                     "already at P")
    }

    func testNotBattingIsKept() {
        // The save keeps who isn't batting (`~nb`); the map itself is plain.
        let stored = LineupFieldPositions.encode([kenzie: "P"], notBatting: [kenzie])
        let next = PitcherPositionRule.placingPitcher(cellId: kenzie, positions: [:], teamCellIds: [kenzie])
        XCTAssertNotNil(next)
        let saved = LineupFieldPositions.encode(next!, notBatting: LineupFieldPositions.notBatting(stored))
        XCTAssertEqual(LineupFieldPositions.notBatting(saved), [kenzie])
        XCTAssertEqual(LineupFieldPositions.decode(saved)[kenzie], "P")
    }
}
