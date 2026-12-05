//
//  PlaysAndClipsTests.swift
//  PitchMarkTests
//
//  The summary's Plays & Clips and standout clips (2026-12-04, approved).
//

import XCTest
@testable import PitchMark

@MainActor
final class PlaysAndClipsTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 3_000_000)

    private func play(_ id: String, at seconds: Double) -> GameSummary.KeyPlay {
        GameSummary.KeyPlay(id: id, inning: 1, weBatted: true, kind: .double, sentence: id, isMine: false,
                            at: t0.addingTimeInterval(seconds))
    }

    private func clip(_ id: String, savedAt seconds: Double, length: Double, linkedTo pitchId: String? = nil) -> Moment {
        var m = Moment(createdAt: t0.addingTimeInterval(seconds), durationSeconds: length, photoCount: 0)
        m.id = id
        if let pitchId { m.clipMarks = [ClipMark(id: "m-\(id)", kind: .hit, seconds: 4, pitchId: pitchId)] }
        return m
    }

    // 5
    func testPlaysAndClipsInTheOrderTheyHappened() {
        let plays = [play("p1", at: 100), play("p2", at: 400)]
        let clips = [clip("linked", savedAt: 130, length: 30, linkedTo: "p1"),
                     clip("loose", savedAt: 300, length: 60)]   // filmed from 240
        let items = PlaysAndClips.timeline(plays: plays, clips: clips)
        XCTAssertEqual(items.map(\.id), ["play-p1", "clip-loose", "play-p2"])
        if case .play(_, let target) = items[0] {
            XCTAssertEqual(target?.momentId, "linked", "the linked clip rides its play")
            XCTAssertEqual(target?.seconds, 4)
        } else { XCTFail() }
        XCTAssertFalse(items.contains { $0.id == "clip-linked" }, "and isn't listed again")
        XCTAssertEqual(PlaysAndClips.start(of: clips[1]), t0.addingTimeInterval(240), "a clip sits at its filming start")
    }

    // 6
    func testAStandoutFindsTheirPlaysClip() {
        var hit = Fixture.pitch(isStrike: true, outcome: "2B", balls: 0, strikes: 0, hitterId: "h-maya")
        hit.id = "p1"
        hit.pitcherId = "p-storm"
        var k = Fixture.pitch(isStrike: true, strikeSwinging: true, outcome: "K", balls: 0, strikes: 0, hitterId: "h-opp")
        k.id = "p2"
        k.pitcherId = "p-juju"
        let plays = [play("p1", at: 10), play("p2", at: 20)]
        let clips = [clip("c1", savedAt: 30, length: 20, linkedTo: "p1"), clip("c2", savedAt: 40, length: 20, linkedTo: "p2")]
        XCTAssertEqual(PlaysAndClips.standoutClip(playerId: "h-maya", isPitcher: false, plays: plays,
                                                  pitches: [hit, k], clips: clips)?.momentId, "c1", "as the batter")
        XCTAssertEqual(PlaysAndClips.standoutClip(playerId: "p-juju", isPitcher: true, plays: plays,
                                                  pitches: [hit, k], clips: clips)?.momentId, "c2", "as the pitcher")
        XCTAssertNil(PlaysAndClips.standoutClip(playerId: "h-zoe", isPitcher: false, plays: plays,
                                                pitches: [hit, k], clips: clips), "no play, no button")
        XCTAssertNil(PlaysAndClips.standoutClip(playerId: "h-maya", isPitcher: false, plays: plays,
                                                pitches: [hit, k], clips: []), "no clip, no button")
    }
}
