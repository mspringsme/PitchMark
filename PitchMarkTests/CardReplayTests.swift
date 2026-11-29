//
//  CardReplayTests.swift
//  PitchMarkTests
//
//  Approved 2026-11-28: Pitch Replay on the coach's cards - its own game's
//  pitches only, the batter's at-bats in that game, the inline play
//  matching the feed's, and nothing without the hook (the Display).
//

import SwiftUI
import XCTest
@testable import PitchMark

final class CardReplayTests: XCTestCase {
    private static var clock: TimeInterval = 3_000_000

    private func pitch(_ location: String, game: String? = "g1", batter: String = "7", mode: PitchMode = .game,
                       isBall: Bool = false, swinging: Bool = false, outcome: String? = nil,
                       field: (Double, Double)? = nil, balls: Int? = nil, strikes: Int? = nil) -> PitchEvent {
        Self.clock += 10
        var e = PitchEvent(
            id: UUID().uuidString, timestamp: Date(timeIntervalSince1970: Self.clock),
            pitch: "Rise", location: location, codes: [],
            isStrike: !isBall, isBall: isBall, mode: mode,
            calledPitch: nil,
            batterSide: .right, templateId: nil, strikeSwinging: swinging, wildPitch: false, passedBall: false,
            strikeLooking: false, outcome: outcome, descriptor: field == nil ? nil : "Line, Hit", errorOnPlay: false,
            battedBallRegion: field == nil ? nil : "Shallow Center", battedBallType: field == nil ? nil : "Field",
            battedBallTapX: field?.0, battedBallTapY: field?.1,
            gameId: game, opponentJersey: batter, opponentBatterId: nil, pitcherId: "p1"
        )
        e.atBatBalls = balls
        e.atBatStrikes = strikes
        return e
    }

    // (1) A card's pitch uses its own game's pitches only; a practice pitch
    // or one with no game gets no Pitch button.
    func testACardUsesItsOwnGameOnly() {
        let a = pitch("Ball In", isBall: true, balls: 1, strikes: 0)
        let other = pitch("Strike Up", game: "g2", balls: 0, strikes: 1)
        let b = pitch("Strike In", balls: 1, strikes: 1)
        let game = CardReplayRules.gamePitches(for: b, in: [b, other, a])
        XCTAssertEqual(game?.map(\.identity), [a.identity, b.identity], "g1 only, oldest first")
        XCTAssertTrue(CardReplayRules.canReplay(b, in: [a, b]))

        let practice = pitch("Strike In", mode: .scout)
        XCTAssertNil(CardReplayRules.gamePitches(for: practice, in: [practice]))
        XCTAssertFalse(CardReplayRules.canReplay(practice, in: [practice]))
        let loose = pitch("Strike In", game: nil)
        XCTAssertFalse(CardReplayRules.canReplay(loose, in: [loose]))
    }

    // (2) The sheet gets that batter's at-bats in that game - no other
    // batters, no other games - and opens on the at-bat holding the pitch.
    func testTheSheetGetsTheBattersAtBatsInThatGame() {
        let ab1a = pitch("Ball In", isBall: true, balls: 1, strikes: 0)
        let ab1b = pitch("Ball Up", isBall: true, outcome: "Walk", balls: 0, strikes: 0)
        let someoneElse = pitch("Strike Up", batter: "12", balls: 0, strikes: 1)
        let otherGame = pitch("Strike In", game: "g2", balls: 0, strikes: 1)
        let ab2a = pitch("Strike In", balls: 0, strikes: 1)
        let ab2b = pitch("Strike Up", swinging: true, balls: 0, strikes: 2)
        let all = [ab1a, ab1b, someoneElse, otherGame, ab2a, ab2b]

        let found = CardReplayRules.atBats(for: ab2b, in: all)
        XCTAssertEqual(found?.atBats.count, 2, "two at-bats for #7 in g1")
        XCTAssertEqual(found?.index, 1, "opens on the tapped pitch's at-bat")
        let ids = Set(found?.atBats.flatMap { $0.pitches.map(\.id) } ?? [])
        XCTAssertEqual(ids, Set([ab1a, ab1b, ab2a, ab2b].map(\.identity)))
        XCTAssertEqual(CardReplayRules.atBats(for: ab1a, in: all)?.index, 0)
    }

    // (3) Inline: a ball plays just the pitch, a hit the pitch then the
    // field - both what the feed builds for the same pitch.
    func testInlinePlaysWhatTheFeedPlays() {
        let ball = pitch("Ball In", isBall: true, balls: 1, strikes: 0)
        let hit = pitch("Strike Middle", outcome: "1B", field: (0.5, 0.36), balls: 0, strikes: 0)
        let all = [ball, hit]

        let ballParts = CardReplayRules.inline(for: ball, in: all)
        XCTAssertNotNil(ballParts.pitch)
        XCTAssertNil(ballParts.field, "a ball has no batted-ball animation")
        XCTAssertEqual(ballParts.pitch?.result, .ball)

        let hitParts = CardReplayRules.inline(for: hit, in: all)
        XCTAssertNotNil(hitParts.pitch)
        XCTAssertNotNil(hitParts.field, "a hit plays the field after the pitch")
        XCTAssertEqual(hitParts.pitch?.result, .inPlay)

        // The feed's own event for the same pitch.
        let facts = PitchReplayRules.feedFacts(gamePitches: all)
        let feed = GameFeedRules.event(from: hit, id: hit.identity, situation: .init(inning: 3),
                                       batterName: nil, showLastNames: false, replay: facts[hit.identity])
        XCTAssertEqual(hitParts.pitch, PitchReplayRules.replayPitch(from: feed))
        XCTAssertEqual(hitParts.field, PlayAnimationPlan.make(for: feed))
    }

    // (4) With no hook set - the Display's case - cards have no replay.
    func testNoHookMeansNoReplay() {
        XCTAssertNil(EnvironmentValues().pitchCardReplay)
    }
}
