//
//  ZoneFooterTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-09:
//  K1 the first switch to the opponent pitching asks once per game; after
//     OK the opponent's new pitchers get no pop-up; after Use a key they do;
//     our side always does.
//  R1 recent pitches (each with one short result word): only this pitcher's, the last 10 counted as strikes /
//     balls, the last five oldest first, and a lefty's pitch placed where
//     it was tapped.
//  C1 the game clock counts down through pause, resume, ± minutes, a set
//     start time and a new limit; Reset stops it.
//

import XCTest
@testable import PitchMark

final class ZoneFooterTests: XCTestCase {

    // MARK: K1

    func testTheOpponentIsAskedOnce() {
        XCTAssertTrue(TrackerKeyRules.asksOpponentKey(newSide: .away, mode: .coach, joinedTeamGame: false, answered: nil))
        XCTAssertFalse(TrackerKeyRules.asksOpponentKey(newSide: .away, mode: .coach, joinedTeamGame: false, answered: .noKey), "once per game")
        XCTAssertFalse(TrackerKeyRules.asksOpponentKey(newSide: .away, mode: .coach, joinedTeamGame: false, answered: .useKey))
        XCTAssertFalse(TrackerKeyRules.asksOpponentKey(newSide: .home, mode: .coach, joinedTeamGame: false, answered: nil), "our side")
        XCTAssertFalse(TrackerKeyRules.asksOpponentKey(newSide: .away, mode: .scout, joinedTeamGame: false, answered: nil), "Track Game")
        XCTAssertFalse(TrackerKeyRules.asksOpponentKey(newSide: .away, mode: .coach, joinedTeamGame: true, answered: nil), "a joined team's game")
    }

    func testOpponentPitchersAfterTheAnswer() {
        XCTAssertFalse(TrackerKeyRules.remindsNewPitcher(side: .away, opponentKey: .noKey))
        XCTAssertFalse(TrackerKeyRules.remindsNewPitcher(side: .away, opponentKey: nil), "the opponent prompt is up")
        XCTAssertTrue(TrackerKeyRules.remindsNewPitcher(side: .away, opponentKey: .useKey))
        XCTAssertTrue(TrackerKeyRules.remindsNewPitcher(side: .home, opponentKey: .noKey), "our side always")
        XCTAssertTrue(TrackerKeyRules.remindsNewPitcher(side: .home, opponentKey: nil))
    }

    // MARK: R1

    private func pitch(_ location: String, pitcher: String, minute: Double, side: BatterSide = .right,
                       isStrike: Bool) -> PitchEvent {
        PitchEvent(
            id: UUID().uuidString, timestamp: Date(timeIntervalSince1970: minute * 60), pitch: "4 Seam",
            location: location, codes: [], isStrike: isStrike, isBall: !isStrike, mode: .game, calledPitch: nil,
            batterSide: side, templateId: nil, strikeSwinging: false, wildPitch: false, passedBall: false,
            strikeLooking: false, outcome: nil, descriptor: nil, errorOnPlay: false,
            battedBallRegion: nil, battedBallType: nil, battedBallTapX: nil, battedBallTapY: nil,
            gameId: "g", opponentJersey: nil, opponentBatterId: nil, pitcherId: pitcher
        )
    }

    func testRecentPitchesAreThisPitchersAndCounted() {
        var events: [PitchEvent] = []
        for i in 0..<12 {
            let strike = i % 3 != 0   // balls at 0, 3, 6, 9
            events.append(pitch(strike ? "Strike Middle" : "Ball Up", pitcher: "p1", minute: Double(i), isStrike: strike))
        }
        events.append(pitch("Ball Up", pitcher: "p2", minute: 100, isStrike: false))
        let mine = RecentPitches.forPitcher(events.shuffled(), pitcherId: "p1")
        XCTAssertEqual(mine.count, 12, "only this pitcher's")
        XCTAssertEqual(mine.map(\.timestamp), mine.map(\.timestamp).sorted(), "oldest first")
        let tally = RecentPitches.tally(mine)
        XCTAssertEqual(tally.count, 10)
        XCTAssertEqual(tally.balls, 3, "pitches 2-11: balls at 3, 6, 9")
        XCTAssertEqual(tally.strikes, 7)
        let five = RecentPitches.lastFive(mine)
        XCTAssertEqual(five.map(\.timestamp), Array(mine.suffix(5)).map(\.timestamp))
        XCTAssertTrue(RecentPitches.forPitcher(events, pitcherId: nil).isEmpty)
    }

    func testEachPitchSitsWhereItWasTapped() {
        // The small zone is drawn like a righty's: Out on the left.
        XCTAssertEqual(RecentPitches.cell(location: "Strike Up & Out", batterSide: .right), .init(col: 1, row: 1))
        XCTAssertEqual(RecentPitches.cell(location: "Strike ↓ & In", batterSide: .right), .init(col: 3, row: 3))
        XCTAssertEqual(RecentPitches.cell(location: "Ball In", batterSide: .right), .init(col: 4, row: 2))
        XCTAssertEqual(RecentPitches.cell(location: "Ball ↓", batterSide: .right), .init(col: 2, row: 4))
        XCTAssertEqual(RecentPitches.cell(location: "Strike Middle", batterSide: .left), .init(col: 2, row: 2))
        // A lefty's In / Out are the other way round on the game screen.
        XCTAssertEqual(RecentPitches.cell(location: "Ball In", batterSide: .left), .init(col: 0, row: 2))
        XCTAssertEqual(RecentPitches.cell(location: "Strike Up & Out", batterSide: .left), .init(col: 3, row: 1))
        XCTAssertNil(RecentPitches.cell(location: "", batterSide: .right))
    }

    func testEachPitchGetsOneShortWord() {
        func e(_ outcome: String?, swinging: Bool = false, looking: Bool = false, strike: Bool = false,
               descriptor: String? = nil) -> PitchEvent {
            var p = pitch(strike ? "Strike Middle" : "Ball Up", pitcher: "p", minute: 0, isStrike: strike)
            p.outcome = outcome
            p.strikeSwinging = swinging
            p.strikeLooking = looking
            p.descriptor = descriptor
            return p
        }
        XCTAssertEqual(RecentPitches.resultText(e(nil)), "Ball")
        XCTAssertEqual(RecentPitches.resultText(e(nil, swinging: true, strike: true)), "Swinging")
        XCTAssertEqual(RecentPitches.resultText(e(nil, looking: true, strike: true)), "Looking")
        XCTAssertEqual(RecentPitches.resultText(e("Foul", strike: true)), "Foul")
        XCTAssertEqual(RecentPitches.resultText(e("2B", strike: true)), "2B")
        XCTAssertEqual(RecentPitches.resultText(e("Out", strike: true, descriptor: "Grounder")), "Out")
        XCTAssertEqual(RecentPitches.resultText(e("HBP")), "HBP")
        XCTAssertEqual(RecentPitches.resultText(e("Walk")), "Walk")
        XCTAssertEqual(RecentPitches.resultText(e("K", swinging: true, strike: true)), "K")
    }

    func testTimesHaveNoSecondsOrAMPM() {
        var parts = DateComponents(); parts.year = 2026; parts.month = 12; parts.day = 9
        parts.hour = 15; parts.minute = 6; parts.second = 41
        let date = Calendar.current.date(from: parts)!
        XCTAssertEqual(RecentPitches.timeText(date), "3:06")
    }

    // MARK: C1

    func testTheClockCountsDownAndMoves() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var clock = GameClock(limitSeconds: 90 * 60)
        XCTAssertNil(clock.remaining(at: t0), "not started")
        clock.start(now: t0)
        XCTAssertEqual(clock.remaining(at: t0.addingTimeInterval(600)), 80 * 60)
        clock.pause(now: t0.addingTimeInterval(600))
        XCTAssertEqual(clock.remaining(at: t0.addingTimeInterval(5000)), 80 * 60, "paused holds")
        clock.start(now: t0.addingTimeInterval(1200))
        XCTAssertEqual(clock.remaining(at: t0.addingTimeInterval(1800)), 70 * 60)
        clock.adjust(by: -5 * 60, now: t0.addingTimeInterval(1800))
        XCTAssertEqual(clock.remaining(at: t0.addingTimeInterval(1800)), 65 * 60)
        // The umpire says it started 30 minutes ago.
        let now = t0.addingTimeInterval(1800)
        clock.setStarted(at: now.addingTimeInterval(-30 * 60), now: now)
        XCTAssertEqual(clock.remaining(at: now)!, 60 * 60, accuracy: 0.001)
        XCTAssertEqual(clock.startedAt(now: now)!.timeIntervalSince1970, now.addingTimeInterval(-30 * 60).timeIntervalSince1970, accuracy: 0.001)
        // A longer limit keeps the start time.
        clock.setLimit(105 * 60, now: now)
        XCTAssertEqual(clock.remaining(at: now)!, 75 * 60, accuracy: 0.001)
        clock.reset()
        XCTAssertFalse(clock.isStarted)
    }

    func testClockText() {
        XCTAssertEqual(GameClock.text(72 * 60 + 5), "1:12:05")
        XCTAssertEqual(GameClock.text(48 * 60 + 30), "48:30")
        XCTAssertEqual(GameClock.text(-130), "+2:10", "time's up")
        XCTAssertEqual(GameClock.limitText(90 * 60), "1:30")
        XCTAssertEqual(GameClock.limitText(45 * 60), "45 min")
    }
}
