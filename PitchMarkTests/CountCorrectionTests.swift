//
//  CountCorrectionTests.swift
//  PitchMarkTests
//
//  Approved 2026-11-28: the review sheet's frame settles (the hang), a hand
//  change to the count on the tracker reaches the next pitch and the feed
//  replay, and a Catcher call no longer asks for an estimate.
//

import XCTest
@testable import PitchMark

final class CountCorrectionTests: XCTestCase {
    private static var clock: TimeInterval = 2_000_000

    private func pitch(_ location: String, isBall: Bool = false, swinging: Bool = false,
                       balls: Int?, strikes: Int?, before: AtBatCount? = nil) -> PitchEvent {
        Self.clock += 10
        var e = PitchEvent(
            id: UUID().uuidString, timestamp: Date(timeIntervalSince1970: Self.clock),
            pitch: "Rise", location: location, codes: [],
            isStrike: !isBall, isBall: isBall, mode: .game,
            calledPitch: nil,
            batterSide: .right, templateId: nil, strikeSwinging: swinging, wildPitch: false, passedBall: false,
            strikeLooking: false, outcome: nil, descriptor: nil, errorOnPlay: false,
            battedBallRegion: nil, battedBallType: nil, battedBallTapX: nil, battedBallTapY: nil,
            gameId: "g1", opponentJersey: "12", opponentBatterId: nil, pitcherId: "p1"
        )
        e.atBatBalls = balls
        e.atBatStrikes = strikes
        e.countBeforeBalls = before?.balls
        e.countBeforeStrikes = before?.strikes
        return e
    }

    // (1) The review sheet's frame is whole points, so a presentation in
    // progress (fractional frames) can't keep re-laying it out.
    func testTheReviewSheetFrameSettlesToWholePoints() {
        let midSlide = CGRect(x: 0.33, y: 86.5, width: 402.4, height: 787.67)
        let settled = ReviewSaveLayout.settled(midSlide)
        XCTAssertEqual(settled, CGRect(x: 0, y: 87, width: 402, height: 788))
        XCTAssertEqual(ReviewSaveLayout.settled(settled), settled, "settling twice changes nothing")
        XCTAssertEqual(ReviewSaveLayout.settled(CGRect(x: 0.2, y: 86.6, width: 402.4, height: 787.6)), settled,
                       "nearby fractional frames land on the same value")
    }

    // (2) A hand change since the batter's last saved pitch wins over that
    // pitch's stored count; once a newer pitch is saved, or for another
    // batter, it no longer applies.
    func testAHandCorrectionWinsUntilTheNextPitchIsSaved() {
        let last = pitch("Strike In", balls: 3, strikes: 2)
        let events = [last]
        let latest = CountCorrection.latestPitch(batterId: nil, jersey: "12", in: events)
        XCTAssertEqual(latest?.timestamp, last.timestamp)
        let fix = CountCorrection(batterKey: "12", afterPitchAt: latest?.timestamp,
                                  count: AtBatCount(balls: 3, strikes: 1))

        let applied = fix.applies(batterKey: "12", latestPitchAt: last.timestamp)
        XCTAssertEqual(applied, AtBatCount(balls: 3, strikes: 1))
        XCTAssertEqual(CountDraft.seed(handCorrection: applied, lastSavedPitchCount: (3, 2),
                                       liveCount: (3, 1), rememberedCount: (3, 2)),
                       AtBatCount(balls: 3, strikes: 1))

        let newer = pitch("Ball In", isBall: true, balls: 0, strikes: 0)
        let after = CountCorrection.latestPitch(batterId: nil, jersey: "12", in: events + [newer])
        XCTAssertNil(fix.applies(batterKey: "12", latestPitchAt: after?.timestamp), "a newer pitch replaces it")
        XCTAssertNil(fix.applies(batterKey: "7", latestPitchAt: last.timestamp), "another batter")
        XCTAssertNil(fix.applies(batterKey: nil, latestPitchAt: last.timestamp))

        // Editing a saved pitch still starts from that pitch's own count.
        XCTAssertEqual(CountDraft.seed(editedPitchSeed: AtBatCount(balls: 1, strikes: 1), handCorrection: applied,
                                       lastSavedPitchCount: (3, 2), liveCount: nil, rememberedCount: nil),
                       AtBatCount(balls: 1, strikes: 1))
    }

    // (3) With no hand change, a partner's stale live count still loses to
    // the saved pitch ("Ball 1 instead of Ball 4").
    func testAStaleLiveCountStillLosesToTheSavedPitch() {
        XCTAssertEqual(CountDraft.seed(handCorrection: nil, lastSavedPitchCount: (3, 1),
                                       liveCount: (0, 0), rememberedCount: nil),
                       AtBatCount(balls: 3, strikes: 1))
    }

    // (4) The feed replay starts the next pitch from the corrected count -
    // a strike (3-1 -> 3-2) and a ball that walks (3-1 -> walk).
    func testTheFeedReplaysFromTheCorrectedCount() {
        var e = pitch("Strike In", balls: nil, strikes: nil)
        e.applyCount(AtBatCount(balls: 3, strikes: 2), terminal: nil, before: AtBatCount(balls: 3, strikes: 1))
        XCTAssertEqual(e.storedCountBefore, AtBatCount(balls: 3, strikes: 1), "applyCount stamps count-before")
        e.applyCount(AtBatCount(balls: 3, strikes: 2), terminal: nil)
        XCTAssertEqual(e.storedCountBefore, AtBatCount(balls: 3, strikes: 1), "no before given leaves it")

        let at32 = pitch("Strike Up", swinging: false, balls: 3, strikes: 2, before: AtBatCount(balls: 3, strikes: 1))
        // The coach takes a strike back (3-2 -> 3-1); the next pitch is a strike.
        let strike = pitch("Strike In", balls: 3, strikes: 2, before: AtBatCount(balls: 3, strikes: 1))
        let strikeFacts = PitchReplayRules.feedFacts(gamePitches: [at32, strike])
        XCTAssertEqual(strikeFacts[strike.id!]?.balls, 3)
        XCTAssertEqual(strikeFacts[strike.id!]?.strikes, 1)

        // ... or a ball, which walks: still thrown at 3-1, not 3-2.
        let walk = pitch("Ball In", isBall: true, balls: 0, strikes: 0, before: AtBatCount(balls: 3, strikes: 1))
        let walkFacts = PitchReplayRules.feedFacts(gamePitches: [at32, walk])
        XCTAssertEqual(walkFacts[walk.id!]?.balls, 3)
        XCTAssertEqual(walkFacts[walk.id!]?.strikes, 1)

        // A pitch saved before count-before existed still counts from the previous pitch.
        let old = pitch("Ball In", isBall: true, balls: 3, strikes: 2)
        XCTAssertEqual(PitchReplayRules.feedFacts(gamePitches: [at32, old])[old.id!]?.strikes, 2)
    }

    // (5) A Catcher call never asks where the catcher meant it to go; its
    // one tap is where the pitch went. Track Game still estimates.
    func testACatcherCallHasNoEstimate() {
        XCTAssertFalse(PitchEntryFlow.showsEstimate(mode: .coach))
        XCTAssertTrue(PitchEntryFlow.showsEstimate(mode: .scout))
    }
}
