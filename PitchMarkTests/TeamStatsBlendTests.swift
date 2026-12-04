//
//  TeamStatsBlendTests.swift
//  PitchMarkTests
//
//  A parent's own tracked games blended into a joined team's stats on
//  their phone (2026-12-02, approved list, user's choice C): in a game both
//  tracked, the child's numbers come from the parent's game and everyone
//  else's from the coach's; fielding totals stay the coach's.
//

import XCTest
@testable import PitchMark

@MainActor
final class TeamStatsBlendTests: XCTestCase {
    private let maya = TeamStatsBlend.MyPlayers(hitterIds: ["h-maya"], pitcherIds: ["p-maya"])

    private func game(_ id: String, entry: String?, daysAgo: Double = 1) -> Game {
        var game = Game(opponent: "Storm", date: Date(timeIntervalSince1970: 2_000_000 - daysAgo * 86_400),
                        jerseyNumbers: [])
        game.id = id
        game.teamId = "reds"
        game.scheduledGameId = entry
        return game
    }

    private func atBat(_ hitter: String, _ outcome: String, game: String) -> PitchEvent {
        var e = Fixture.pitch(isStrike: true, strikeSwinging: outcome == "K", outcome: outcome,
                              balls: 0, strikes: 0, hitterId: hitter)
        e.gameId = game
        return e
    }

    private func line(_ events: [PitchEvent], _ hitter: String) -> HittingStatLine {
        HittingStatLine(events: events.filter { $0.hitterId == hitter })
    }

    // 1
    func testBothTrackedTheChildFromYoursEveryoneElseFromTheCoachsNothingTwice() {
        let pairing = TeamStatsBlend.pair(coach: [game("c1", entry: "e1")], mine: [game("m1", entry: "e1")])
        XCTAssertEqual(pairing.mineFor, ["c1": "m1"])
        XCTAssertTrue(pairing.extraMine.isEmpty)

        let coach = [atBat("h-maya", "1B", game: "c1"), atBat("h-zoe", "Out", game: "c1")]
        let mine = [atBat("h-maya", "1B", game: "m1"), atBat("h-maya", "K", game: "m1"),
                    atBat("h-zoe", "2B", game: "m1")]
        let all = TeamStatsBlend.allPitches(coach: ["c1": coach], mine: ["m1": mine], pairing: pairing, players: maya)

        XCTAssertEqual(line(all, "h-maya").plateAppearances, 2, "Maya's two at-bats from your game, not three")
        XCTAssertEqual(line(all, "h-maya").strikeouts, 1)
        XCTAssertEqual(line(all, "h-zoe").plateAppearances, 1, "Zoe from the coach's game only")
        XCTAssertEqual(line(all, "h-zoe").hits, 0, "the coach scored her out")
    }

    // 2
    func testBothTrackedFieldingTheChildsLineFromYoursTeamTotalsFromTheCoachs() {
        let slots = [DefenseSlot(position: "SS", batterId: "c-ss", hitterId: "h-maya", label: "#7"),
                     DefenseSlot(position: "1B", batterId: "c-1b", hitterId: "h-zoe", label: "#3")]
        func groundOut(_ positions: [String], game: String) -> PitchEvent {
            var e = Fixture.pitch(isStrike: true, outcome: "Out", balls: 0, strikes: 0, hitterId: "h-opp")
            e.gameId = game
            e.fieldingOuts = [FieldingOut(runner: FieldingPlay.batterKey, positions: positions)]
            e.defense = slots
            e.fieldingTeamId = "reds"
            return e
        }
        let pairing = TeamStatsBlend.pair(coach: [game("c1", entry: "e1")], mine: [game("m1", entry: "e1")])
        // The coach credited the out to 1B unassisted; you saw Maya field it at SS (6-3).
        let coach = [groundOut(["1B"], game: "c1")]
        let mine = [groundOut(["SS", "1B"], game: "m1")]
        let blended = TeamStatsBlend.allFielding(coach: ["c1": coach], mine: ["m1": mine], pairing: pairing, players: maya)
        let ledger = FieldingLedger(events: blended.shared, childOnly: blended.childOnly)

        XCTAssertEqual(ledger.total(hitterIds: ["h-maya"]).assists, 1, "Maya's assist from your game")
        XCTAssertEqual(ledger.total(hitterIds: ["h-zoe"]).putouts, 1, "Zoe's putout from the coach's")
        XCTAssertEqual(ledger.teamTotal().putouts, 1, "the team's one out, counted once")
        XCTAssertEqual(ledger.teamTotal().assists, 0, "team totals are the coach's")
    }

    // 3
    func testOnlyYouTrackedItAllOfItCounts() {
        let pairing = TeamStatsBlend.pair(coach: [game("c1", entry: "e1")], mine: [game("m2", entry: "e2")])
        XCTAssertEqual(pairing.extraMine, ["m2"])
        let mine = [atBat("h-maya", "1B", game: "m2"), atBat("h-zoe", "2B", game: "m2")]
        let all = TeamStatsBlend.allPitches(coach: ["c1": []], mine: ["m2": mine], pairing: pairing, players: maya)
        XCTAssertEqual(line(all, "h-zoe").hits, 1, "everyone in a game only you tracked")
        XCTAssertEqual(line(all, "h-maya").hits, 1)

        let fielding = TeamStatsBlend.allFielding(coach: [:], mine: ["m2": mine], pairing: pairing, players: maya)
        XCTAssertEqual(fielding.shared.count, 2, "its fielding too")
        XCTAssertEqual(TeamStatsBlend.statsGames(coach: [game("c1", entry: "e1")], mine: [game("m2", entry: "e2")])
            .compactMap(\.id).sorted(), ["c1", "m2"], "and it's listed")
    }

    // 4
    func testOnlyTheCoachTrackedItAllOfItCountsAsToday() {
        let pairing = TeamStatsBlend.pair(coach: [game("c1", entry: "e1")], mine: [])
        let coach = [atBat("h-maya", "1B", game: "c1"), atBat("h-zoe", "Out", game: "c1")]
        let all = TeamStatsBlend.allPitches(coach: ["c1": coach], mine: [:], pairing: pairing, players: maya)
        XCTAssertEqual(Set(all.map(\.identity)), Set(coach.map(\.identity)))
    }

    // 5
    func testAGameNotStartedFromTheScheduleNeverPairs() {
        // Same day, same opponent - but no schedule entry, so not "the same game".
        let pairing = TeamStatsBlend.pair(coach: [game("c1", entry: "e1")], mine: [game("m1", entry: nil)])
        XCTAssertTrue(pairing.mineFor.isEmpty)
        XCTAssertEqual(pairing.extraMine, ["m1"], "it counts as your own extra game")
        let other = TeamStatsBlend.pair(coach: [game("c1", entry: "e1")], mine: [game("m1", entry: "e9", daysAgo: 1)])
        XCTAssertTrue(other.mineFor.isEmpty, "a different entry on the same day doesn't pair either")
    }

    // 6
    func testBaseRunningFollowsTheSameRule() {
        func steal(_ hitter: String, game: String) -> RunnerEvent {
            RunnerEvent(id: UUID().uuidString, timestamp: Fixture.t0, kind: RunnerEventKind.stolenBase.rawValue,
                        from: 1, to: 2, runner: BaseRunner(id: "cell", label: "#", hitterId: hitter),
                        basesBefore: BaseOccupancy(), gameId: game)
        }
        let pairing = TeamStatsBlend.pair(coach: [game("c1", entry: "e1")], mine: [game("m1", entry: "e1")])
        let coach = [steal("h-zoe", game: "c1")]                                  // missed Maya's steal
        let mine = [steal("h-maya", game: "m1"), steal("h-zoe", game: "m1")]
        let all = TeamStatsBlend.allRunners(coach: ["c1": coach], mine: ["m1": mine], pairing: pairing, players: maya)
        XCTAssertEqual(all.filter { $0.runner.hitterId == "h-maya" }.count, 1, "Maya's steal from your game")
        XCTAssertEqual(all.filter { $0.runner.hitterId == "h-zoe" }.count, 1, "Zoe's from the coach's, once")
    }

    // 7
    func testNoMyPlayersPickedTheCoachsGameWins() {
        let none = TeamStatsBlend.MyPlayers()
        let pairing = TeamStatsBlend.pair(coach: [game("c1", entry: "e1")], mine: [game("m1", entry: "e1")])
        let coach = [atBat("h-maya", "1B", game: "c1")]
        let mine = [atBat("h-maya", "1B", game: "m1"), atBat("h-maya", "K", game: "m1")]
        let all = TeamStatsBlend.allPitches(coach: ["c1": coach], mine: ["m1": mine], pairing: pairing, players: none)
        XCTAssertEqual(all.map(\.identity), coach.map(\.identity))
        let fielding = TeamStatsBlend.fielding(coach: coach, mine: mine, players: none)
        XCTAssertEqual(fielding.shared.map(\.identity), coach.map(\.identity))
        XCTAssertTrue(fielding.childOnly.isEmpty)
    }

    // 8
    func testIncludesNGamesYouTracked() {
        let pairing = TeamStatsBlend.pair(coach: [game("c1", entry: "e1"), game("c2", entry: "e2")],
                                          mine: [game("m1", entry: "e1"), game("m3", entry: "e3")])
        XCTAssertEqual(TeamStatsBlend.gamesYouTracked(pairing, players: maya), 2, "the paired one and the extra one")
        XCTAssertEqual(TeamStatsBlend.gamesYouTracked(pairing, players: .init()), 1,
                       "with no My Players a paired game changes nothing")
        var source = TeamGamesSource(ownerUid: "coach")
        XCTAssertNil(source.blendNote)
        source.mine = .init(uid: "me", pairing: pairing, players: maya, gamesYouTracked: 2)
        XCTAssertEqual(source.blendNote, "Includes 2 games you tracked.")
        source.mine = .init(uid: "me", pairing: pairing, players: maya, gamesYouTracked: 1)
        XCTAssertEqual(source.blendNote, "Includes 1 game you tracked.")
    }

    // 9
    func testTrackingForAJoinedTeamSkipsTheCoachsRecords() {
        var joined = game("m1", entry: "e1")
        joined.teamOwnerUid = "coach"
        XCTAssertFalse(TeamStatsBlend.writesCareerCopies(game: joined, uid: "parent"))
        XCTAssertTrue(TeamStatsBlend.writesCareerCopies(game: game("own", entry: nil), uid: "parent"),
                      "your own team's games still write them")
        var mine = game("c1", entry: "e1")
        mine.teamOwnerUid = "coach"
        XCTAssertTrue(TeamStatsBlend.writesCareerCopies(game: mine, uid: "coach"), "the coach's own")
        XCTAssertTrue(TeamStatsBlend.writesCareerCopies(game: nil, uid: "parent"), "no game open: as before")
    }

    func testMyPlayersComeFromTheRosterRows() {
        var row = TeamPlayer(name: "Maya", jerseyNumber: "7", createdByUid: "coach")
        row.hitterId = "h-maya"
        row.pitcherId = "p-maya"
        XCTAssertEqual(TeamStatsBlend.MyPlayers(rosterRows: [row]), maya)
    }
}
