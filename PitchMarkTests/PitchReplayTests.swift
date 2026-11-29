//
//  PitchReplayTests.swift
//  PitchMarkTests
//
//  Pitch Replay (2026-11-27), approved list:
//  - every saved location label lands on one of the 17 spots
//  - every pitch animates: 17 spots x 7 results x both hands x both sports
//  - the bat's sweet spot meets the ball center at contact (foul, in play,
//    bunt, foul bunt), both hands - broken on purpose to prove it
//  - a miss passes over middle/low pitches, under high ones
//  - the result comes from the record, never the location
//  - at-bats split on a terminal pitch, a ball in play, or another batter
//  - the count before uses the stored counts; two strikes = before the pitch
//  - the summary's raw counts exclude bunts
//  - real timings 171 / 686 / 857 / 286 ms
//  - HIGH RISK: a feed event with replay facts still carries only allowed
//    keys and nothing of the call, codes, key or estimate - broken on
//    purpose to prove it
//  - scorer -> feed -> follower round trip
//

import XCTest
import FirebaseFirestore
@testable import PitchMark

final class PitchReplayTests: XCTestCase {

    private static var clock: TimeInterval = 1_800_000_000

    private func pitch(_ location: String, id: String? = nil, side: BatterSide = .right, batter: String? = "12",
                       isBall: Bool = false, swinging: Bool = false, looking: Bool = false,
                       outcome: String? = nil, descriptor: String? = nil, battedType: String? = nil,
                       balls: Int? = nil, strikes: Int? = nil, at: TimeInterval? = nil) -> PitchEvent {
        Self.clock += 10
        var e = PitchEvent(
            id: id ?? UUID().uuidString, timestamp: Date(timeIntervalSince1970: at ?? Self.clock),
            pitch: "Rise", location: location, codes: ["4", "1", "2"],
            isStrike: !isBall, isBall: isBall, mode: .game,
            calledPitch: PitchCall(pitch: "Curve", location: "Ball In", isStrike: false, codes: ["412"]),
            batterSide: side, templateId: "key-1", strikeSwinging: swinging, wildPitch: false, passedBall: false,
            strikeLooking: looking, outcome: outcome, descriptor: descriptor, errorOnPlay: false,
            battedBallRegion: nil, battedBallType: battedType, battedBallTapX: nil, battedBallTapY: nil,
            gameId: "g1", opponentJersey: batter, opponentBatterId: nil, pitcherId: "p1"
        )
        e.atBatBalls = balls
        e.atBatStrikes = strikes
        e.catcherEstimate = PitchCall(pitch: "Drop", location: "Strike Middle", isStrike: true, codes: [])
        return e
    }

    // MARK: Locations

    func testEveryZoneLabelLandsOnItsSpot() {
        let expected: [String: String] = [
            "Strike Up & Out": "suo", "Strike Up": "su", "Strike Up & In": "sui",
            "Strike Out": "so", "Strike Middle": "sm", "Strike In": "si",
            "Strike ↓ & Out": "sdo", "Strike ↓": "sd", "Strike ↓ & In": "sdi",
            "Ball Up & Out": "buo", "Ball Up": "bu", "Ball Up & In": "bui",
            "Ball Out": "bo", "Ball In": "bi",
            "Ball ↓ & Out": "bdo", "Ball ↓": "bd", "Ball ↓ & In": "bdi",
        ]
        for (label, id) in expected {
            let parsed = ReplayLocation.parse(label)
            XCTAssertEqual(parsed.location.id, id, label)
            XCTAssertTrue(parsed.exact, label)
        }
        // The tracker's own labels for both batters cover all 17 spots.
        for side in [BatterSide.right, .left] {
            let set = BatterLabelSet(side: side)
            let ids = Set((set.strikeFull + set.ballFull).map { ReplayLocation.parse($0).location.id })
            XCTAssertEqual(ids.count, 17, "\(side)")
        }
        XCTAssertEqual(ReplayLocation.all.count, 17)
        XCTAssertEqual(ReplayLocation.all.filter { $0.zone == .strike }.count, 9)
    }

    func testOlderLabelsStillLandSomewhere() {
        XCTAssertEqual(ReplayLocation.parse("Strike High").location.id, "su")
        XCTAssertEqual(ReplayLocation.parse("Ball Low").location.id, "bd")
        // A bare label is the strike zone, as the result sheet reads it.
        XCTAssertEqual(ReplayLocation.parse("Up & In").location.id, "sui")
        XCTAssertEqual(ReplayLocation.parse("Middle").location.id, "sm")
        for odd in ["", "Ball", "Strike", "Ball Middle", "???", "Catcher"] {
            XCTAssertNotNil(ReplayLocation.with(id: ReplayLocation.parse(odd).location.id), odd)
            XCTAssertFalse(ReplayLocation.parse(odd).exact, odd)
        }
    }

    func testOutsideIsNeverCalledOut() {
        for loc in ReplayLocation.all {
            let words = loc.name.lowercased().split(whereSeparator: { !$0.isLetter })
            XCTAssertFalse(words.contains("out"), loc.name)
        }
    }

    func testALeftHandedBatterMirrorsTheSpots() {
        let si = ReplayLocation.with(id: "si")!
        XCTAssertEqual(si.screenX(batterOnRight: true), 733)
        XCTAssertEqual(si.screenX(batterOnRight: false), 1024 - 733)
    }

    // MARK: Every pitch animates

    func testEveryPitchAnimates() {
        let T = PitchReplayTiming.contact
        for loc in ReplayLocation.all {
            for result in ReplayResult.allCases {
                for right in [true, false] {
                    for sport in ReplaySport.allCases {
                        let name = "\(loc.id) \(result) \(right) \(sport)"
                        // The ball always reaches the recorded spot first.
                        let atZone = PitchReplayMotion.ballState(result, loc, T, sport: sport)
                        let screen = PitchReplayMotion.ballScreen(atZone, batterOnRight: right)
                        XCTAssertEqual(screen.x, loc.screenX(batterOnRight: right), accuracy: 1e-6, name)
                        XCTAssertEqual(screen.y, loc.imageY, accuracy: 1e-6, name)
                        XCTAssertEqual(atZone.radius, sport.ballRadius, accuracy: 1e-6, name)
                        // Big at release, true size at the zone.
                        let release = PitchReplayMotion.ballState(result, loc, 1, sport: sport)
                        XCTAssertGreaterThan(release.radius, atZone.radius * 3, name)
                        var batSeen = false
                        for t in stride(from: 0.0, through: PitchReplayTiming.end, by: 10) {
                            let b = PitchReplayMotion.ballState(result, loc, t, sport: sport)
                            XCTAssertTrue(b.x.isFinite && b.y.isFinite && b.radius > 0, name)
                            if PitchReplayMotion.batAlpha(result, t) > 0 {
                                batSeen = true
                                let pose = PitchReplayMotion.batPose(result, loc, t)
                                let tip = PitchReplayMotion.project(pose, 1, batterOnRight: right)
                                XCTAssertTrue(tip.x.isFinite && tip.k > 0, name)
                            }
                        }
                        XCTAssertEqual(batSeen, result.showsBat, name)
                    }
                }
            }
        }
    }

    func testBallsStayAndContactLeaves() {
        let loc = ReplayLocation.with(id: "sm")!
        let end = PitchReplayTiming.end
        for result in [ReplayResult.ball, .calledStrike, .swingMiss] {
            let b = PitchReplayMotion.ballState(result, loc, end, sport: .baseball)
            XCTAssertEqual(b.x, loc.motionX); XCTAssertEqual(b.y, loc.imageY)
        }
        let atZone = PitchReplayMotion.ballState(.foul, loc, PitchReplayTiming.contact + 400, sport: .baseball)
        XCTAssertLessThan(atZone.radius, ReplaySport.baseball.ballRadius, "a foul goes away, shrinking")
        let inPlay = PitchReplayMotion.ballState(.inPlay, loc, PitchReplayTiming.contact + 400, sport: .baseball)
        XCTAssertGreaterThan(inPlay.radius, ReplaySport.baseball.ballRadius, "in play comes back, growing")
        let bunt = PitchReplayMotion.ballState(.bunt, loc, PitchReplayTiming.contact + 300, sport: .baseball)
        XCTAssertGreaterThan(bunt.y, loc.imageY, "a bunt drops")
    }

    func testSoftballIsBiggerWithASlimmerBarrel() {
        XCTAssertGreaterThan(ReplaySport.softball.ballRadius, ReplaySport.baseball.ballRadius)
        XCTAssertLessThan(ReplaySport.softball.barrel, ReplaySport.baseball.barrel)
        XCTAssertEqual(PitchReplayScale.batLength, 33 * 640 / 17 * 1.2, accuracy: 1e-9)
    }

    // MARK: Contact

    func testTheSweetSpotMeetsTheBallAtContact() {
        let T = PitchReplayTiming.contact
        for loc in ReplayLocation.all {
            for result in ReplayResult.allCases where result.makesContact {
                for right in [true, false] {
                    let pose = PitchReplayMotion.batPose(result, loc, T)
                    let sweet = PitchReplayMotion.project(pose, PitchReplayScale.sweetSpot, batterOnRight: right)
                    let ball = PitchReplayMotion.ballScreen(PitchReplayMotion.ballState(result, loc, T, sport: .softball),
                                                            batterOnRight: right)
                    XCTAssertEqual(sweet.x, ball.x, accuracy: 0.01, "\(loc.id) \(result) \(right)")
                    XCTAssertEqual(sweet.y, ball.y, accuracy: 0.01, "\(loc.id) \(result) \(right)")
                    XCTAssertEqual(sweet.k, 1, accuracy: 1e-9, "at the zone's depth")
                    XCTAssertGreaterThan(PitchReplayMotion.batAlpha(result, T), 0.99)
                }
            }
        }
    }

    func testAMissPassesOverLowAndUnderHigh() {
        let T = PitchReplayTiming.contact
        for loc in ReplayLocation.all {
            let pose = PitchReplayMotion.batPose(.swingMiss, loc, T)
            let sweet = PitchReplayMotion.project(pose, PitchReplayScale.sweetSpot, batterOnRight: true)
            if loc.imageY < 600 {
                XCTAssertGreaterThan(sweet.y, loc.imageY + 100, "under a high pitch: \(loc.id)")
            } else {
                XCTAssertLessThan(sweet.y, loc.imageY - 100, "over a middle or low pitch: \(loc.id)")
            }
        }
    }

    func testTheBatOnlyShowsForASwingOrBunt() {
        for t in stride(from: 0.0, through: PitchReplayTiming.end, by: 5) {
            XCTAssertEqual(PitchReplayMotion.batAlpha(.ball, t), 0)
            XCTAssertEqual(PitchReplayMotion.batAlpha(.calledStrike, t), 0)
        }
        XCTAssertEqual(PitchReplayMotion.batAlpha(.foul, 0), 0, "no resting stance")
        XCTAssertEqual(PitchReplayMotion.batAlpha(.foul, PitchReplayTiming.end), 0)
    }

    // MARK: Results

    func testTheResultComesFromTheRecord() {
        XCTAssertEqual(ReplayPitch.result(for: pitch("Ball ↓ & Out", swinging: true)), .swingMiss)
        XCTAssertEqual(ReplayPitch.result(for: pitch("Strike Middle", isBall: true)), .ball)
        XCTAssertEqual(ReplayPitch.result(for: pitch("Ball Up", outcome: "Foul")), .foul)
        XCTAssertEqual(ReplayPitch.result(for: pitch("Strike Middle", looking: true)), .calledStrike)
        XCTAssertEqual(ReplayPitch.result(for: pitch("Ball In", isBall: true, outcome: "HBP")), .ball)
        XCTAssertEqual(ReplayPitch.result(for: pitch("Strike Middle", outcome: "Foul", descriptor: "Bunt")), .foulBunt)
        XCTAssertEqual(ReplayPitch.result(for: pitch("Strike Middle", outcome: "Out", descriptor: "Bunt")), .bunt)
        XCTAssertEqual(ReplayPitch.result(for: pitch("Strike Up", outcome: "Out", battedType: "Foul")), .foul)
        XCTAssertEqual(ReplayPitch.result(for: pitch("Strike Up", outcome: "1B", descriptor: "Line, Hit")), .inPlay)
        XCTAssertEqual(ReplayPitch.result(for: pitch("Ball ↓", swinging: true, outcome: "K")), .swingMiss)
        XCTAssertEqual(ReplayPitch.result(for: pitch("Strike Up")), .calledStrike)
        XCTAssertEqual(ReplayPitch(event: pitch("Strike Up")).resultText, "Strike")
        XCTAssertEqual(ReplayPitch(event: pitch("Ball In", isBall: true, outcome: "HBP")).resultText, "Hit by pitch")
    }

    // MARK: At-bats and counts

    func testAtBatsSplitOnEndsAndOtherBatters() {
        let a1 = pitch("Ball ↓", isBall: true, balls: 1, strikes: 0)
        let a2 = pitch("Strike Up", swinging: true, outcome: "K", balls: 0, strikes: 0) // ends (K)
        let b1 = pitch("Strike Middle", looking: true, balls: 0, strikes: 1)
        let b2 = pitch("Strike In", outcome: "1B", descriptor: "Line, Hit")           // ends (in play)
        let c1 = pitch("Strike Middle", isBall: false, looking: true, balls: 0, strikes: 1)
        let other = pitch("Strike Middle", batter: "7", looking: true)                  // someone else bats
        let d1 = pitch("Ball Up", isBall: true, balls: 1, strikes: 0)
        let mine = [a1, a2, b1, b2, c1, d1]
        let atBats = PitchReplayRules.atBats(batterPitches: mine, gamePitches: mine + [other])
        XCTAssertEqual(atBats.map { $0.pitches.count }, [2, 2, 1, 1])
        XCTAssertEqual(atBats[0].pitches.last?.afterText, "Strikeout swinging")
        XCTAssertEqual(atBats[1].pitches.last?.afterText, "Single")
        XCTAssertEqual(atBats[3].pitches[0].countBefore, .start, "a new at-bat starts 0-0")
    }

    func testTheCountBeforeUsesStoredCounts() {
        // The coach fixed the count to 1-2 on the second pitch.
        let p1 = pitch("Ball ↓", isBall: true, balls: 1, strikes: 0)
        let p2 = pitch("Strike Up", looking: true, balls: 1, strikes: 2)
        let p3 = pitch("Strike In", outcome: "Foul", balls: 1, strikes: 2)
        let p4 = pitch("Ball Up", isBall: true) // no stored count: counted by the rules
        let p5 = pitch("Strike Middle", looking: true)
        let ab = PitchReplayRules.atBats(batterPitches: [p1, p2, p3, p4, p5], gamePitches: [])[0]
        XCTAssertEqual(ab.pitches.map { $0.countBefore.displayText }, ["0-0", "1-0", "1-2", "1-2", "2-2"])
        XCTAssertEqual(ab.pitches.map(\.afterText), ["1-0", "1-2", "1-2", "2-2", "Strikeout looking"])
        XCTAssertEqual(ab.pitches.map { ReplayFilter.twoStrikes.passes($0) }, [false, false, true, true, true],
                       "two strikes BEFORE the pitch")
    }

    func testFilters() {
        let mk = { (r: ReplayResult) in
            ReplayPitch(id: r.rawValue, location: ReplayLocation.with(id: "sm")!, result: r, resultText: r.label, batterOnRight: true)
        }
        XCTAssertEqual(ReplayResult.allCases.filter { ReplayFilter.contact.passes(mk($0)) }, [.foul, .inPlay, .bunt, .foulBunt])
        XCTAssertEqual(ReplayResult.allCases.filter { ReplayFilter.swingsAndMisses.passes(mk($0)) }, [.swingMiss])
        XCTAssertTrue(ReplayResult.allCases.allSatisfy { ReplayFilter.all.passes(mk($0)) })
    }

    func testTheSummaryCountsSwingsWithoutBunts() {
        // The prototype's sample at-bat, plus a foul bunt.
        let events = [
            pitch("Ball ↓ & Out", isBall: true, balls: 1, strikes: 0),
            pitch("Strike Up & Out", looking: true, balls: 1, strikes: 1),
            pitch("Strike In", outcome: "Foul", balls: 1, strikes: 2),
            pitch("Strike Middle", outcome: "Foul", descriptor: "Bunt", balls: 1, strikes: 2),
            pitch("Ball Up", isBall: true, balls: 2, strikes: 2),
            pitch("Strike ↓", outcome: "Foul", balls: 2, strikes: 2),
            pitch("Ball ↓ & Out", swinging: true, outcome: "K", balls: 0, strikes: 0),
        ]
        let ab = PitchReplayRules.atBats(batterPitches: events, gamePitches: events)[0]
        XCTAssertEqual(ab.summary, "7 pitches · 1 miss on 3 swings (bunts excluded) · Strikeout swinging")
    }

    // MARK: Timing

    func testRealTimings() {
        XCTAssertEqual(PitchReplayTiming.realSeconds(PitchReplayTiming.contact), 0.171, accuracy: 0.001)
        XCTAssertEqual(PitchReplayTiming.realSeconds(PitchReplayTiming.glow), 0.686, accuracy: 0.001)
        XCTAssertEqual(PitchReplayTiming.realSeconds(PitchReplayTiming.end), 0.857, accuracy: 0.001)
        XCTAssertEqual(PitchReplayTiming.realSeconds(PitchReplayTiming.gap), 0.286, accuracy: 0.001)
        XCTAssertEqual(PitchReplayTiming.glowStrength(at: PitchReplayTiming.contact), 0)
        XCTAssertGreaterThan(PitchReplayTiming.glowStrength(at: PitchReplayTiming.contact + 400), 0.9)
        XCTAssertEqual(PitchReplayTiming.glowStrength(at: PitchReplayTiming.end), 0)
    }

    // MARK: Feed (HIGH RISK)

    private func feedEvents(_ pitches: [PitchEvent]) -> [GameFeedEvent] {
        let facts = PitchReplayRules.feedFacts(gamePitches: pitches)
        return pitches.map { p in
            GameFeedRules.event(from: p, id: p.id!, situation: .init(inning: 2), batterName: "Juju Smith",
                                showLastNames: false, replay: facts[p.id!])
        }
    }

    func testAFeedEventWithReplayFactsStillCarriesNoCall() {
        let p = pitch("Strike Up", side: .left, swinging: true, balls: 0, strikes: 1)
        let e = feedEvents([p])[0]
        let data = e.firestoreData
        XCTAssertTrue(Set(data.keys).isSubset(of: GameFeedEvent.allowedKeys), "\(data.keys)")
        for forbidden in ["pitch", "location", "codes", "calledPitch", "templateId", "catcherEstimate", "mode", "pitcherId"] {
            XCTAssertNil(data[forbidden], forbidden)
            XCTAssertFalse(GameFeedEvent.allowedKeys.contains(forbidden), forbidden)
        }
        let text = data.values.map { "\($0)" }.joined(separator: " ")
        for secret in ["Rise", "Curve", "Drop", "412", "key-1", "Ball In", "Strike Middle", "Strike Up"] {
            XCTAssertFalse(text.contains(secret), "\(secret) leaked into \(text)")
        }
        // Where it went - not the call ("Ball In") or the estimate ("Strike Middle").
        XCTAssertEqual(data["zone"] as? String, "su")
        XCTAssertEqual(data["hand"] as? String, "L")
        XCTAssertEqual(data["result"] as? String, "swingMiss")
        XCTAssertEqual(data["balls"] as? Int, 0)
        XCTAssertEqual(data["strikes"] as? Int, 0)
    }

    func testScorerToFollowerRoundTrip() {
        let mine = [
            pitch("Ball ↓ & Out", isBall: true, balls: 1, strikes: 0),
            pitch("Strike In", outcome: "Foul", descriptor: "Bunt", balls: 1, strikes: 1),
            pitch("Strike Up & Out", swinging: true, balls: 1, strikes: 2),
            pitch("Strike Middle", outcome: "Out", descriptor: "Bunt"),
        ]
        let other = pitch("Strike Middle", batter: "7", looking: true)
        let all = mine + [other]
        let scorer = PitchReplayRules.atBats(batterPitches: mine, gamePitches: all)[0]

        // Through Firestore's shape and back, as the follower's phone reads it.
        let follower: [GameFeedEvent] = feedEvents(all).compactMap { e in
            var data = e.firestoreData
            data["at"] = Timestamp(date: e.at)
            return GameFeedEvent(id: e.id, data: data)
        }
        let rebuilt = PitchReplayRules.atBat(containing: mine[2].id!, in: follower)
        XCTAssertEqual(rebuilt?.pitches.map(\.id), scorer.pitches.map(\.id), "only this batter's at-bat")
        for (a, b) in zip(rebuilt?.pitches ?? [], scorer.pitches) {
            XCTAssertEqual(a.location, b.location)
            XCTAssertEqual(a.result, b.result)
            XCTAssertEqual(a.countBefore, b.countBefore)
            XCTAssertEqual(a.batterOnRight, b.batterOnRight)
            if !b.endsAtBat { XCTAssertEqual(a.afterText, b.afterText) }
        }
        XCTAssertTrue(rebuilt?.pitches.last?.endsAtBat ?? false)

        // An event written before replay facts has none, and no replay.
        var old = feedEvents([other])[0]
        old.zone = nil
        XCTAssertNil(PitchReplayRules.atBat(containing: old.id, in: [old]))
    }

    func testMarkersSitOnTheRingAndRepeatsMove() {
        let loc = ReplayLocation.with(id: "sm")!
        let ps = (0..<3).map { ReplayPitch(id: "\($0)", location: loc, result: .ball, resultText: "Ball", batterOnRight: true) }
        let spots = (0..<3).map { ReplayMarkers.position(of: $0, in: ps, batterOnRight: true) }
        XCTAssertEqual(Set(spots.map { "\($0.x),\($0.y)" }).count, 3)
        for s in spots {
            let d = hypot(s.x - loc.imageX, s.y - loc.imageY)
            XCTAssertEqual(d, loc.radius, accuracy: 10, "on the circle's edge")
        }
    }
}
