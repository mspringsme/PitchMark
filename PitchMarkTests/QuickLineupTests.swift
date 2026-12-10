//
//  QuickLineupTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-09:
//  Q1 the quick lineup adds #1-#9, skips numbers already on the roster, and
//     adds nothing when all nine are there.
//  O1 (rule) an opponent you made has its coach-only sections locked; your
//     own team doesn't; moving the team to My Teams unlocks them.
//

import XCTest
@testable import PitchMark

final class QuickLineupTests: XCTestCase {

    func testAddsTheMissingNumbers() {
        XCTAssertEqual(QuickLineup.missing(existingJerseys: []), ["1", "2", "3", "4", "5", "6", "7", "8", "9"])
        XCTAssertEqual(QuickLineup.missing(existingJerseys: ["3", nil, " 7 ", "22"]), ["1", "2", "4", "5", "6", "8", "9"])
        XCTAssertEqual(QuickLineup.missing(existingJerseys: (1...9).map(String.init)), [], "nothing when all nine are there")
    }

    func testAnOpponentsCoachOnlySectionsAreLocked() {
        var game = Game(opponent: "Hawks", date: Date(), jerseyNumbers: [])
        game.teamId = "ours"
        game.awayTeamId = "hawks"
        func side(_ id: String, movedToMine: Set<String> = []) -> TeamSides.Side {
            TeamSides.side(teamId: id, movedToMine: movedToMine, movedToOpponents: [], madeAsOpponent: [], games: [game])
        }
        XCTAssertTrue(TeamScreenRules.coachOnlyLocked(isOwner: true, side: side("hawks")), "an opponent")
        XCTAssertFalse(TeamScreenRules.coachOnlyLocked(isOwner: true, side: side("ours")), "our team")
        XCTAssertFalse(TeamScreenRules.coachOnlyLocked(isOwner: true, side: side("hawks", movedToMine: ["hawks"])),
                       "moved to My Teams")
        XCTAssertFalse(TeamScreenRules.coachOnlyLocked(isOwner: false, side: side("hawks")),
                       "a team you joined is someone else's - its own rules apply")
    }
}
