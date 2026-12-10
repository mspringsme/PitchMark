//
//  BatterToolsTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-10:
//  B1 the batter list is in batting order, the team at bat first; a bare
//     number can open Spray but not Batting.
//  B2 the heat map's games are only those with this batter's pitches,
//     newest first, starting on the current game when they batted in it,
//     else their most recent.
//

import XCTest
@testable import PitchMark

final class BatterToolsTests: XCTestCase {

    func testTheTeamAtBatComesFirstInOrder() {
        let a = JerseyCell(jerseyNumber: "21"), b = JerseyCell(jerseyNumber: "22"), bare = JerseyCell(jerseyNumber: "9")
        let five = JerseyCell(jerseyNumber: "5")
        let groups = [
            LineupBatterGroup(id: "fielding", title: "Lightning", isBatting: false, cells: [five]),
            LineupBatterGroup(id: "batting", title: "Hawks", isBatting: true, cells: [b, a, bare])
        ]
        let entries = BatterTools.entries(groups: groups,
                                          hitterIdByCell: [a.id: "h21", b.id: "h22", five.id: "h5"],
                                          nameById: [a.id: "Hawk 21"])
        XCTAssertEqual(entries.map(\.jersey), ["22", "21", "9", "5"], "Hawks first, in their batting order")
        XCTAssertEqual(entries[1].label, "#21 Hawk 21")
        XCTAssertFalse(BatterTools.canOpenStats(entries[2]), "a bare number has no stats record")
        XCTAssertTrue(BatterTools.canOpenStats(entries[0]))
    }

    func testABattersGamePitches() {
        let cell = UUID()
        var mine = event(game: "g1"); mine.opponentBatterId = cell.uuidString
        var older = event(game: "g1"); older.opponentJersey = "21"
        var other = event(game: "g1"); other.opponentBatterId = UUID().uuidString; other.opponentJersey = "21"
        XCTAssertEqual(BatterTools.gameEvents([mine, older, other], cellId: cell, jersey: "21").count, 2,
                       "their spot, or their jersey on pitches with no spot")
    }

    func testHeatmapGamesNewestFirstAndTheDefault() {
        var g1 = Game(opponent: "Storm", date: Date(timeIntervalSince1970: 100), jerseyNumbers: []); g1.id = "g1"
        var g2 = Game(opponent: "Legacy", date: Date(timeIntervalSince1970: 300), jerseyNumbers: []); g2.id = "g2"
        var g3 = Game(opponent: "Hawks", date: Date(timeIntervalSince1970: 200), jerseyNumbers: []); g3.id = "g3"
        let games = BatterTools.heatmapGames(eventGameIds: ["g1", "g2", "g2", nil], games: [g1, g2, g3])
        XCTAssertEqual(games.map(\.id), ["g2", "g1"], "only games with their pitches, newest first")
        XCTAssertEqual(BatterTools.defaultHeatmapGame(focusGameId: "g1", games: games), "g1", "the current game")
        XCTAssertEqual(BatterTools.defaultHeatmapGame(focusGameId: "g3", games: games), "g2",
                       "not batted in the current game: their most recent")
        XCTAssertEqual(BatterTools.defaultHeatmapGame(focusGameId: nil, games: games), "g2")
    }

    private func event(game: String) -> PitchEvent {
        PitchEvent(
            id: UUID().uuidString, timestamp: Date(), pitch: "4 Seam", location: "Ball Up", codes: [],
            isStrike: false, isBall: true, mode: .game, calledPitch: nil, batterSide: .right,
            templateId: nil, strikeSwinging: false, wildPitch: false, passedBall: false,
            strikeLooking: false, outcome: nil, descriptor: nil, errorOnPlay: false,
            battedBallRegion: nil, battedBallType: nil, battedBallTapX: nil, battedBallTapY: nil,
            gameId: game, opponentJersey: nil, opponentBatterId: nil, pitcherId: "p"
        )
    }
}
