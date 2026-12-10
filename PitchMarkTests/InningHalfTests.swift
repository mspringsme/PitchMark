//
//  InningHalfTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-09:
//  I1 a new inning's circle goes to its top; the current one's circle goes
//     top -> bottom -> top; earlier innings full, the current one's top or
//     bottom half, later empty.
//  I2 top / bottom rides the synced scoreboard: published to the room,
//     taken from a room snapshot (kept when an older build sends none),
//     kept by the on-device snapshot (top for older snapshots).
//  C2 the clock editor says "left", then "over" once time is up.
//

import XCTest
@testable import PitchMark

final class InningHalfTests: XCTestCase {

    func testTheCircleTaps() {
        XCTAssertTrue(InningHalfTap.tap(circle: 4, inning: 3, bottom: true) == (4, false), "a new inning starts at the top")
        XCTAssertTrue(InningHalfTap.tap(circle: 4, inning: 4, bottom: false) == (4, true), "second tap: bottom")
        XCTAssertTrue(InningHalfTap.tap(circle: 4, inning: 4, bottom: true) == (4, false), "third tap: back to the top")
        XCTAssertTrue(InningHalfTap.tap(circle: 2, inning: 4, bottom: true) == (2, false), "going back an inning starts at its top")
    }

    func testTheFill() {
        XCTAssertEqual(InningHalfTap.fill(circle: 2, inning: 4, bottom: false), .full)
        XCTAssertEqual(InningHalfTap.fill(circle: 4, inning: 4, bottom: false), .top)
        XCTAssertEqual(InningHalfTap.fill(circle: 4, inning: 4, bottom: true), .bottom,
                       "the bottom half - only innings already played are full")
        XCTAssertEqual(InningHalfTap.fill(circle: 5, inning: 4, bottom: true), .empty)
    }

    func testTopOrBottomSyncs() {
        var fields = LiveProgressFields()
        fields.board.inning = 4
        fields.board.inningBottom = true
        XCTAssertEqual(fields.payload["inningBottom"] as? Bool, true, "published to the room")

        let fromPartner = LiveProgressFields().applying(roomData: ["inning": 5, "inningBottom": true])
        XCTAssertEqual(fromPartner.board.inning, 5)
        XCTAssertTrue(fromPartner.board.inningBottom, "taken from the room")

        let fromOldBuild = fields.applying(roomData: ["inning": 4])
        XCTAssertTrue(fromOldBuild.board.inningBottom, "an older build sends none: ours stays")

        let snapshot = LocalProgressSnapshot(fields: fields, updatedAt: 0, progressRevision: 0)
        let data = try! JSONEncoder().encode(snapshot)
        let back = try! JSONDecoder().decode(LocalProgressSnapshot.self, from: data)
        XCTAssertTrue(back.restored(over: LiveProgressFields()).fields.board.inningBottom, "kept on the phone")

        // A snapshot written before this field: the top.
        var json = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        json.removeValue(forKey: "inningBottom")
        let old = try! JSONDecoder().decode(LocalProgressSnapshot.self,
                                            from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(old.restored(over: LiveProgressFields()).fields.board.inningBottom)
    }

    func testTheClockSaysOver() {
        XCTAssertEqual(GameClock.editorText(48 * 60 + 30), "48:30 left")
        XCTAssertEqual(GameClock.editorText(-130), "2:10 over")
    }
}
