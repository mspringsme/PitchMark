//
//  LineupRulesTests.swift
//  PitchMarkTests
//
//  DH (baseball) and DP/Flex (softball), recorded not enforced
//  (2026-12-04, approved list).
//

import XCTest
@testable import PitchMark

final class LineupRulesTests: XCTestCase {
    private let dp = UUID(), flex = UUID(), short = UUID(), pitcher = UUID()

    // 1
    func testANonBatterIsSkippedAndComesBack() {
        let cells = [JerseyCell(id: dp, jerseyNumber: "7"), JerseyCell(id: flex, jerseyNumber: "12"),
                     JerseyCell(id: short, jerseyNumber: "3")]
        XCTAssertEqual(LineupFieldPositions.batting(cells, notBatting: [flex]).map(\.jerseyNumber), ["7", "3"])
        XCTAssertEqual(LineupFieldPositions.batting(cells, notBatting: []).count, 3, "back when switched on")
    }

    // 2
    func testDefenseLeavesOutDHAndDPButKeepsTheFlex() {
        let positions: [UUID: String] = [dp: "DP", flex: "1B", short: "SS", pitcher: "DH"]
        let defense = FieldingPlay.defense(
            cells: [(dp, "h-dp", "#7"), (flex, "h-flex", "#12"), (short, "h-ss", "#3"), (pitcher, "h-dh", "#22")],
            positions: positions)
        XCTAssertEqual(defense.map(\.position).sorted(), ["1B", "SS"])
        XCTAssertEqual(defense.first { $0.position == "1B" }?.hitterId, "h-flex", "the Flex fields")
    }

    // 3
    func testItSavesWithTheGameAndOlderGamesAreAllBatting() {
        let positions: [UUID: String] = [dp: "DP", flex: "1B", short: "SS"]
        let stored = LineupFieldPositions.encode(positions, notBatting: [flex])
        XCTAssertEqual(stored[flex.uuidString], "1B~nb")
        XCTAssertEqual(LineupFieldPositions.decode(stored), positions, "positions load back unchanged")
        XCTAssertEqual(LineupFieldPositions.notBatting(stored), [flex])

        let older: [String: String] = [dp.uuidString: "SS", flex.uuidString: "1B"]
        XCTAssertTrue(LineupFieldPositions.notBatting(older).isEmpty, "everyone bats")
        // Not batting with no position yet still keeps the mark.
        let onlyMark = LineupFieldPositions.encode([:], notBatting: [pitcher])
        XCTAssertEqual(LineupFieldPositions.notBatting(onlyMark), [pitcher])
        XCTAssertTrue(LineupFieldPositions.decode(onlyMark).isEmpty)
    }

    // 4
    func testSoftballOffersDPAndFlexBaseballOffersDH() {
        XCTAssertTrue(LineupFieldPositions.choices(for: .softball).contains("DP"))
        XCTAssertFalse(LineupFieldPositions.choices(for: .softball).contains("DH"))
        XCTAssertTrue(LineupFieldPositions.choices(for: .baseball).contains("DH"))
        XCTAssertFalse(LineupFieldPositions.choices(for: .baseball).contains("DP"))
        XCTAssertEqual(LineupFieldPositions.label(position: "1B", bats: false, sport: .softball), "1B · FLEX")
        XCTAssertEqual(LineupFieldPositions.label(position: "P", bats: false, sport: .baseball), "P · no bat")
        XCTAssertEqual(LineupFieldPositions.label(position: "SS", bats: true, sport: .softball), "SS")
    }

    // 5
    func testTheGuideMatchesTheSport() {
        let softball = LineupRulesGuide.sections(for: .softball).flatMap(\.points).joined(separator: " ")
        let baseball = LineupRulesGuide.sections(for: .baseball).flatMap(\.points).joined(separator: " ")
        XCTAssertTrue(softball.contains("Flex") && softball.contains("DP"))
        XCTAssertFalse(softball.contains("Designated Hitter"))
        XCTAssertTrue(baseball.contains("DH"))
        XCTAssertFalse(baseball.contains("Flex"))
        for sport in LineupSport.allCases {
            let titles = LineupRulesGuide.sections(for: sport).map(\.title)
            XCTAssertEqual(titles, ["Before the game", "During the game", "Telling the umpire", "Rules vary"])
        }
    }
}
