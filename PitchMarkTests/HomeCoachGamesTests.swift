//
//  HomeCoachGamesTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-10 (C1-C5): a joined team's coach's tracked games on a
//  family's Home Games list (HomeGameList.coachOnly / .coach).
//

import XCTest
@testable import PitchMark

final class HomeCoachGamesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    private var reds: Team {
        var t = Team(name: "Reds", createdByUid: "coach")
        t.id = "reds"
        return t
    }

    private func game(_ id: String, at offset: TimeInterval, scheduled: String? = nil) -> Game {
        var g = Game(id: id, opponent: "Hawks", date: now.addingTimeInterval(offset), jerseyNumbers: [])
        g.teamId = "reds"
        g.scheduledGameId = scheduled
        return g
    }

    private func coach(_ game: Game, team: Team? = nil) -> HomeGameList.CoachGame {
        HomeGameList.CoachGame(team: team ?? reds, game: game)
    }

    // C1
    func testACoachGameWithNoScheduleEntryIsListedWithItsFinal() {
        var hawks = game("hawks", at: -11 * day)
        hawks.finalUs = 14
        hawks.finalThem = 5
        hawks.finalizedAt = now
        let mine = [game("mine", at: -5 * day)]
        let parts = HomeGameList.items(tracked: mine, scheduled: [], coachGames: [coach(hawks)], now: now)
        XCTAssertEqual(parts.past.map(\.id), ["g-mine", "c-hawks"], "by date, most recent first")
        let final = HomeGameList.shownFinal(parts.past[1])
        XCTAssertEqual(final?.ours, 14)
        XCTAssertEqual(final?.theirs, 5)
    }

    // C2
    func testACoachGameWhoseEntryIsListedShowsOnce() {
        let single = TeamScheduledGame(id: "legacy-entry", teamId: "reds", kind: .game,
                                       time: now.addingTimeInterval(-day), opponent: "Legacy")
        let entries = TeamSchedule.entries(tourneys: [], singles: [single])
        let parts = HomeGameList.items(tracked: [], scheduled: entries,
                                       coachGames: [coach(game("legacy", at: -day, scheduled: "legacy-entry"))], now: now)
        XCTAssertEqual(parts.past.map(\.id), ["s-legacy-entry"], "the entry row stays; the coach's game isn't added")
    }

    // C3
    func testACoachGameYouAlsoTrackedShowsYoursOnly() {
        let mine = game("mine", at: -5 * day, scheduled: "sycos-entry")
        let theirs = game("theirs", at: -5 * day, scheduled: "sycos-entry")
        let sameDay = game("sameDay", at: -5 * day)   // no entry: a different game
        let parts = HomeGameList.items(tracked: [mine], scheduled: [],
                                       coachGames: [coach(theirs), coach(sameDay)], now: now)
        XCTAssertEqual(Set(parts.past.map(\.id)), ["g-mine", "c-sameDay"],
                       "paired by schedule entry only, never by date")
    }

    // C4
    func testOnceEachAndNeverArchived() {
        var blues = Team(name: "Blues", createdByUid: "coach")
        blues.id = "blues"
        var both = game("both", at: -day)
        both.awayTeamId = "blues"
        var archived = game("archived", at: -2 * day)
        archived.archivedAt = now
        let parts = HomeGameList.items(tracked: [], scheduled: [],
                                       coachGames: [coach(both), coach(both, team: blues), coach(archived)], now: now)
        XCTAssertEqual(parts.past.map(\.id), ["c-both"])
    }

    // C5
    func testACoachGameOpensItsCardOnly() {
        let past = HomeGameList.Item.coach(game("past", at: -day), team: reds)
        let today = HomeGameList.Item.coach(game("today", at: -60), team: reds)
        XCTAssertTrue(HomeGameList.opensCard(past, now: now))
        XCTAssertTrue(HomeGameList.opensCard(today, now: now), "never the tracker - it's the coach's game")
        XCTAssertFalse(HomeGameList.opensSummary(past, now: now), "its own view, not the past-game card")
        XCTAssertFalse(past.canceled)
    }
}
