//
//  JoinedTeamRulesTests.swift
//  PitchMarkTests
//
//  A team you were invited to, seen as your own (2026-12-01, approved):
//  listed under My Teams, view only, the creator's games, stats from this
//  team's games.
//

import XCTest
import SwiftUI
@testable import PitchMark

@MainActor
final class JoinedTeamRulesTests: XCTestCase {
    private let me = "family-1"

    private func team(_ id: String, by creator: String) -> Team {
        var team = Team(name: id.capitalized, createdByUid: creator)
        team.id = id
        return team
    }

    private func member(_ roles: [TeamRole]) -> TeamMembership {
        TeamMembership(uid: me, roles: roles, addedByUid: "coach")
    }

    // MARK: My Teams

    func testAJoinedTeamIsListedButYourOwnAndCoachedOnesAreNot() {
        let entries: [(team: Team, membership: TeamMembership)] = [
            (team("mine", by: me), member([.coach])),
            (team("coached", by: "coach"), member([.coach])),
            (team("reds", by: "coach"), member([.parent])),
            (team("hawks", by: "coach2"), member([.assistant]))
        ]
        let joined = JoinedTeamRules.joined(entries, uid: me).compactMap(\.team.id)
        XCTAssertEqual(joined, ["reds", "hawks"], "Family and Scheduler teams; your own and coached ones are already yours")
        XCTAssertEqual(JoinedTeamRules.roleLabel(member([.parent])), "Family")
        XCTAssertEqual(JoinedTeamRules.roleLabel(member([.assistant])), "Scheduler")
    }

    func testOnlyTheCreatorEditsEveryoneElseViews() {
        XCTAssertFalse(JoinedTeamRules.isViewer(team: team("mine", by: me), uid: me))
        XCTAssertTrue(JoinedTeamRules.isViewer(team: team("reds", by: "coach"), uid: me))
        XCTAssertTrue(JoinedTeamRules.isViewer(team: team("reds", by: "coach"), uid: nil), "signed out never edits")
    }

    // MARK: The team's games

    private func game(_ id: String, teamId: String?, away: String? = nil, daysAgo: Double, archived: Bool = false) -> Game {
        var game = Game(opponent: "Opp \(id)", date: Date(timeIntervalSince1970: 1_800_000_000 - daysAgo * 86_400),
                        jerseyNumbers: [])
        game.id = id
        game.teamId = teamId
        game.awayTeamId = away
        if archived { game.archivedAt = Date() }
        return game
    }

    func testTheTeamsGamesAreEitherSideNewestFirstOnceEachArchivedLeftOut() {
        let games = [
            game("old", teamId: "reds", daysAgo: 10),
            game("away", teamId: "other", away: "reds", daysAgo: 5),
            game("new", teamId: "reds", daysAgo: 1),
            game("new", teamId: "reds", daysAgo: 1),           // the same game from both queries
            game("hawks", teamId: "hawks", daysAgo: 2),
            game("gone", teamId: "reds", daysAgo: 3, archived: true)
        ]
        XCTAssertEqual(JoinedTeamRules.teamGames(games, teamId: "reds").compactMap(\.id), ["new", "away", "old"])
    }

    func testARowShowsTheFinalElseTheScoreboardOnceThereIsARun() {
        var played = game("g", teamId: "reds", daysAgo: 1)
        played.us = 3
        played.them = 1
        XCTAssertEqual(JoinedTeamRules.score(of: played), FinalScore(ours: 3, theirs: 1))
        played.finalUs = 5
        played.finalThem = 2
        played.finalizedAt = Date()
        XCTAssertEqual(JoinedTeamRules.score(of: played), FinalScore(ours: 5, theirs: 2), "the final wins")
        XCTAssertNil(JoinedTeamRules.score(of: game("empty", teamId: "reds", daysAgo: 1)))
    }

    // MARK: Stats from the team's games

    private static var clock: TimeInterval = 1_800_000_000

    private func pitch(_ location: String, ball: Bool = false, outcome: String? = nil,
                       pitcher: String, hitter: String?) -> PitchEvent {
        Self.clock += 10
        var e = PitchEvent(
            id: UUID().uuidString, timestamp: Date(timeIntervalSince1970: Self.clock),
            pitch: "Rise", location: location, codes: [],
            isStrike: !ball, isBall: ball, mode: .game, calledPitch: nil,
            batterSide: .right, templateId: nil, strikeSwinging: false, wildPitch: false, passedBall: false,
            strikeLooking: false, outcome: outcome, descriptor: nil, errorOnPlay: false,
            battedBallRegion: nil, battedBallType: nil, battedBallTapX: nil, battedBallTapY: nil,
            gameId: "g1", opponentJersey: "7", opponentBatterId: nil, pitcherId: pitcher
        )
        e.hitterId = hitter
        return e
    }

    func testAPlayersNumbersFromTheTeamsGamesMatchTheSamePitchesInTheirRecord() {
        // Maya bats twice (a single, then a strikeout); Juju pitches; another
        // kid's at-bat is in the same game.
        let maya = [
            pitch("Strike Middle", outcome: "1B", pitcher: "storm-p", hitter: "h-maya"),
            pitch("Strike In", pitcher: "storm-p", hitter: "h-maya"),
            pitch("Strike In", pitcher: "storm-p", hitter: "h-maya"),
            pitch("Strike In", outcome: "K", pitcher: "storm-p", hitter: "h-maya")
        ]
        let other = [pitch("Ball In", ball: true, pitcher: "storm-p", hitter: "h-zoe")]
        let juju = [pitch("Strike Middle", pitcher: "p-juju", hitter: nil),
                    pitch("Ball In", ball: true, pitcher: "p-juju", hitter: nil)]
        let gamePitches = other + maya + juju

        let batted = JoinedTeamRules.batted(gamePitches, hitterIds: ["h-maya"])
        XCTAssertEqual(batted.map(\.identity), maya.map(\.identity))
        XCTAssertEqual(HittingStatLine(events: batted), HittingStatLine(events: maya),
                       "the same line the career record would give for those pitches")

        let pitched = JoinedTeamRules.pitched(gamePitches, pitcherIds: ["p-juju"])
        XCTAssertEqual(pitched.map(\.identity), juju.map(\.identity))
        XCTAssertTrue(JoinedTeamRules.pitched(gamePitches, pitcherIds: ["nobody"]).isEmpty)
    }

    /// Players on a team you're a family on (2026-12-03): "Reds Family",
    /// not a lock and "Another coach's team".
    func testAFamilyTeamsPlayerSaysTeamFamily() {
        XCTAssertEqual(PlayerDirectoryRowView<EmptyView>.familyBadgeText("Reds"), "Reds Family")
        XCTAssertEqual(PlayerDirectoryRowView<EmptyView>.familyBadgeText("  "), "Family")
        XCTAssertEqual(PlayerDirectoryRowView<EmptyView>.familyBadgeText(nil), "Family")
    }

    /// Home's Players starts on My Teams (2026-12-03): your teams and the
    /// ones you joined, not opponents.
    func testPlayersStartOnMyTeams() {
        let filter = PlayerDirectoryFilter.myTeams(mine: ["knights"], joined: ["reds"])
        XCTAssertEqual(filter.teamIds, ["knights", "reds"])
        func row(_ teamId: String) -> PlayerDirectoryRow {
            var team = Team(name: teamId, createdByUid: "x")
            team.id = teamId
            return PlayerDirectoryRow(id: teamId, name: "P \(teamId)", jersey: nil, pitcher: nil, pitcherId: nil,
                                      playerId: nil, hitterId: nil, teams: [team], positions: [],
                                      isStandalonePitcher: false)
        }
        XCTAssertTrue(PlayerDirectory.passes(row("reds"), filter: filter, archivedPitcherIds: []), "a joined team's player")
        XCTAssertTrue(PlayerDirectory.passes(row("knights"), filter: filter, archivedPitcherIds: []))
        XCTAssertFalse(PlayerDirectory.passes(row("hawks"), filter: filter, archivedPitcherIds: []), "an opponent's")
        XCTAssertFalse(PlayerDirectoryFilter.myTeams(mine: [], joined: []).isActive, "no teams yet: everyone")
    }
}
