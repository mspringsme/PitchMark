//
//  JoinRequestTests.swift
//  PitchMarkTests
//
//  Family joiners are confirmed by the coach (2026-12-02): a family code
//  asks; the coach approves with exactly the role asked for. The rules side
//  is rules-tests/tests/joinRequests.test.mjs (J1-J9).
//

import XCTest
@testable import PitchMark

@MainActor
final class JoinRequestTests: XCTestCase {
    func testOnlyTheReusableFamilyCodeAsks() {
        XCTAssertTrue(JoinRequestRules.asksToJoin(roles: ["parent"], multiUse: true), "the Family link asks")
        XCTAssertFalse(JoinRequestRules.asksToJoin(roles: ["assistant"], multiUse: false), "a Scheduler link joins")
        XCTAssertFalse(JoinRequestRules.asksToJoin(roles: ["follower"], multiUse: true), "a follower code follows")
        XCTAssertFalse(JoinRequestRules.asksToJoin(roles: ["parent"], multiUse: false))
    }

    func testApprovingAddsExactlyTheFamilyRoleAskedFor() {
        let asked = TeamJoinRequest(uid: "fam1", name: "Juju's mom", teamName: "Reds",
                                    roles: ["parent", "coach"], teamId: "reds")
        let membership = JoinRequestRules.membership(approving: asked, by: "coach")
        XCTAssertEqual(membership.uid, "fam1")
        XCTAssertEqual(membership.roles, [.parent], "never more than Family")
        XCTAssertEqual(membership.addedByUid, "coach")
        XCTAssertEqual(membership.name, "Juju's mom")
    }

    func testARequestReadsWithFriendlyDefaults() {
        let request = TeamJoinRequest(teamId: "reds", data: ["uid": "fam1", "name": "", "roles": ["parent"]])
        XCTAssertEqual(request?.name, "A family")
        XCTAssertEqual(request?.teamName, "the team", "an older family code carries no team name")
        XCTAssertNil(TeamJoinRequest(teamId: "reds", data: ["name": "x"]), "no uid, no request")
    }

    /// What the app writes must be exactly what the rules accept.
    func testTheRequestFieldsMatchTheRules() throws {
        let rules = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("firestore.rules"),
                               encoding: .utf8)
        let block = try XCTUnwrap(rules.range(of: "match /joinRequests/{requesterUid}"))
        let after = String(rules[block.upperBound...])
        let keysLine = try XCTUnwrap(after.components(separatedBy: "\n").first { $0.contains("keys().hasOnly") })
        let allowed = Set(keysLine.components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element))
        let written = Set(JoinRequestRules.requestData(uid: "u", name: "n", teamName: "t", token: "k").keys)
        XCTAssertEqual(written, allowed)
    }

    /// The family's phone reacts (2026-12-03): membership there = approved
    /// (even once the request is gone); request gone with no membership =
    /// declined or cancelled; both waiting = nothing yet.
    func testTheFamilysPhoneReadsApprovedAndDeclined() {
        XCTAssertEqual(JoinRequestWatcher.change(teamId: "reds", memberExists: true, requestExists: true),
                       .approved(teamId: "reds"))
        XCTAssertEqual(JoinRequestWatcher.change(teamId: "reds", memberExists: true, requestExists: false),
                       .approved(teamId: "reds"), "approval clears the request after adding the member")
        XCTAssertEqual(JoinRequestWatcher.change(teamId: "reds", memberExists: false, requestExists: false),
                       .gone(teamId: "reds"), "declined")
        XCTAssertNil(JoinRequestWatcher.change(teamId: "reds", memberExists: false, requestExists: true), "still waiting")
    }
}
