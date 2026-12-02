//
//  ClipPlaysTests.swift
//  PitchMarkTests
//
//  2026-12-01: the plays tapped while filming ride the queued clip, so
//  Send Clips (and the message) say what's in it.
//

import XCTest
@testable import PitchMark

final class ClipPlaysTests: XCTestCase {
    private let half = HalfInningKey(inning: 3, pitchingSide: "home")

    private func clip(_ plays: [ClipMarkKind]?) -> QueuedClip {
        QueuedClip(id: "m1", gameId: "g", half: half, batterName: "#12 Juju", pitchEventId: nil,
                   recipientIds: ["r"], queuedAt: Date(timeIntervalSince1970: 0), plays: plays)
    }

    func testThePlaysLabel() {
        XCTAssertEqual(clip([.ball, .swingingStrike, .hit]).playsLabel, "Ball · Swing K · Hit")
        XCTAssertEqual(clip([.ball, .ball, .foul, .calledStrike, .out, .runUs, .runThem]).playsLabel,
                       "Ball · Ball · Foul · Called K · Out +2 more")
        XCTAssertNil(clip(nil).playsLabel)
        XCTAssertNil(clip([]).playsLabel)
    }

    func testTheMessageSaysWhatHappened() {
        XCTAssertEqual(ClipSendQueue.messageBody(gameName: "Reds vs. Hawks", clips: [clip([.hit, .runUs])]),
                       "Reds vs. Hawks: Inning 3 · #12 Juju (Hit · +1 Us)")
        XCTAssertEqual(ClipSendQueue.messageBody(gameName: nil, clips: [clip(nil)]), "Inning 3 · #12 Juju",
                       "a clip with no plays reads as before")
    }

    func testClipsQueuedBeforeLoadWithoutPlays() throws {
        let encoded = try JSONEncoder().encode(clip([.ball]))
        var object = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        object.removeValue(forKey: "plays")
        let old = try JSONDecoder().decode(QueuedClip.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.plays)
        XCTAssertEqual(try JSONDecoder().decode(QueuedClip.self, from: encoded).plays, [.ball])
    }
}
