//
//  PitchEventDecodeTests.swift
//  PitchMarkTests
//
//  2026-11-29 (stats approved): a pitch as saved today reads back whole -
//  through Firestore's own encoder/decoder, never the legacy fallback,
//  which drops the stored count and with it bare walks and strikeouts.
//

import FirebaseFirestore
import XCTest
@testable import PitchMark

final class PitchEventDecodeTests: XCTestCase {
    private func walk() -> PitchEvent {
        var e = Fixture.pitch(id: "w1", isBall: true, outcome: "Walk", jersey: "1", hitterId: "h-maci")
        e.applyCount(.start, terminal: .walk, before: AtBatCount(balls: 3, strikes: 0))
        e.fieldingTeamId = "hawks"
        e.trackingMode = .coach
        e.calledPitch = PitchCall(pitch: "Catcher", location: "Ball In", isStrike: false, codes: [])
        e.basesBefore = BaseOccupancy()
        e.defense = []
        return e
    }

    func testATodaysWalkDecodesWithItsCount() throws {
        let data = try Firestore.Encoder().encode(walk())
        let ref = Firestore.firestore().document("users/u/games/g/pitchEvents/w1")
        let decoded = try Firestore.Decoder().decode(PitchEvent.self, from: data, in: ref)
        XCTAssertEqual(decoded.outcome, "Walk")
        XCTAssertEqual(decoded.atBatBalls, 0)
        XCTAssertEqual(decoded.atBatStrikes, 0)
        XCTAssertEqual(decoded.countBeforeBalls, 3)
        XCTAssertEqual(decoded.atBatEnd, .walk)
    }

    func testTheLegacyFallbackStillFindsALabelledWalk() throws {
        var data = try Firestore.Encoder().encode(walk())
        data["timestamp"] = Timestamp(date: Date())
        let legacy = try XCTUnwrap(PitchEvent(legacyData: data, documentId: "w1"))
        XCTAssertEqual(legacy.atBatEnd, .walk, "the label alone is enough")
    }
}
