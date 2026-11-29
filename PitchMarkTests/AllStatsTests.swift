//
//  AllStatsTests.swift
//  PitchMarkTests
//
//  "Test all the stats" (approved 2026-11-28): one game with every kind of
//  play - walks (labelled and a bare fourth ball), hit by pitch, both
//  strikeouts, every hit, reached on error, an out, wild pitch / passed
//  ball, steals, caught stealing, a pickoff, steal of home - by linked and
//  jersey-only batters, plus the other team's at-bats that must not count.
//  Checked on the team batting table, a player's line, the pitcher's
//  numbers and the game summary's counts.
//

import XCTest
@testable import PitchMark

@MainActor
final class AllStatsTests: XCTestCase {
    private typealias F = Fixture

    /// Game "g1": Sharks (home) vs Jets (away). The Sharks bat when the
    /// Jets field.
    private var games: [Game] {
        var game = Game(opponent: "Jets", date: F.t0, jerseyNumbers: [])
        game.id = "g1"
        game.teamId = "sharks"
        game.awayTeamId = "jets"
        return [game]
    }

    private var clock: TimeInterval = 0

    private func at() -> Date {
        clock += 10
        return F.t0.addingTimeInterval(clock)
    }

    /// A Sharks at-bat's last pitch (the Jets fielding).
    private func sharks(_ id: String, hitter: String?, jersey: String, outcome: String? = nil,
                        isBall: Bool = false, isStrike: Bool = false, swinging: Bool = false, looking: Bool = false,
                        wildPitch: Bool = false, passedBall: Bool = false, error: Bool = false,
                        play: BasePlay? = nil, balls: Int = 0, strikes: Int = 0) -> PitchEvent {
        var e = F.pitch(id: id, timestamp: at(), isStrike: isStrike, isBall: isBall, strikeSwinging: swinging,
                        wildPitch: wildPitch, passedBall: passedBall, outcome: outcome, balls: balls, strikes: strikes,
                        jersey: jersey, hitterId: hitter, play: play)
        e.strikeLooking = looking
        e.errorOnPlay = error
        e.gameId = "g1"
        e.fieldingTeamId = "jets"
        e.pitcherId = "jets-pitcher"
        return e
    }

    private func move(_ from: Int, _ to: Int, _ runner: String = RunnerMove.batterKey) -> RunnerMove {
        RunnerMove(runner: runner, from: from, to: to, extraBasesOn: nil)
    }

    private let linked = (a: "h-a", b: "h-b", c: "h-c")
    private let runnerA = BaseRunner(id: "cell-1", label: "#1", hitterId: "h-a")
    private let runnerJersey = BaseRunner(id: "cell-44", label: "#44")

    /// Every Sharks play, in order.
    private func sharksGame() -> [PitchEvent] {
        var plays = sharksPlays()
        // The double's runner came from 1st - runs as a runner are credited
        // through the bases before the pitch.
        if let i = plays.firstIndex(where: { $0.id == "2b" }) { plays[i].basesBefore = BaseOccupancy(first: runnerA) }
        return plays
    }

    private func sharksPlays() -> [PitchEvent] {
        [
            // Walks: labelled, and a bare fourth ball stored 0-0 (older pitches).
            sharks("bb-label", hitter: linked.a, jersey: "1", outcome: "Walk", isBall: true),
            sharks("bb-bare", hitter: linked.b, jersey: "2", isBall: true),
            // Hit by pitch.
            sharks("hbp", hitter: linked.c, jersey: "3", outcome: "HBP", isBall: true),
            // Strikeouts: swinging (K) and looking (ꓘ), and a bare third strike.
            sharks("k", hitter: linked.a, jersey: "1", outcome: "K", isStrike: true, swinging: true),
            sharks("kl", hitter: linked.b, jersey: "2", outcome: "ꓘ", isStrike: true, looking: true),
            sharks("k-bare", hitter: linked.c, jersey: "3", isStrike: true, swinging: true),
            // Every hit; the double drives in a runner from 2nd.
            sharks("1b", hitter: linked.a, jersey: "1", outcome: "1B", isStrike: true,
                   play: BasePlay(batterCredit: "1B", moves: [move(Base.home, Base.first)])),
            sharks("2b", hitter: linked.b, jersey: "2", outcome: "2B", isStrike: true,
                   play: BasePlay(batterCredit: "2B", moves: [move(Base.home, Base.second),
                                                              move(Base.first, Base.scored, runnerA.id)])),
            sharks("3b", hitter: linked.c, jersey: "3", outcome: "3B", isStrike: true,
                   play: BasePlay(batterCredit: "3B", moves: [move(Base.home, Base.third)])),
            sharks("hr", hitter: nil, jersey: "44", outcome: "HR", isStrike: true,
                   play: BasePlay(batterCredit: "HR", moves: [move(Base.home, Base.scored)])),
            // Reached on error, an out.
            sharks("roe", hitter: linked.a, jersey: "1", outcome: "1B", isStrike: true, error: true,
                   play: BasePlay(batterCredit: "ROE", moves: [move(Base.home, Base.first)])),
            sharks("out", hitter: linked.b, jersey: "2", outcome: "Out", isStrike: true,
                   play: BasePlay(batterCredit: "OUT", moves: [move(Base.home, Base.out)])),
            // A jersey-only batter walks and is hit by a pitch.
            sharks("bb-jersey", hitter: nil, jersey: "44", outcome: "Walk", isBall: true),
            sharks("hbp-jersey", hitter: nil, jersey: "44", outcome: "HBP", isBall: true),
            // Mid at-bat balls: a wild pitch and a passed ball (not plate appearances).
            sharks("wp", hitter: linked.c, jersey: "3", isBall: true, wildPitch: true, balls: 1),
            sharks("pb", hitter: linked.c, jersey: "3", isBall: true, passedBall: true, balls: 2)
        ]
    }

    /// The Jets' at-bats in the same game - the Sharks fielding. Never in
    /// the Sharks' batting.
    private func jetsGame() -> [PitchEvent] {
        var walk = F.pitch(id: "jets-bb", timestamp: at(), isBall: true, outcome: "Walk", jersey: "9", hitterId: "jets-h")
        walk.gameId = "g1"
        walk.fieldingTeamId = "sharks"
        var hbp = F.pitch(id: "jets-hbp", timestamp: at(), isBall: true, outcome: "HBP", jersey: "9", hitterId: "jets-h")
        hbp.gameId = "g1"
        hbp.fieldingTeamId = "sharks"
        return [walk, hbp]
    }

    private func running(_ id: String, _ kind: RunnerEventKind, runner: BaseRunner, from: Int, to: Int,
                         at time: Date, game: String = "g1") -> RunnerEvent {
        var before = BaseOccupancy()
        before[from] = runner
        return RunnerEvent(id: id, timestamp: time, kind: kind.rawValue, from: from, to: to, runner: runner,
                           basesBefore: before, gameId: game, hitterId: runner.hitterId)
    }

    // MARK: Team batting table

    func testTheTeamTableCountsEveryKindOfPlay() {
        let sharksPitches = sharksGame()
        let all = sharksPitches + jetsGame()
        let batting = TeamBatting.battingEvents(all, teamId: "sharks", games: games,
                                                rosterHitterIds: [linked.a, linked.b, linked.c])
        XCTAssertEqual(Set(batting.compactMap(\.id)), Set(sharksPitches.compactMap(\.id)), "only the Sharks' at-bats")

        // Running during the Sharks' at-bats (after the first pitch) and one
        // by the Jets (after their pitches - they're batting then).
        let mid = sharksPitches[3].timestamp
        let jetsTime = jetsGame().last!.timestamp.addingTimeInterval(60)
        let plays = [
            running("sb-linked", .stolenBase, runner: runnerA, from: 1, to: 2, at: mid),
            running("sb-jersey", .stolenBase, runner: runnerJersey, from: 1, to: 2, at: mid),
            running("cs", .caughtStealing, runner: runnerA, from: 2, to: Base.out, at: mid),
            running("po", .pickedOff, runner: runnerJersey, from: 1, to: Base.out, at: mid),
            running("home", .stolenBase, runner: runnerJersey, from: 3, to: Base.scored, at: mid),
            running("jets-sb", .stolenBase, runner: BaseRunner(id: "cell-9", label: "#9", hitterId: "jets-h"),
                    from: 1, to: 2, at: jetsTime)
        ]
        let teamRunning = TeamBatting.teamRunnerEvents(plays, teamId: "sharks", games: games, pitches: all,
                                                       rosterHitterIds: [linked.a, linked.b, linked.c])
        XCTAssertEqual(Set(teamRunning.map(\.id)), ["sb-linked", "sb-jersey", "cs", "po", "home"],
                       "every Sharks runner, jersey-only too; not the Jets'")

        let team = TeamBatting.teamLine(battingEvents: batting, runnerEvents: teamRunning)
        XCTAssertEqual(team.walks, 3, "BB: labelled, bare fourth ball, jersey-only")
        XCTAssertEqual(team.hitByPitch, 2, "HBP: linked and jersey-only")
        XCTAssertEqual(team.strikeouts, 3, "K: swinging, looking, bare third strike")
        XCTAssertEqual(team.hits, 4)
        XCTAssertEqual(team.doubles, 1)
        XCTAssertEqual(team.triples, 1)
        XCTAssertEqual(team.homeRuns, 1)
        XCTAssertEqual(team.reachedOnError, 1)
        XCTAssertEqual(team.plateAppearances, 14)
        XCTAssertEqual(team.atBats, 9, "PA minus 3 BB and 2 HBP")
        XCTAssertEqual(team.stolenBases, 3, "SB incl. the jersey-only runner and the steal of home")
        XCTAssertEqual(team.caughtStealing, 1)
        XCTAssertEqual(team.pickedOff, 1)
        XCTAssertEqual(team.runsBattedIn, 2, "the double's run and the homer")
        XCTAssertEqual(team.runs, 3, "runner on the double, the homer, the steal of home")

        // The table shows them: BB on Standard, HBP and SB on More.
        let standard = Dictionary(uniqueKeysWithValues: zip(BattingColumns.standard.headers,
                                                            BattingColumns.standard.values(team)))
        let more = Dictionary(uniqueKeysWithValues: zip(BattingColumns.more.headers, BattingColumns.more.values(team)))
        XCTAssertEqual(standard["BB"], "3")
        XCTAssertEqual(standard["K"], "3")
        XCTAssertEqual(more["HBP"], "2")
        XCTAssertEqual(more["SB"], "3")
    }

    func testAPlayersRow() {
        let all = sharksGame()
        let mid = all[3].timestamp
        let plays = [running("sb", .stolenBase, runner: runnerA, from: 1, to: 2, at: mid),
                     running("cs", .caughtStealing, runner: runnerA, from: 2, to: Base.out, at: mid)]
        let line = TeamBatting.playerLine(hitterId: linked.a, battingEvents: all, runnerEvents: plays)
        XCTAssertEqual(line.walks, 1)
        XCTAssertEqual(line.strikeouts, 1)
        XCTAssertEqual(line.hits, 1)
        XCTAssertEqual(line.reachedOnError, 1)
        XCTAssertEqual(line.plateAppearances, 4)
        XCTAssertEqual(line.stolenBases, 1)
        XCTAssertEqual(line.caughtStealing, 1)
        XCTAssertEqual(line.runs, 1, "scored from 1st on the double")

        let c = TeamBatting.playerLine(hitterId: linked.c, battingEvents: all, runnerEvents: [])
        XCTAssertEqual(c.hitByPitch, 1)
        XCTAssertEqual(c.strikeouts, 1, "the bare third strike")
        XCTAssertEqual(c.triples, 1)
        XCTAssertEqual(c.plateAppearances, 3, "wild pitch and passed ball aren't plate appearances")
    }

    /// Base running before the game's first pitch goes to the team that
    /// batted first; a game with no fielding team uses the roster.
    func testWhoWasRunning() {
        let all = sharksGame()
        let early = running("early", .stolenBase, runner: runnerJersey, from: 1, to: 2,
                            at: F.t0.addingTimeInterval(-100))
        XCTAssertEqual(TeamBatting.teamRunnerEvents([early], teamId: "sharks", games: games, pitches: all,
                                                    rosterHitterIds: []).map(\.id), ["early"])
        let noTeams = all.map { p -> PitchEvent in var p = p; p.fieldingTeamId = nil; return p }
        let linkedRun = running("l", .stolenBase, runner: runnerA, from: 1, to: 2, at: all[1].timestamp)
        let jerseyRun = running("j", .stolenBase, runner: runnerJersey, from: 1, to: 2, at: all[1].timestamp)
        XCTAssertEqual(TeamBatting.teamRunnerEvents([linkedRun, jerseyRun], teamId: "sharks", games: games,
                                                    pitches: noTeams, rosterHitterIds: [linked.a]).map(\.id), ["l"])
        // Another game's running never counts; the same play twice counts once.
        let elsewhere = running("x", .stolenBase, runner: runnerA, from: 1, to: 2, at: all[1].timestamp, game: "g9")
        XCTAssertEqual(TeamBatting.teamRunnerEvents([linkedRun, linkedRun, elsewhere], teamId: "sharks", games: games,
                                                    pitches: all, rosterHitterIds: [linked.a]).map(\.id), ["l"])
    }

    // MARK: Pitcher and game summary

    func testThePitchersNumbers() {
        let s = PitchStatsCalculator.snapshot(for: sharksGame())
        XCTAssertEqual(s.totalPitches, 16)
        XCTAssertEqual(s.walkCount, 3)
        XCTAssertEqual(s.hitByPitchCount, 2, "HBP was missing from every pitching sheet")
        XCTAssertEqual(s.strikeoutCount, 3)
        XCTAssertEqual(s.hitCount, 4, "ROE is not a hit")
        XCTAssertEqual(s.wildPitchCount, 1)
        XCTAssertEqual(s.passedBallCount, 1)
        XCTAssertEqual(s.ballPitches, 7, "BB x3, HBP x2 (a hit batter is a ball), WP, PB")
        XCTAssertEqual(s.strikePitches, 9)
        XCTAssertEqual(sharksGame().filter(PitchStatsCalculator.isStrikeoutLooking).count, 1)
        XCTAssertEqual(sharksGame().filter(PitchStatsCalculator.isStrikeoutSwinging).count, 2)
    }

    /// The hitter's and pitcher's numbers agree on the same pitches.
    func testHitterAndPitcherAgree() {
        let pitches = sharksGame()
        let line = HittingStatLine(events: pitches)
        let s = PitchStatsCalculator.snapshot(for: pitches)
        XCTAssertEqual(line.walks, s.walkCount)
        XCTAssertEqual(line.hitByPitch, s.hitByPitchCount)
        XCTAssertEqual(line.strikeouts, s.strikeoutCount)
        XCTAssertEqual(line.hits, s.hitCount)
    }

    /// The review step keeps a walk and a hit by pitch as what they were.
    func testTheReviewStepKeepsWalksAndHitByPitch() {
        for (outcome, terminal) in [("Walk", AtBatTerminal.walk), ("HBP", .hitByPitch)] {
            var e = sharks("r-\(outcome)", hitter: linked.a, jersey: "1", outcome: outcome, isBall: true)
            e.applyCount(.start, terminal: terminal, before: AtBatCount(balls: 3, strikes: 1))
            var reviewed = buildSavedPlayReviewedEvent(
                from: e, balls: 3, strikes: 1, isStrike: false, isBall: true, strikeLooking: false,
                strikeSwinging: false, wildPitch: false, passedBall: false,
                countsAsWalk: outcome == "Walk", countsAsHit: false)
            PitchEventEdit.stampReviewedCount(&reviewed, balls: 3, strikes: 1)
            XCTAssertEqual(reviewed.atBatEnd, terminal, outcome)
            let line = HittingStatLine(events: [reviewed])
            XCTAssertEqual(outcome == "Walk" ? line.walks : line.hitByPitch, 1, outcome)
        }
    }
}
