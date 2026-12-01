//
//  GameSetupRoundTests.swift
//  PitchMarkTests
//
//  The 2026-11-29 round (approved): My Teams first in the new-game menus,
//  everyone in the lineup of a new game, the game's pitcher picker scopes,
//  a player put at P becoming the pitcher (and staying through a side
//  switch), and the Fielded by hints.
//

import XCTest
@testable import PitchMark

private enum R {
    static func team(_ id: String, _ name: String) -> Team {
        Team(id: id, name: name, createdByUid: "me")
    }

    static func player(_ id: String, name: String = "Kid", jersey: String? = nil, pitcher: String? = nil,
                       hitter: String? = nil, positions: [FieldPosition]? = nil, archived: Bool = false) -> TeamPlayer {
        var p = TeamPlayer(id: id, name: name, jerseyNumber: jersey, pitcherId: pitcher, playerId: nil,
                           hitterId: hitter, positions: positions, createdByUid: "me", createdAt: Date())
        if archived { p.archivedAt = Date() }
        return p
    }

    static func sequentialIds() -> () -> String {
        var n = 0
        return { n += 1; return "cell-\(n)" }
    }

    /// A tap on a position's spot, in the result sheet's 0-1 picture space.
    static func tap(at position: String) -> CGPoint {
        let spot = FieldPositionsView.spots[position]!
        return CGPoint(x: (65.5 + spot.x * 464) / 596, y: (159 + spot.y * 464) / 842)
    }

    static func slot(_ runner: String) -> FieldingPlay.OutSlot {
        FieldingPlay.OutSlot(runner: runner, label: runner)
    }
}

// MARK: - 2. My Teams first

final class TeamPickerOrderTests: XCTestCase {
    private let teams = [R.team("t1", "Zebras"), R.team("t2", "Hawks"), R.team("t3", "Reds"), R.team("t4", "Aces")]
    private let mine: Set<String> = ["t1", "t3"]

    func testOurTeamListsMyTeamsFirstThenOpponentsEachByName() {
        let groups = TeamPickerOrder.groups(teams, forOurTeam: true, mineTeamIds: mine)
        XCTAssertEqual(groups.map(\.title), ["My Teams", "Opponents"])
        XCTAssertEqual(groups[0].teams.map(\.name), ["Reds", "Zebras"])
        XCTAssertEqual(groups[1].teams.map(\.name), ["Aces", "Hawks"])
    }

    func testOpponentListsOpponentsFirst() {
        let groups = TeamPickerOrder.groups(teams, forOurTeam: false, mineTeamIds: mine)
        XCTAssertEqual(groups.map(\.title), ["Opponents", "My Teams"])
        XCTAssertEqual(groups[0].teams.map(\.name), ["Aces", "Hawks"])
    }

    func testAnEmptyGroupIsLeftOut() {
        let groups = TeamPickerOrder.groups(teams, forOurTeam: true, mineTeamIds: ["t1", "t2", "t3", "t4"])
        XCTAssertEqual(groups.map(\.title), ["My Teams"])
    }

    func testNoSidesKnownIsOneListByName() {
        let groups = TeamPickerOrder.groups(teams, forOurTeam: true, mineTeamIds: nil)
        XCTAssertEqual(groups.count, 1)
        XCTAssertNil(groups[0].title)
        XCTAssertEqual(groups[0].teams.map(\.name), ["Aces", "Hawks", "Reds", "Zebras"])
    }

    func testTeamSidesMineTeamIdsUsesTheTeamsListRule() {
        // Picked as Our team in a game = mine; only ever an opponent = opponent.
        var game = Game(opponent: "Hawks", date: Date(), jerseyNumbers: [])
        game.teamId = "t1"
        game.awayTeamId = "t2"
        let ids = Set(teams.compactMap(\.id).filter {
            TeamSides.side(teamId: $0, movedToMine: [], movedToOpponents: [], madeAsOpponent: [], games: [game]) == .mine
        })
        XCTAssertTrue(ids.contains("t1"))
        XCTAssertFalse(ids.contains("t2"))
    }
}

// MARK: - 3. Everyone in a new game

final class NewGameLineupTests: XCTestCase {
    private func game(teamId: String? = "us", awayTeamId: String? = "them") -> Game {
        var g = Game(opponent: "Hawks", date: Date(), jerseyNumbers: [])
        g.teamId = teamId
        g.awayTeamId = awayTeamId
        return g
    }

    func testBothRostersGoInOursFirstByJersey() {
        let ours = [R.player("a", jersey: "12", hitter: "h-a"), R.player("b", jersey: "3", hitter: "h-b")]
        let theirs = [R.player("c", jersey: "7", hitter: "h-c")]
        let filled = NewGameLineup.fill(game(), rosters: [ours, theirs], archivedPitcherIds: [], makeId: R.sequentialIds())
        XCTAssertEqual(filled.jerseyNumbers, ["3", "12", "7"])
        XCTAssertEqual(filled.batterIds, ["cell-1", "cell-2", "cell-3"])
        XCTAssertEqual(filled.hitterIdByBatterId, ["cell-1": "h-b", "cell-2": "h-a", "cell-3": "h-c"])
    }

    func testNoJerseyShowsInitialsAndGoesAfterNumbers() {
        let ours = [R.player("a", name: "zoe", hitter: "h-a"), R.player("b", jersey: "9", hitter: "h-b")]
        let filled = NewGameLineup.fill(game(), rosters: [ours], archivedPitcherIds: [], makeId: R.sequentialIds())
        XCTAssertEqual(filled.jerseyNumbers, ["9", "ZO"])
    }

    func testRemovedArchivedAndNonBattingPlayersStayOut() {
        let ours = [
            R.player("a", jersey: "1", hitter: "h-a"),
            R.player("b", jersey: "2", hitter: "h-b", archived: true),          // removed from the roster
            R.player("c", jersey: "3", pitcher: "p-c", hitter: "h-c"),         // archived by this coach
            R.player("d", jersey: "4")                                          // no Hitter record
        ]
        let filled = NewGameLineup.fill(game(), rosters: [ours], archivedPitcherIds: ["p-c"], makeId: R.sequentialIds())
        XCTAssertEqual(filled.jerseyNumbers, ["1"])
    }

    func testAScannedLineupIsKeptAndNobodyIsAddedTwice() {
        var scanned = game()
        scanned.jerseyNumbers = ["7"]
        scanned.batterIds = ["scan-1"]
        scanned.hitterIdByBatterId = ["scan-1": "h-c"]
        let theirs = [R.player("c", jersey: "7", hitter: "h-c"), R.player("e", jersey: "8", hitter: "h-e")]
        let filled = NewGameLineup.fill(scanned, rosters: [[], theirs], archivedPitcherIds: [], makeId: R.sequentialIds())
        XCTAssertEqual(filled.jerseyNumbers, ["7", "8"])
        XCTAssertEqual(filled.batterIds, ["scan-1", "cell-1"])
    }

    func testABareNumberAlreadyInTheLineupStandsForThatPlayer() {
        var copied = game()
        copied.jerseyNumbers = ["12"]
        copied.batterIds = ["old-1"]
        let ours = [R.player("a", jersey: "12", hitter: "h-a"), R.player("b", jersey: "5", hitter: "h-b")]
        let filled = NewGameLineup.fill(copied, rosters: [ours], archivedPitcherIds: [], makeId: R.sequentialIds())
        XCTAssertEqual(filled.jerseyNumbers, ["12", "5"])
    }

    func testTheSamePlayerOnBothRostersGoesInOnce() {
        let kid = R.player("a", jersey: "1", hitter: "h-a")
        let filled = NewGameLineup.fill(game(), rosters: [[kid], [kid]], archivedPitcherIds: [], makeId: R.sequentialIds())
        XCTAssertEqual(filled.jerseyNumbers, ["1"])
    }

    /// The bug a real new game hit (2026-11-29): `saveGame` emptied a new
    /// game's numbers, so everyone landed on the bench.
    func testSavingANewGameKeepsItsLineup() {
        let ours = [R.player("a", jersey: "3", hitter: "h-a"), R.player("b", jersey: "12", hitter: "h-b")]
        let filled = NewGameLineup.fill(game(), rosters: [ours], archivedPitcherIds: [], makeId: R.sequentialIds())
        XCTAssertNil(filled.id, "a new game")
        let saved = AuthManager.gameForSave(filled, documentId: "doc-1")
        XCTAssertEqual(saved.id, "doc-1")
        XCTAssertEqual(saved.jerseyNumbers, ["3", "12"])
        XCTAssertEqual(saved.batterIds, ["cell-1", "cell-2"])
        XCTAssertEqual(saved.hitterIdByBatterId, ["cell-1": "h-a", "cell-2": "h-b"])
    }

    func testTheLineupSheetOpensOnlyOnTheFirstOpen() {
        let defaults = UserDefaults(suiteName: "NewGameLineupTests")!
        defaults.removePersistentDomain(forName: "NewGameLineupTests")
        XCTAssertFalse(NewGameLineup.takeOpensLineup(gameId: "g1", defaults: defaults))
        NewGameLineup.markOpensLineup(gameId: "g1", defaults: defaults)
        XCTAssertTrue(NewGameLineup.takeOpensLineup(gameId: "g1", defaults: defaults))
        XCTAssertFalse(NewGameLineup.takeOpensLineup(gameId: "g1", defaults: defaults))
    }
}

// MARK: - 5. The game's pitcher picker

final class PitcherPickerScopeTests: XCTestCase {
    private let reds = R.team("reds", "Reds")
    private let hawks = R.team("hawks", "Hawks")

    private func row(_ id: String, team: Team, pitches: Bool) -> PlayerDirectoryRow {
        let tp = R.player(id, pitcher: "p-\(id)", hitter: "h-\(id)", positions: pitches ? [.pitcher] : [.first])
        let rows = PlayerDirectory.rows(rosterEntries: [PlayerRosterEntry(teamPlayer: tp, team: team)], pitchers: [])
        return rows[0]
    }

    private var rows: [PlayerDirectoryRow] {
        [row("a", team: reds, pitches: true), row("b", team: reds, pitches: false), row("c", team: hawks, pitches: true)]
    }

    func testPitchersAreThisTeamsPitchersOnly() {
        XCTAssertEqual(PitcherPickerScope.teamPitchers.rows(rows, teamId: "reds").map(\.pitcherId), ["p-a"])
    }

    func testPlayersAreEveryoneOnThisTeam() {
        XCTAssertEqual(Set(PitcherPickerScope.teamPlayers.rows(rows, teamId: "reds").compactMap(\.pitcherId)), ["p-a", "p-b"])
    }

    func testAllTeamsPlayersIsEveryone() {
        XCTAssertEqual(PitcherPickerScope.allTeams.rows(rows, teamId: "reds").count, 3)
    }

    func testNoTeamSetMeansNobodyInTheTeamScopes() {
        XCTAssertTrue(PitcherPickerScope.teamPitchers.rows(rows, teamId: nil).isEmpty)
        XCTAssertTrue(PitcherPickerScope.teamPlayers.rows(rows, teamId: nil).isEmpty)
        XCTAssertEqual(PitcherPickerScope.initial(rows, teamId: nil), .allTeams)
    }

    func testOpensOnPitchersElsePlayers() {
        XCTAssertEqual(PitcherPickerScope.initial(rows, teamId: "reds"), .teamPitchers)
        let noPitchers = [row("b", team: reds, pitches: false)]
        XCTAssertEqual(PitcherPickerScope.initial(noPitchers, teamId: "reds"), .teamPlayers)
    }
}

// MARK: - 5. A player at P is the pitcher, through a side switch

final class PitcherAtPositionTests: XCTestCase {
    private let cellA = UUID(), cellB = UUID(), cellC = UUID()

    func testOnlyACellNewlyAtPCounts() {
        XCTAssertEqual(PitcherPositionRule.newPitcherCells(old: [:], new: [cellA: "P", cellB: "SS"]), [cellA])
        XCTAssertEqual(PitcherPositionRule.newPitcherCells(old: [cellA: "P"], new: [cellA: "P", cellB: "SS"]), [])
        XCTAssertEqual(PitcherPositionRule.newPitcherCells(old: [cellA: "P"], new: [cellB: "P"]), [cellB])
    }

    func testCellAtPIsPerTeam() {
        let positions = [cellA: "P", cellC: "P", cellB: "C"]
        XCTAssertEqual(PitcherPositionRule.cellAtP(in: positions, teamCellIds: [cellA, cellB]), cellA)
        XCTAssertEqual(PitcherPositionRule.cellAtP(in: positions, teamCellIds: [cellC]), cellC)
        XCTAssertNil(PitcherPositionRule.cellAtP(in: positions, teamCellIds: [cellB]))
    }

    func testAChosenPitcherBelongsToTheirSideWhateverTheRosters() {
        // A sub from another team picked for the away side: not on the away
        // roster, so the plain rule would put them on Home - and a side
        // switch dropped them.
        let away: Set<String> = ["p-away"]
        XCTAssertFalse(SideScope.pitcher("p-sub", belongsTo: .away, awayPitcherIds: away))
        XCTAssertTrue(SideScope.pitcher("p-sub", belongsTo: .away, awayPitcherIds: away, chosen: [.away: ["p-sub"]]))
        XCTAssertFalse(SideScope.pitcher("p-sub", belongsTo: .home, awayPitcherIds: away, chosen: [.away: ["p-sub"]]))
        // Everyone else keeps the plain rule.
        XCTAssertTrue(SideScope.pitcher("p-away", belongsTo: .away, awayPitcherIds: away, chosen: [.away: ["p-sub"]]))
        XCTAssertTrue(SideScope.pitcher("p-home", belongsTo: .home, awayPitcherIds: away, chosen: [.away: ["p-sub"]]))
    }

    func testChoosingForOneSideTakesThemOffTheOther() {
        var memory = TrackerSelectionMemory()
        memory.choosePitcher("p-sub", for: .home)
        memory.choosePitcher("p-sub", for: .away)
        XCTAssertEqual(memory.chosenPitchers[.away], ["p-sub"])
        XCTAssertEqual(memory.chosenPitchers[.home] ?? [], [])
    }

    func testEachSidesPitcherSurvivesASwitchAndBack() throws {
        // The side switch reads each side's own pitcher back from memory;
        // with the chosen list, a sub still passes the side check.
        var memory = TrackerSelectionMemory()
        memory.setPitcher("p-home", for: .home)
        memory.choosePitcher("p-sub", for: .away)
        memory.setPitcher("p-sub", for: .away)
        let decoded = try JSONDecoder().decode(TrackerSelectionMemory.self, from: JSONEncoder().encode(memory))
        for side in [GameSide.away, .home, .away] {
            let pid = try XCTUnwrap(decoded.pitcherId(for: side))
            XCTAssertTrue(SideScope.pitcher(pid, belongsTo: side, awayPitcherIds: [], chosen: decoded.chosenPitchers),
                          "\(side) keeps \(pid)")
        }
    }

    func testOldMemoriesWithoutChosenPitchersStillLoad() throws {
        let old = #"{"pitchingSide":"home","sides":{"home":{"pitcherId":"p1"}}}"#
        let memory = try JSONDecoder().decode(TrackerSelectionMemory.self, from: Data(old.utf8))
        XCTAssertEqual(memory.pitcherId(for: .home), "p1")
        XCTAssertTrue(memory.chosenPitchers.isEmpty)
    }
}

// MARK: - 7. Fielded by hints

final class FieldingSuggestionTests: XCTestCase {
    func testTheNearestPositionToTheTap() {
        for position in FieldingPlay.positions {
            XCTAssertEqual(FieldingSuggestion.fielder(nearest: R.tap(at: position)), position)
        }
        XCTAssertEqual(FieldingSuggestion.fielder(nearest: CGPoint(x: 0.5, y: 0.2)), "CF", "deep center")
        XCTAssertNil(FieldingSuggestion.fielder(nearest: nil))
    }

    func testGroundOutIsTheFielderThenFirst() {
        let slots = [R.slot(FieldingPlay.batterKey)]
        XCTAssertEqual(FieldingSuggestion.outs(slots: slots, fielder: "SS", descriptor: "Grounder"), ["batter": ["SS", "1B"]])
        XCTAssertEqual(FieldingSuggestion.outs(slots: slots, fielder: "P", descriptor: "Bunt"), ["batter": ["P", "1B"]])
        XCTAssertEqual(FieldingSuggestion.outs(slots: slots, fielder: "1B", descriptor: "Grounder"), ["batter": ["1B"]], "3U")
    }

    func testACaughtBallIsTheFielderAlone() {
        let slots = [R.slot(FieldingPlay.batterKey)]
        for descriptor in ["Fly", "Line", "Pop"] {
            XCTAssertEqual(FieldingSuggestion.outs(slots: slots, fielder: "CF", descriptor: descriptor), ["batter": ["CF"]])
        }
    }

    func testAForceAtSecondGoesToWhoeverCovers() {
        let slots = [R.slot("1")]
        XCTAssertEqual(FieldingSuggestion.outs(slots: slots, fielder: "SS", descriptor: "Grounder"), ["1": ["SS", "2B"]], "6-4")
        XCTAssertEqual(FieldingSuggestion.outs(slots: slots, fielder: "2B", descriptor: "Grounder"), ["1": ["2B", "SS"]], "4-6")
        XCTAssertEqual(FieldingSuggestion.outs(slots: [R.slot("2")], fielder: "SS", descriptor: "Grounder"), ["2": ["SS", "3B"]])
        XCTAssertEqual(FieldingSuggestion.outs(slots: [R.slot("3")], fielder: "3B", descriptor: "Grounder"), ["3": ["3B", "C"]])
    }

    func testADoublePlayTurnsThroughThePivot() {
        // Sheet order: lead runner first, batter last.
        let slots = [R.slot("1"), R.slot(FieldingPlay.batterKey)]
        XCTAssertEqual(FieldingSuggestion.outs(slots: slots, fielder: "SS", descriptor: "Grounder"),
                       ["1": ["SS", "2B"], "batter": ["2B", "1B"]], "6-4-3")
    }

    func testADoubledOffRunnerAfterACatch() {
        let slots = [R.slot("1"), R.slot(FieldingPlay.batterKey)]
        XCTAssertEqual(FieldingSuggestion.outs(slots: slots, fielder: "CF", descriptor: "Fly"),
                       ["1": ["CF", "1B"], "batter": ["CF"]])
    }

    func testNoFielderNoHint() {
        XCTAssertTrue(FieldingSuggestion.outs(slots: [R.slot(FieldingPlay.batterKey)], fielder: nil, descriptor: "Fly").isEmpty)
        XCTAssertTrue(FieldingSuggestion.outs(slots: [R.slot(FieldingPlay.batterKey)], fielder: "DH", descriptor: "Fly").isEmpty)
    }

    func testTheErrorHintIsTheNearestFielderOnlyWhenThereIsAnError() {
        XCTAssertEqual(FieldingSuggestion.errors(showsErrors: true, fielder: "SS"), ["SS"])
        XCTAssertEqual(FieldingSuggestion.errors(showsErrors: false, fielder: "SS"), [])
    }
}
