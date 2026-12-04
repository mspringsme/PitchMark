//
//  JoinedTrackingTests.swift
//  PitchMarkTests
//
//  A parent tracking a game for a team they joined (2026-12-02, approved
//  list, from a device video: a Reds game showed as "Knights 16U vs. Sycos"
//  with the parent's own Knights pitcher).
//

import XCTest
@testable import PitchMark

@MainActor
final class JoinedTrackingTests: XCTestCase {
    private func team(_ id: String, _ name: String, by creator: String = "coach") -> Team {
        var team = Team(name: name, createdByUid: creator)
        team.id = id
        return team
    }

    private func game(teamId: String?, opponent: String = "Sycos", entry: String? = "e1", away: String? = nil) -> Game {
        var game = Game(opponent: opponent, date: Date(timeIntervalSince1970: 1_800_000_000), jerseyNumbers: [])
        game.id = UUID().uuidString
        game.teamId = teamId
        game.awayTeamId = away
        game.scheduledGameId = entry
        return game
    }

    private func player(_ name: String, _ jersey: String, pitcher: Bool = false, pid: String? = nil) -> TeamPlayer {
        var p = TeamPlayer(name: name, jerseyNumber: jersey, createdByUid: "coach")
        p.id = "tp-\(name)"
        p.hitterId = "h-\(name)"
        p.pitcherId = pid ?? "p-\(name)"
        p.positions = pitcher ? [.pitcher] : nil
        return p
    }

    // 1
    func testAJoinedTeamsGameIsTitledWithBothTeams() {
        let knights = team("knights", "Knights 16U", by: "me")
        let reds = team("reds", "Reds")
        XCTAssertEqual(JoinedTracking.matchupTitle(for: game(teamId: "reds"), teams: [knights, reds]), "Reds vs. Sycos")
        XCTAssertEqual(JoinedTracking.matchupTitle(for: game(teamId: "reds"), teams: [knights]), "Sycos",
                       "without the joined team it could only say the opponent - the bug")
    }

    // 2
    func testTheTrackersTeamNameIsNeverTheLastGames() {
        let reds = team("reds", "Reds")
        XCTAssertEqual(JoinedTracking.teamName("reds", in: [reds]), "Reds")
        XCTAssertEqual(JoinedTracking.teamName("reds", in: []), "", "not found = no name, not \"Knights 16U\"")
        XCTAssertEqual(JoinedTracking.teamName(nil, in: [reds]), "")

        var joined = game(teamId: "reds")
        joined.teamOwnerUid = "coach"
        XCTAssertTrue(JoinedTracking.isJoinedTeamGame(joined, uid: "parent"))
        XCTAssertFalse(JoinedTracking.isJoinedTeamGame(game(teamId: "knights"), uid: "parent"))
    }

    // 3
    func testTheJoinedTeamsPickerListsItsRosterPitchersAndOnlyThoseBelong() {
        let roster = [player("Juju", "12"), player("Maya", "7", pitcher: true), player("Zoe", "3", pid: "")]
        let pitchers = JoinedTracking.rosterPitchers(roster, ownerUid: "parent")
        XCTAssertEqual(pitchers.map(\.name), ["Maya", "Juju"], "P first; no record, not listed")
        XCTAssertEqual(pitchers.compactMap(\.id), ["p-Maya", "p-Juju"], "picking one selects that record")

        let rosterIds = Set(roster.compactMap(\.pitcherId))
        XCTAssertTrue(JoinedTracking.pitcherBelongsToJoinedTeam("p-Maya", rosterPitcherIds: rosterIds, chosenForSide: []))
        XCTAssertFalse(JoinedTracking.pitcherBelongsToJoinedTeam("p-Lauren", rosterPitcherIds: rosterIds, chosenForSide: []),
                       "the parent's own Knights pitcher isn't a Red")
        XCTAssertTrue(JoinedTracking.pitcherBelongsToJoinedTeam("p-sub", rosterPitcherIds: rosterIds, chosenForSide: ["p-sub"]),
                      "unless picked for the side as a sub")
    }

    // 4
    func testQuickLineupIsNineNumberedBattersNamedFromTheGame() {
        let ours = TeamDesignation(seasonStart: .fall, seasonEnd: .winter, startYear: 2026,
                                   ageGroup: TeamAgeGroup.allCases.last!, division: .a)
        let plan = JoinedTracking.quickOpponent(gameOpponent: " Sycos ", ourDesignation: ours, gameDate: Date())
        XCTAssertEqual(plan.teamName, "Sycos")
        XCTAssertEqual(plan.jerseys, ["1", "2", "3", "4", "5", "6", "7", "8", "9"])
        XCTAssertEqual(plan.designation, ours, "our team's - nothing to fill in")
        XCTAssertEqual(JoinedTracking.quickPlayerName("7"), "#7", "a number-only player")

        let dec = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 5))!
        let fallback = JoinedTracking.quickOpponent(gameOpponent: "", ourDesignation: nil, gameDate: dec)
        XCTAssertEqual(fallback.teamName, "Opponent")
        XCTAssertEqual(fallback.designation.startYear, 2026)
        XCTAssertEqual(fallback.designation.seasonStart, .winter)
        XCTAssertEqual(fallback.designation.division, .open)
    }

    // 5
    func testTheCoachsLineupComesOnlyFromTheSameScheduledGame() {
        var coach = game(teamId: "reds", entry: "e1")
        coach.jerseyNumbers = ["12", "4", "7", "22"]
        coach.batterIds = ["c1", "c2", "c3", "c4"]
        coach.hitterIdByBatterId = ["c1": "h-Juju", "c3": "h-Maya", "c4": "h-sycos-22"]
        coach.fieldPositionByBatterId = ["c1": "SS", "c3": "P", "c4": "CF"]
        let sameDayOtherGame = game(teamId: "reds", entry: "e9")

        let mine = game(teamId: "reds", entry: "e1")
        XCTAssertEqual(JoinedTracking.coachGame(for: mine, in: [sameDayOtherGame, coach])?.id, coach.id)
        XCTAssertNil(JoinedTracking.coachGame(for: mine, in: [sameDayOtherGame]), "same day isn't the same game")

        let copied = JoinedTracking.copiedLineup(from: coach, ourHitterIds: ["h-Juju", "h-Maya"])
        XCTAssertEqual(copied.ours.map(\.jersey), ["12", "7"], "our side in the coach's order")
        XCTAssertEqual(copied.ours.map(\.hitterId), ["h-Juju", "h-Maya"], "with their links")
        XCTAssertEqual(copied.positionByHitterId, ["h-Juju": "SS", "h-Maya": "P"])
        XCTAssertEqual(copied.opponentJerseys, ["4", "22"], "the opponent's numbers only - a linked one too")

        var ids = ["n1", "n2"].makeIterator()
        let seeded = JoinedTracking.seed(mine, with: copied.ours, positions: copied.positionByHitterId,
                                         makeId: { ids.next()! })
        XCTAssertEqual(seeded.jerseyNumbers, ["12", "7"])
        XCTAssertEqual(seeded.hitterIdByBatterId, ["n1": "h-Juju", "n2": "h-Maya"])
        XCTAssertEqual(seeded.fieldPositionByBatterId, ["n1": "SS", "n2": "P"])
    }

    // 6
    func testNoCoachGameMeansNothingCopiedAndOneToNine() {
        let mine = game(teamId: "reds", entry: "e1")
        XCTAssertNil(JoinedTracking.coachGame(for: mine, in: []))
        XCTAssertNil(JoinedTracking.coachGame(for: game(teamId: "reds", entry: nil), in: [game(teamId: "reds", entry: nil)]),
                     "a game not started from the schedule never matches")
        XCTAssertEqual(JoinedTracking.quickOpponent(gameOpponent: "Sycos", ourDesignation: nil, gameDate: Date(),
                                                    coachJerseys: []).jerseys.count, 9)
        XCTAssertEqual(JoinedTracking.quickOpponent(gameOpponent: "Sycos", ourDesignation: nil, gameDate: Date(),
                                                    coachJerseys: ["4", "22"]).jerseys, ["4", "22"])
    }

    // 7
    func testWithTheQuickOpponentEachSideShowsOnlyItsOwnBatters() {
        let reds = [player("Maya", "7"), player("Juju", "12")]
        let sycos = (1...9).map { n -> TeamPlayer in
            var p = TeamPlayer(name: "#\(n)", jerseyNumber: "\(n)", createdByUid: "parent")
            p.hitterId = "h-s\(n)"
            return p
        }
        var cells: [JerseyCell] = []
        var links: [UUID: String] = [:]
        for p in reds + sycos {
            let cell = JerseyCell(jerseyNumber: p.jerseyNumber ?? "")
            cells.append(cell)
            links[cell.id] = p.hitterId
        }
        let sycosBatting = SideScope.battingHitterIds(teamId: "quick", roster: sycos, rosterLoaded: true)
        let shownForSycos = SideScope.visibleCells(cells, links: links, battingHitterIds: sycosBatting)
        XCTAssertEqual(shownForSycos.map(\.jerseyNumber), (1...9).map(String.init), "Sycos: 1-9, no Reds")

        let redsBatting = SideScope.battingHitterIds(teamId: "reds", roster: reds, rosterLoaded: true)
        let shownForReds = SideScope.visibleCells(cells, links: links, battingHitterIds: redsBatting)
        XCTAssertEqual(shownForReds.map(\.jerseyNumber), ["7", "12"], "Reds: only Reds - their #7 is theirs")
    }

    // MARK: Track Game only, no key question, the opponent's pitchers (2026-12-02)

    func testAJoinedTeamsGameIsTrackGameOnly() {
        var joined = game(teamId: "reds")
        joined.teamOwnerUid = "coach"
        joined.trackingMode = .coach   // saved as Call Pitches
        XCTAssertEqual(JoinedTracking.trackingMode(for: joined, uid: "parent", stored: .coach), .scout)
        XCTAssertFalse(JoinedTracking.allowsCallPitches(joined, uid: "parent"))

        let own = game(teamId: "knights")
        XCTAssertEqual(JoinedTracking.trackingMode(for: own, uid: "parent", stored: .coach), .coach, "your own game keeps its mode")
        XCTAssertTrue(JoinedTracking.allowsCallPitches(own, uid: "parent"))
    }

    func testTheKeyQuestionIsNeverAskedOnAJoinedTeamsGame() {
        XCTAssertFalse(TrackerKeyRules.showsKeyReminder(mode: .coach, joinedTeamGame: true),
                       "not even if the game was still in Call Pitches as it opened")
        XCTAssertTrue(TrackerKeyRules.showsKeyReminder(mode: .coach, joinedTeamGame: false))
        XCTAssertFalse(TrackerKeyRules.showsKeyReminder(mode: .scout, joinedTeamGame: false))
    }

    func testTheQuickOpponentsBattersCanPitchOnceEach() {
        let quick = (1...9).map { n -> TeamPlayer in
            var p = TeamPlayer(name: JoinedTracking.quickPlayerName("\(n)"), jerseyNumber: "\(n)", createdByUid: "parent")
            p.id = "q\(n)"
            p.pitcherId = "qp\(n)"
            p.hitterId = "qh\(n)"
            return p
        }
        var duplicate = quick[3]
        duplicate.id = "q4-again"
        let pitchers = JoinedTracking.rosterPitchers(quick + [duplicate], ownerUid: "parent")
        XCTAssertEqual(pitchers.map(\.name), (1...9).map { "#\($0)" }, "every quick batter, number-only, once")
        XCTAssertEqual(pitchers.first { $0.name == "#4" }?.id, "qp4")
    }
}
