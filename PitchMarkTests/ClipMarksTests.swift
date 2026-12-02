//
//  ClipMarksTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-01: tap marks while recording a game clip - the
//  recorder, the live count, each mark's result-sheet preset (runs never
//  become pitches), the review queue, and marks kept on the Moment.
//

import XCTest
import FirebaseFirestore
@testable import PitchMark

@MainActor
final class ClipMarksTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // (1) The recorder

    func testMarksOnlyWhileRecordingAtTheirTimeIntoTheClip() {
        let recorder = ClipMarkRecorder()
        XCTAssertNil(recorder.mark(.ball, at: t0), "not recording yet")
        recorder.start(at: t0)
        recorder.mark(.ball, at: t0.addingTimeInterval(3.4))
        recorder.mark(.foul, at: t0.addingTimeInterval(9))
        XCTAssertEqual(recorder.marks.map(\.kind), [.ball, .foul])
        XCTAssertEqual(recorder.marks[0].seconds, 3.4, accuracy: 0.001)
        XCTAssertEqual(recorder.marks[1].seconds, 9, accuracy: 0.001)
        recorder.stop()
        XCTAssertNil(recorder.mark(.out, at: t0.addingTimeInterval(12)), "stopped")
        XCTAssertEqual(recorder.marks.count, 2, "kept after stopping")
    }

    func testUndoRemovesTheLastAndARestartClearsThem() {
        let recorder = ClipMarkRecorder()
        recorder.start(at: t0)
        recorder.mark(.ball, at: t0.addingTimeInterval(1))
        recorder.mark(.hit, at: t0.addingTimeInterval(2))
        recorder.undo()
        XCTAssertEqual(recorder.marks.map(\.kind), [.ball])
        recorder.reset()   // Discard & Restart
        XCTAssertTrue(recorder.marks.isEmpty)
        XCTAssertFalse(recorder.isRecording)
        recorder.start(at: t0.addingTimeInterval(20))
        recorder.mark(.out, at: t0.addingTimeInterval(21))
        XCTAssertEqual(recorder.marks.first?.seconds, 1, "timed from the new take")
    }

    // (2) The live count

    func testTheLiveCountFromMarks() {
        func count(_ kinds: [ClipMarkKind], from base: AtBatCount = .start) -> String {
            let c = ClipMarkRules.count(after: kinds.map { ClipMark(kind: $0, seconds: 0) }, from: base)
            return "\(c.balls)-\(c.strikes)"
        }
        XCTAssertEqual(count([.ball, .calledStrike, .ball]), "2-1")
        XCTAssertEqual(count([.calledStrike, .swingingStrike, .foul, .foul]), "0-2", "a foul with two strikes stays two")
        XCTAssertEqual(count([.ball, .ball, .ball, .ball]), "0-0", "ball four ends it")
        XCTAssertEqual(count([.calledStrike, .calledStrike, .swingingStrike]), "0-0", "strike three ends it")
        XCTAssertEqual(count([.ball, .hit]), "0-0", "a hit ends it")
        XCTAssertEqual(count([.out, .ball]), "1-0", "the next batter")
        XCTAssertEqual(count([.runUs, .runThem]), "0-0", "runs don't touch the count")
        XCTAssertEqual(count([.ball], from: AtBatCount(balls: 2, strikes: 1)), "3-1", "starts where the batter is")
        let recorder = ClipMarkRecorder()
        recorder.setBaseCount(AtBatCount(balls: 1, strikes: 2))
        recorder.start(at: t0)
        recorder.mark(.foul, at: t0)
        XCTAssertEqual(recorder.liveCount, AtBatCount(balls: 1, strikes: 2))
    }

    // (3) Presets

    func testEachMarksPresetAndRunsNeverBecomePitches() {
        typealias P = ClipMarkRules.Preset
        XCTAssertEqual(ClipMarkRules.preset(for: .ball), P(isBall: true))
        XCTAssertEqual(ClipMarkRules.preset(for: .calledStrike), P(isStrikeLooking: true))
        XCTAssertEqual(ClipMarkRules.preset(for: .swingingStrike), P(isStrikeSwinging: true))
        XCTAssertEqual(ClipMarkRules.preset(for: .foul), P(isFoul: true))
        XCTAssertEqual(ClipMarkRules.preset(for: .hit), P(isHit: true))
        XCTAssertEqual(ClipMarkRules.preset(for: .out), P(outcome: "Out"))
        XCTAssertEqual(ClipMarkRules.preset(for: .hbp), P(isHitBatter: true))
        XCTAssertEqual(ClipMarkRules.preset(for: .error), P(isError: true))
        XCTAssertNil(ClipMarkRules.preset(for: .runUs))
        XCTAssertNil(ClipMarkRules.preset(for: .runThem))
        XCTAssertEqual(ClipMarkKind.allCases.filter(\.isRun), [.runUs, .runThem])
        XCTAssertTrue(ClipMarkKind.allCases.filter(\.isPitch).allSatisfy { ClipMarkRules.preset(for: $0) != nil })
    }

    // (4) The review queue

    func testTheReviewQueueWalksInOrderWithSkipAndStop() {
        var queue = ClipMarkReviewQueue(momentId: "m", marks: [
            ClipMark(kind: .out, seconds: 9), ClipMark(kind: .ball, seconds: 2), ClipMark(kind: .runUs, seconds: 12)
        ])
        XCTAssertEqual(queue.current?.kind, .ball, "in clip order")
        XCTAssertEqual(queue.positionLabel, "1 of 3")
        queue.done()
        XCTAssertEqual(queue.current?.kind, .out)
        queue.skip()
        XCTAssertEqual(queue.current?.kind, .runUs)
        queue.done()
        XCTAssertTrue(queue.isDone)
        XCTAssertEqual(queue.saved, 2)
        XCTAssertEqual(queue.skipped, 1)
        var stopped = ClipMarkReviewQueue(momentId: "m", marks: [ClipMark(kind: .ball, seconds: 1)])
        stopped.stop()
        XCTAssertNil(stopped.current)
    }

    func testTheCenterEndsTheReviewWhenTheMarksRunOut() {
        let center = ClipMarkReviewCenter()
        center.begin(momentId: "m", marks: [], videoURL: nil)
        XCTAssertFalse(center.isReviewing, "no marks, no review")
        center.begin(momentId: "m", marks: [ClipMark(kind: .ball, seconds: 1), ClipMark(kind: .runThem, seconds: 2)], videoURL: nil)
        XCTAssertEqual(center.current?.kind, .ball)
        center.done()
        XCTAssertEqual(center.current?.kind, .runThem)
        center.skip()
        XCTAssertFalse(center.isReviewing)
        XCTAssertNil(center.queue)
        center.begin(momentId: "m", marks: [ClipMark(kind: .ball, seconds: 1)], videoURL: nil)
        center.stop()
        XCTAssertNil(center.queue)
    }

    // (5) Marks on the Moment

    func testMarksSurviveSaveAndLoadAndOlderMomentsLoadWithout() throws {
        var moment = Moment(createdAt: t0, durationSeconds: 20, photoCount: 0)
        moment.clipMarks = [ClipMark(id: "a", kind: .swingingStrike, seconds: 4.5), ClipMark(id: "b", kind: .runUs, seconds: 11)]
        var data = try Firestore.Encoder().encode(moment)
        let ref = Firestore.firestore().document("users/u/moments/m")
        let loaded = try Firestore.Decoder().decode(Moment.self, from: data, in: ref)
        XCTAssertEqual(loaded.clipMarks, moment.clipMarks)
        data.removeValue(forKey: "clipMarks")
        XCTAssertNil(try Firestore.Decoder().decode(Moment.self, from: data, in: ref).clipMarks)
        XCTAssertEqual(ClipMarkRules.timeLabel(64.9), "1:04")
    }
}
