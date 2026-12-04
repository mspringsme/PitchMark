//
//  GameSummaryTests.swift
//  PitchMarkTests
//
//  The game summary (2026-12-03, approved list): header, line score, key
//  plays, sentences from results only, standouts, a family's child first.
//

import XCTest
@testable import PitchMark

@MainActor
final class GameSummaryTests: XCTestCase {
    private static var clock: TimeInterval = 5_000

    /// Reds (us) bat when Storm field, and the other way round.
    private func pitch(batter: String?, us: Bool, outcome: String? = nil, play: BasePlay? = nil,
                       strike: Bool = true, swinging: Bool = false, pitcher: String? = nil) -> PitchEvent {
        Self.clock += 10
        var e = Fixture.pitch(timestamp: Date(timeIntervalSince1970: Self.clock), isStrike: strike,
                              isBall: !strike, strikeSwinging: swinging, outcome: outcome,
                              balls: 0, strikes: 0, hitterId: batter, play: play)
        e.fieldingTeamId = us ? "storm" : "reds"
        e.pitcherId = pitcher ?? (us ? "p-storm" : "p-juju")
        return e
    }

    private func moves(_ list: [(String, Int, Int)]) -> [RunnerMove] {
        list.map { RunnerMove(runner: $0.0, from: $0.1, to: $0.2) }
    }

    private func out(_ batter: String?, us: Bool) -> PitchEvent {
        pitch(batter: batter, us: us, outcome: "Out",
              play: BasePlay(batterCredit: "OUT", moves: moves([(RunnerMove.batterKey, 0, Base.out)])))
    }

    private func strikeout(_ batter: String?, us: Bool) -> PitchEvent {
        pitch(batter: batter, us: us, outcome: "K", swinging: true)
    }

    private func input(_ pitches: [PitchEvent], mine: TeamStatsBlend.MyPlayers = .init()) -> GameSummaryInput {
        GameSummaryInput(pitches: pitches, ourTeamId: "reds", ourTeamName: "Reds", opponentName: "Storm",
                         ourHitterIds: ["h-maya", "h-zoe"], ourPitcherIds: ["p-juju"],
                         names: ["h-maya": "Maya", "h-zoe": "Zoe", "p-juju": "Juju"], myPlayers: mine)
    }

    private var mayaDouble: PitchEvent {
        pitch(batter: "h-maya", us: true, outcome: "2B",
              play: BasePlay(batterCredit: "2B", moves: moves([(RunnerMove.batterKey, 0, 2), ("r1", 1, Base.scored)])))
    }

    // 1
    func testTheHeaderIsTheFinalElseTheScoreboard() {
        XCTAssertEqual(GameSummaryRules.score(final: FinalScore(ours: 5, theirs: 2), us: 3, them: 3)?.result, .win)
        XCTAssertEqual(GameSummaryRules.score(final: nil, us: 1, them: 4), FinalScore(ours: 1, theirs: 4))
        XCTAssertEqual(GameSummaryRules.score(final: nil, us: 1, them: 4)?.result, .loss)
        XCTAssertEqual(GameSummaryRules.score(final: FinalScore(ours: 2, theirs: 2), us: 0, them: 0)?.result, .tie)
        XCTAssertNil(GameSummaryRules.score(final: nil, us: 0, them: 0), "nothing yet")
    }

    // 2
    func testRunsLandInTheirInningAndInningsTurnOnTheThirdOut() {
        // 1st: we score 1, then 3 outs; Storm score nothing, 3 outs. 2nd: Storm score 2.
        let pitches = [
            mayaDouble, out("h-zoe", us: true), out("h-zoe", us: true), out("h-zoe", us: true),
            out(nil, us: false), out(nil, us: false), out(nil, us: false),
            pitch(batter: nil, us: false, outcome: "1B",
                  play: BasePlay(batterCredit: "1B", moves: moves([(RunnerMove.batterKey, 0, 1), ("r2", 2, Base.scored), ("r3", 3, Base.scored)])))
        ]
        let innings = GameSummaryRules.summary(input(pitches)).innings
        XCTAssertEqual(innings.map(\.number), [1, 2])
        XCTAssertEqual(innings[0].us, 1)
        XCTAssertEqual(innings[0].them, 0)
        XCTAssertEqual(innings[1].them, 2)
        XCTAssertNil(innings[1].us, "our 2nd wasn't tracked yet")

        // Only our at-bats tracked (a parent): each half is a new inning.
        let oneSided = [mayaDouble, out("h-zoe", us: true), out("h-zoe", us: true), out("h-zoe", us: true), mayaDouble]
        XCTAssertEqual(GameSummaryRules.summary(input(oneSided)).innings.map(\.number), [1, 2])
    }

    // 3
    func testTheKeyPlaysAndTheirOrder() {
        // Built in game order (each pitch takes the next timestamp).
        var pitches: [PitchEvent] = [mayaDouble]
        pitches.append(pitch(batter: "h-zoe", us: true, outcome: "1B",
                             play: BasePlay(batterCredit: "1B", moves: moves([(RunnerMove.batterKey, 0, 1)]))))
        pitches.append(pitch(batter: "h-zoe", us: true, outcome: "1B",
                             play: BasePlay(batterCredit: "1B", moves: moves([(RunnerMove.batterKey, 0, 1), ("r2", 2, Base.scored)]))))
        pitches.append(out("h-zoe", us: true))
        pitches.append(out("h-zoe", us: true))
        pitches.append(strikeout("h-maya", us: true))          // the 3rd out
        pitches.append(pitch(batter: nil, us: false, outcome: "Out",
                             play: BasePlay(batterCredit: "OUT", moves: moves([(RunnerMove.batterKey, 0, Base.out), ("r1", 1, Base.out)]))))
        var errorRun = pitch(batter: nil, us: false, outcome: "ROE",
                             play: BasePlay(batterCredit: "ROE", moves: moves([(RunnerMove.batterKey, 0, 1), ("r3", 3, Base.scored)])))
        errorRun.errorOnPlay = true
        pitches.append(errorRun)
        let kinds = GameSummaryRules.summary(input(pitches)).keyPlays.map(\.kind)
        XCTAssertEqual(kinds, [.double, .rbiHit, .inningEndingStrikeout, .doublePlay, .errorRun],
                       "a single with no RBI and a plain out aren't key plays; game order")
    }

    // 4
    func testSentencesNeverCarryTheCallOrCodes() {
        var called = mayaDouble
        called.codes = ["X7", "B42"]
        called.calledPitch = PitchCall(pitch: "Drop Curve", location: "Strike Up & In", isStrike: true, codes: ["X7"])
        called.templateId = "key-abc"
        let summary = GameSummaryRules.summary(input([called]))
        let all = summary.keyPlays.map(\.sentence).joined(separator: " ")
            + summary.hitters.map(\.text).joined() + summary.pitchers.map(\.text).joined()
        for secret in ["X7", "B42", "Drop Curve", "Up & In", "key-abc", "4 Seam", "Fastball"] {
            XCTAssertFalse(all.contains(secret), secret)
        }
        XCTAssertFalse(summary.keyPlays.isEmpty)
    }

    // 5
    func testStandoutsBestHitterAndPitcherLinesMatchTheStatsScreens() {
        let zoeSingle = pitch(batter: "h-zoe", us: true, outcome: "1B",
                              play: BasePlay(batterCredit: "1B", moves: moves([(RunnerMove.batterKey, 0, 1)])))
        let ours = [mayaDouble, zoeSingle, out("h-zoe", us: true)]
        let jujus = [strikeout(nil, us: false), pitch(batter: nil, us: false, strike: false),
                     pitch(batter: nil, us: false), out(nil, us: false)]
        let summary = GameSummaryRules.summary(input(ours + jujus))
        XCTAssertEqual(summary.hitters.first?.name, "Maya", "1-1 with an RBI beats 1-2")
        XCTAssertEqual(summary.hitters.first?.text, "1-1, 2B, 1 RBI")

        let stats = PitchStatsCalculator.snapshot(for: jujus)
        let line = try? XCTUnwrap(summary.pitchers.first { $0.id == "p-juju" })
        XCTAssertEqual(line?.pitches, stats.totalPitches)
        XCTAssertEqual(line?.strikeouts, stats.strikeoutCount)
        XCTAssertEqual(line?.walks, stats.walkCount)
        XCTAssertEqual(line?.strikePercent, Int((Double(stats.strikePitches) / Double(stats.totalPitches) * 100).rounded()))
        XCTAssertNil(summary.pitchers.first { $0.id == "p-storm" }, "their pitcher isn't one of our standouts")
    }

    // 6
    func testAFamilysChildComesFirst() {
        let zoeDouble = pitch(batter: "h-zoe", us: true, outcome: "2B",
                              play: BasePlay(batterCredit: "2B", moves: moves([(RunnerMove.batterKey, 0, 2)])))
        let mayaRbi = pitch(batter: "h-maya", us: true, outcome: "1B",
                            play: BasePlay(batterCredit: "1B", moves: moves([(RunnerMove.batterKey, 0, 1), ("r2", 2, Base.scored)])))
        let pitches = [zoeDouble, zoeDouble, mayaRbi]
        let plain = GameSummaryRules.summary(input(pitches))
        XCTAssertEqual(plain.keyPlays.first?.kind, .double, "game order")
        XCTAssertEqual(plain.hitters.first?.name, "Zoe")

        let family = GameSummaryRules.summary(input(pitches, mine: .init(hitterIds: ["h-maya"])))
        XCTAssertEqual(family.keyPlays.first?.kind, .rbiHit, "Maya's play first")
        XCTAssertTrue(family.keyPlays.first?.isMine == true)
        XCTAssertEqual(family.hitters.first?.name, "Maya", "and her line")
    }

    // 7
    func testSentencesAreStableAndFilledIn() {
        let play = mayaDouble
        let a = GameSummaryRules.summary(input([play])).keyPlays.first?.sentence
        let b = GameSummaryRules.summary(input([play])).keyPlays.first?.sentence
        XCTAssertEqual(a, b, "same play, same wording")
        let sentence = try? XCTUnwrap(a)
        XCTAssertTrue(sentence?.contains("Maya") == true)
        XCTAssertTrue(sentence?.contains("1st") == true)
        XCTAssertTrue(sentence?.contains("drive in a run") == true)
        XCTAssertFalse(sentence?.contains("{") == true, "no placeholder left")

        // Different plays spread over the wordings.
        let ids = (0..<30).map { "pitch-\($0)" }
        let used = Set(ids.map { GameSummaryRules.variant(3, id: $0) })
        XCTAssertEqual(used.count, 3)
        XCTAssertEqual(GameSummaryRules.ordinal(2), "2nd")
        XCTAssertEqual(GameSummaryRules.ordinal(11), "11th")
        XCTAssertEqual(GameSummaryRules.ordinal(23), "23rd")
    }

    // 8
    func testNoPitchesIsAHeaderOnly() {
        let summary = GameSummaryRules.summary(input([]))
        XCTAssertFalse(summary.hasPlay)
        XCTAssertTrue(summary.keyPlays.isEmpty)
        XCTAssertTrue(summary.hitters.isEmpty)
        XCTAssertNil(summary.topFielder)
    }
}
