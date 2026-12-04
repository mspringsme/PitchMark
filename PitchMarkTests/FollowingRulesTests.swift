//
//  FollowingRulesTests.swift
//  PitchMarkTests
//
//  The follower's list (2026-12-03): one row per followed team (the rows
//  used to share the account's uid as their identity and stuck), teams
//  you're now a member of left out, old games folded under Earlier.
//

import XCTest
@testable import PitchMark

final class FollowingRulesTests: XCTestCase {
    private func followed(_ teamId: String, _ name: String, approved: Bool = true) -> FeedFollower {
        FeedFollower(uid: "gran", name: "Gran", approved: approved, teamName: name, teamId: teamId)
    }

    func testEachFollowedTeamIsItsOwnRow() {
        let reds = followed("reds", "Reds"), hawks = followed("hawks", "Hawks")
        XCTAssertNotEqual(reds.id, hawks.id, "same follower, two teams - two rows")
    }

    func testATeamYouJoinedIsntAlsoUnderFollowing() {
        let list = FollowingRules.listed([followed("reds", "Reds"), followed("hawks", "Hawks")],
                                         memberTeamIds: ["reds"])
        XCTAssertEqual(list.map(\.teamName), ["Hawks"])
        XCTAssertEqual(FollowingRules.listed([followed("reds", "Reds"), followed("ants", "Ants")], memberTeamIds: [])
            .map(\.teamName), ["Ants", "Reds"], "by name")
    }

    func testOldGamesFoldUnderEarlier() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let games: [(String, Date?)] = [
            ("today", now.addingTimeInterval(-3_600)),
            ("tomorrow", now.addingTimeInterval(86_400)),
            ("twoDaysAgo", now.addingTimeInterval(-2 * 86_400)),
            ("lastWeek", now.addingTimeInterval(-7 * 86_400)),
            ("noDate", nil)
        ]
        let split = FollowingRules.split(games, startsAt: \.1, now: now)
        XCTAssertEqual(split.recent.map(\.0), ["today", "tomorrow", "twoDaysAgo", "noDate"])
        XCTAssertEqual(split.earlier.map(\.0), ["lastWeek"])
    }
}
