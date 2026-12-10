//
//  BatterBadgeTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-10:
//  A1 the average reads ".355" / "1.000" / "NA" (no at-bats, no record);
//     the game record reads "1-1", "0-0" before an at-bat ends; walks and
//     HBP aren't at-bats.
//  A2 the average counts only that team's games (a team is one season),
//     minus games left out of stats.
//

import XCTest
@testable import PitchMark

final class BatterBadgeTests: XCTestCase {

    private func pitch(_ outcome: String?, hitter: String = "h21", game: String = "g1",
                       fielding: String? = "lightning", strike: Bool = false) -> PitchEvent {
        var e = PitchEvent(
            id: UUID().uuidString, timestamp: Date(), pitch: "4 Seam", location: "Strike Middle", codes: [],
            isStrike: strike, isBall: !strike, mode: .game, calledPitch: nil, batterSide: .right,
            templateId: nil, strikeSwinging: false, wildPitch: false, passedBall: false,
            strikeLooking: false, outcome: outcome, descriptor: nil, errorOnPlay: false,
            battedBallRegion: nil, battedBallType: nil, battedBallTapX: nil, battedBallTapY: nil,
            gameId: game, opponentJersey: "21", opponentBatterId: nil, pitcherId: "p"
        )
        e.hitterId = hitter
        e.fieldingTeamId = fielding
        return e
    }

    func testTheAverageText() {
        XCTAssertEqual(BatterBadges.averageText(nil), "NA")
        XCTAssertEqual(BatterBadges.averageText(HittingStatLine(events: [], runnerEvents: [])), "NA", "no at-bats")
        let one = HittingStatLine(events: [pitch("1B", strike: true)], runnerEvents: [])
        XCTAssertEqual(BatterBadges.averageText(one), "1.000")
        let line = HittingStatLine(events: [pitch("1B", strike: true), pitch("Out", strike: true),
                                            pitch("Out", strike: true)], runnerEvents: [])
        XCTAssertEqual(BatterBadges.averageText(line), ".333")
    }

    func testTheGameRecord() {
        XCTAssertEqual(BatterBadges.gameRecord(HittingStatLine(events: [], runnerEvents: [])), "0-0")
        let line = HittingStatLine(events: [pitch("1B", strike: true), pitch("Walk"), pitch("HBP")], runnerEvents: [])
        XCTAssertEqual(BatterBadges.gameRecord(line), "1-1", "a walk and an HBP aren't at-bats")
    }

    func testOnlyThatTeamsGamesThisSeason() {
        let cal = Calendar(identifier: .gregorian)
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }
        func game(_ id: String, _ date: Date, home: String = "hawks", away: String = "lightning") -> Game {
            var g = Game(opponent: "x", date: date, jerseyNumbers: []); g.id = id; g.teamId = home; g.awayTeamId = away; return g
        }
        let current = game("now", day(2026, 6, 20))
        let sameSeason = game("june", day(2026, 6, 2))
        let spring = game("may", day(2026, 5, 20))
        let otherTeam = game("other", day(2026, 7, 1), home: "storm", away: "rays")
        let leftOut = game("scrimmage", day(2026, 7, 4))
        let picked = BatterBadges.seasonGames([current, sameSeason, spring, otherTeam, leftOut], teamId: "hawks",
                                              currentGame: current, countsInStats: { $0.id != "scrimmage" })
        XCTAssertEqual(Set(picked.compactMap(\.id)), ["june", "may"],
                       "the team's games (a team is one season), counted in stats; not the open game, not another team's")
        // A fall team's games still count in a December game (the first try
        // cut by calendar season and dropped them all).
        let fall = game("oct", day(2026, 10, 3))
        let december = game("dec", day(2026, 12, 9))
        XCTAssertEqual(BatterBadges.seasonGames([fall, december], teamId: "hawks", currentGame: december,
                                                countsInStats: { _ in true }).map(\.id), ["oct"])
    }

    func testABatterOnlyCountsForTheirTeam() {
        var g1 = Game(opponent: "x", date: Date(), jerseyNumbers: []); g1.id = "g1"; g1.teamId = "hawks"; g1.awayTeamId = "lightning"
        // Hawks batting: Lightning fielding. A pitch to the same hitter while
        // on another team doesn't count.
        let events = [pitch("1B", strike: true), pitch("Out", fielding: "hawks", strike: true)]
        XCTAssertEqual(BatterBadges.average(hitterId: "h21", teamId: "hawks", events: events, games: [g1],
                                            rosterHitterIds: ["h21"]), "1.000")
        XCTAssertEqual(BatterBadges.average(hitterId: nil, teamId: "hawks", events: events, games: [g1],
                                            rosterHitterIds: []), "NA", "a bare number has no record")
    }
}
