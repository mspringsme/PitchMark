//
//  GameRecordTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-01: final scores (save/load, old docs without),
//  W/L/T and the running + season team record, which score a row shows
//  (own vs official), finalized games never LIVE and LAST showing the
//  final, and a coach's final reaching the team's schedule but a Family's
//  never.
//

import XCTest
import FirebaseFirestore
@testable import PitchMark

final class GameRecordTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func day(_ n: Double) -> Date { t0.addingTimeInterval(n * 86_400) }

    // MARK: Results and the record

    func testResultsAndLabels() {
        XCTAssertEqual(FinalScore(ours: 5, theirs: 3).label, "W 5–3")
        XCTAssertEqual(FinalScore(ours: 2, theirs: 6).result, .loss)
        XCTAssertEqual(FinalScore(ours: 4, theirs: 4).result, .tie)
        XCTAssertEqual(TeamRecord(wins: 6, losses: 2).label, "6-2")
        XCTAssertEqual(TeamRecord(wins: 6, losses: 2, ties: 1).label, "6-2-1")
        XCTAssertNil(GameRecordRules.final(ours: 3, theirs: nil))
        XCTAssertNil(GameRecordRules.final(ours: -1, theirs: 2))
    }

    func testWhatCountsInTheRecord() {
        XCTAssertTrue(GameRecordRules.counts(kind: nil, countsInRecord: nil), "a Game (nil kind) counts")
        XCTAssertTrue(GameRecordRules.counts(kind: .game, countsInRecord: false), "a Game always counts")
        XCTAssertFalse(GameRecordRules.counts(kind: .scrimmage, countsInRecord: true), "a Scrimmage never does")
        XCTAssertTrue(GameRecordRules.counts(kind: .friendly, countsInRecord: true))
        XCTAssertFalse(GameRecordRules.counts(kind: .friendly, countsInRecord: false))
        XCTAssertFalse(GameRecordRules.counts(kind: .friendly, countsInRecord: nil), "a Friendly nobody answered for")
        XCTAssertTrue(GameRecordRules.asksAboutRecord(kind: .friendly))
        XCTAssertFalse(GameRecordRules.asksAboutRecord(kind: .game))
    }

    func testRunningAndSeasonRecordByDate() {
        typealias G = GameRecordRules.Game
        let games = [
            G(id: "c", time: day(3), final: FinalScore(ours: 1, theirs: 1), counts: true, canceled: false),
            G(id: "a", time: day(1), final: FinalScore(ours: 5, theirs: 2), counts: true, canceled: false),
            G(id: "b", time: day(2), final: FinalScore(ours: 0, theirs: 4), counts: true, canceled: false),
            G(id: "scrim", time: day(2.5), final: FinalScore(ours: 9, theirs: 0), counts: false, canceled: false),
            G(id: "rain", time: day(2.6), final: FinalScore(ours: 9, theirs: 0), counts: true, canceled: true),
            G(id: "open", time: day(4), final: nil, counts: true, canceled: false)
        ]
        let record = GameRecordRules.record(games)
        XCTAssertEqual(record.season, TeamRecord(wins: 1, losses: 1, ties: 1))
        XCTAssertEqual(record.after["a"], TeamRecord(wins: 1))
        XCTAssertEqual(record.after["b"], TeamRecord(wins: 1, losses: 1))
        XCTAssertEqual(record.after["c"], TeamRecord(wins: 1, losses: 1, ties: 1))
        XCTAssertNil(record.after["scrim"], "doesn't count")
        XCTAssertNil(record.after["rain"], "canceled")
        XCTAssertNil(record.after["open"], "no final yet")
    }

    func testTheTeamScheduleRecordUsesOfficialScoresAndKinds() {
        var won = TeamScheduledGame(id: "w", teamId: "reds", time: day(1), opponent: "Comets")
        won.ourScore = 5; won.theirScore = 2; won.finalizedAt = day(1)
        var friendlyNo = TeamScheduledGame(id: "f", teamId: "reds", kind: .friendly, time: day(2), opponent: "Pals")
        friendlyNo.ourScore = 0; friendlyNo.theirScore = 9; friendlyNo.finalizedAt = day(2); friendlyNo.countsInRecord = false
        var friendlyYes = TeamScheduledGame(id: "fy", teamId: "reds", kind: .friendly, time: day(3), opponent: "Pals")
        friendlyYes.ourScore = 3; friendlyYes.theirScore = 1; friendlyYes.finalizedAt = day(3); friendlyYes.countsInRecord = true
        var tourney = Tourney(); tourney.teamId = "reds"; tourney.name = "Slam"
        var tg = TourneyGame(time: day(4), opponent: "Lions"); tg.ourScore = 2; tg.theirScore = 7; tg.finalizedAt = day(4)
        tourney.games = [tg]
        let entries = TeamSchedule.entries(tourneys: [tourney], singles: [won, friendlyNo, friendlyYes])
        let record = TeamSchedule.record(entries)
        XCTAssertEqual(record.season, TeamRecord(wins: 2, losses: 1), "won + counted Friendly + tourney loss")
        XCTAssertNil(record.after["f"])
    }

    // MARK: Save and load

    func testFinalsSurviveSaveAndLoadAndOldDocsLoadWithout() throws {
        var game = Game(opponent: "Hawks", date: day(1), jerseyNumbers: [])
        game.finalUs = 5; game.finalThem = 3; game.finalizedAt = day(1); game.countsInRecord = true
        var data = try Firestore.Encoder().encode(game)
        let ref = Firestore.firestore().document("users/u/games/g")
        let loaded = try Firestore.Decoder().decode(Game.self, from: data, in: ref)
        XCTAssertEqual(loaded.finalScore, FinalScore(ours: 5, theirs: 3))
        XCTAssertEqual(loaded.countsInRecord, true)
        for key in ["finalUs", "finalThem", "finalizedAt", "countsInRecord"] { data.removeValue(forKey: key) }
        XCTAssertNil(try Firestore.Decoder().decode(Game.self, from: data, in: ref).finalScore, "older games load fine")

        var single = TeamScheduledGame(id: "s", teamId: "reds", kind: .friendly, time: day(1), opponent: "Pals")
        single.ourScore = 4; single.theirScore = 4; single.finalizedAt = day(1); single.countsInRecord = false
        XCTAssertEqual(TeamScheduledGame(id: "s", firestoreData: single.firestoreData), single)
        var old = single.firestoreData
        for key in ["ourScore", "theirScore", "finalizedAt", "countsInRecord"] { old.removeValue(forKey: key) }
        XCTAssertNil(TeamScheduledGame(id: "s", firestoreData: old)?.officialFinal)

        var tg = TourneyGame(time: day(2), opponent: "Lions", result: "W 7-3")
        tg.ourScore = 7; tg.theirScore = 3; tg.finalizedAt = day(2)
        let back = TourneyGame(firestoreData: tg.firestoreData)
        XCTAssertEqual(back?.officialFinal, FinalScore(ours: 7, theirs: 3))
        XCTAssertEqual(back?.result, "W 7-3", "the old note is kept")
    }

    // MARK: Which score a row shows

    func testARowShowsYourOwnFinalElseTheOfficialOne() {
        var single = TeamScheduledGame(id: "e", teamId: "reds", time: day(1), opponent: "Hawks")
        single.ourScore = 2; single.theirScore = 1; single.finalizedAt = day(1)
        let entry = TeamSchedule.entries(tourneys: [], singles: [single])[0]
        var mine = Game(opponent: "Hawks", date: day(1), jerseyNumbers: [])
        mine.scheduledGameId = "e"
        XCTAssertEqual(HomeGameList.shownFinal(.tracked(mine, entry: entry)), FinalScore(ours: 2, theirs: 1), "official")
        mine.finalUs = 3; mine.finalThem = 1; mine.finalizedAt = day(1)
        XCTAssertEqual(HomeGameList.shownFinal(.tracked(mine, entry: entry)), FinalScore(ours: 3, theirs: 1), "own first")
        XCTAssertEqual(HomeGameList.shownFinal(.scheduled(entry)), FinalScore(ours: 2, theirs: 1))
    }

    func testPastGamesOpenTheirSummaryButTodaysOpenGameStillOpensTheTracker() {
        let now = day(10)
        let today = Game(opponent: "Hawks", date: now.addingTimeInterval(-3600), jerseyNumbers: [])
        XCTAssertFalse(HomeGameList.opensCard(.tracked(today, entry: nil), now: now), "today's game: the tracker")
        var finalized = today
        finalized.finalUs = 1; finalized.finalThem = 0; finalized.finalizedAt = now
        XCTAssertTrue(HomeGameList.opensSummary(.tracked(finalized, entry: nil), now: now))
        let lastWeek = Game(opponent: "Hawks", date: day(3), jerseyNumbers: [])
        XCTAssertTrue(HomeGameList.opensSummary(.tracked(lastWeek, entry: nil), now: now))
        let upcoming = Game(opponent: "Hawks", date: day(11), jerseyNumbers: [])
        XCTAssertTrue(HomeGameList.opensCard(.tracked(upcoming, entry: nil), now: now))
        XCTAssertFalse(HomeGameList.opensSummary(.tracked(upcoming, entry: nil), now: now), "upcoming card, not a summary")
    }

    // MARK: Keeping the scores in step (device report, 2026-12-01)

    func testAfterFinalizingTheScoreboardIsTheFinal() {
        let final = FinalScore(ours: 5, theirs: 3)
        XCTAssertEqual(GameRecordRules.finalFollowingScoreboard(finalized: true, current: final, us: 6, them: 3),
                       FinalScore(ours: 6, theirs: 3), "a run added in the tracker moves the final")
        XCTAssertNil(GameRecordRules.finalFollowingScoreboard(finalized: true, current: final, us: 5, them: 3),
                     "the same score changes nothing")
        XCTAssertNil(GameRecordRules.finalFollowingScoreboard(finalized: false, current: nil, us: 6, them: 3),
                     "before finalizing, the scoreboard is just the scoreboard")
    }

    func testAnOfficialScoreChangeReachesTheCoachsOwnGameButNeverAFamilys() {
        let official = FinalScore(ours: 7, theirs: 2)
        XCTAssertEqual(GameRecordRules.ownFinalFollowingOfficial(own: FinalScore(ours: 5, theirs: 3), official: official,
                                                                 canEditOfficial: true), official, "the coach's game follows")
        XCTAssertEqual(GameRecordRules.ownFinalFollowingOfficial(own: nil, official: official, canEditOfficial: true), official,
                       "even one not finalized yet")
        XCTAssertNil(GameRecordRules.ownFinalFollowingOfficial(own: FinalScore(ours: 5, theirs: 3), official: official,
                                                               canEditOfficial: false), "a Family's own score is theirs")
        XCTAssertNil(GameRecordRules.ownFinalFollowingOfficial(own: official, official: official, canEditOfficial: true))
        XCTAssertNil(GameRecordRules.ownFinalFollowingOfficial(own: FinalScore(ours: 1, theirs: 0), official: nil,
                                                               canEditOfficial: true), "a removed official score leaves yours")
    }

    // MARK: The Last / Live tile

    func testAFinalizedGameIsNeverLiveAndLastShowsItsFinal() {
        let now = day(10)
        var game = Game(id: "g", opponent: "Hawks", date: now, jerseyNumbers: [])
        game.us = 2; game.them = 2
        game.progressUpdatedAt = now.addingTimeInterval(-60)
        game.finalUs = 6; game.finalThem = 2; game.finalizedAt = now
        let state = LastLiveCard.state(games: [game], openGameId: "g", uid: nil, load: .confirmed, now: now)
        guard case .last(let last) = state else { return XCTFail("finalized = LAST, even open: \(state)") }
        XCTAssertEqual(last.us, 6)
        XCTAssertEqual(last.them, 2)
        XCTAssertEqual(last.result, .win)
        var noPlay = Game(id: "q", opponent: "Quick", date: now, jerseyNumbers: [])
        noPlay.finalUs = 1; noPlay.finalThem = 3; noPlay.finalizedAt = now
        guard case .last(let quick) = LastLiveCard.state(games: [noPlay], openGameId: nil, uid: nil, load: .confirmed, now: now)
        else { return XCTFail("a final alone means it was played") }
        XCTAssertEqual(quick.result, .loss)
    }
}

/// The team's official score: the coach / Schedulers write it, a Family
/// never does.
@MainActor
final class OfficialFinalTests: XCTestCase {
    private func store(canEdit: Bool) -> (TourneyStore, TeamSchedule.Entry) {
        let store = TourneyStore(inMemory: true)
        store.startTeams([.init(id: "reds", name: "Reds", canEdit: canEdit)])
        store.saveTeamGame(TeamScheduledGame(id: "e", teamId: "reds", time: Date().addingTimeInterval(-86_400), opponent: "Hawks"))
        return (store, store.schedule(teamId: "reds")[0])
    }

    func testTheCoachsFinalGoesOnTheSchedule() {
        let (store, entry) = store(canEdit: true)
        XCTAssertTrue(store.canFinalize(entry))
        XCTAssertTrue(GameRecordRules.writesOfficial(scheduledGameId: "e", canEditTeam: store.canFinalize(entry)))
        store.setOfficialFinal(FinalScore(ours: 5, theirs: 3), countsInRecord: nil, on: entry)
        XCTAssertEqual(store.schedule(teamId: "reds")[0].officialFinal, FinalScore(ours: 5, theirs: 3))
        store.setOfficialFinal(nil, countsInRecord: nil, on: store.schedule(teamId: "reds")[0])
        XCTAssertNil(store.schedule(teamId: "reds")[0].officialFinal, "and can be removed")
    }

    func testAFamilysFinalNeverReachesTheTeam() {
        let (store, entry) = store(canEdit: false)
        XCTAssertFalse(store.canFinalize(entry))
        XCTAssertFalse(GameRecordRules.writesOfficial(scheduledGameId: "e", canEditTeam: store.canFinalize(entry)))
        XCTAssertFalse(GameRecordRules.writesOfficial(scheduledGameId: nil, canEditTeam: true), "a game not from the schedule")
    }

    func testASharedTourneysGameIsNeverFinalizedHere() {
        let store = TourneyStore(inMemory: true)
        var shared = Tourney(); shared.name = "Classic"
        shared.games = [TourneyGame(time: Date(), opponent: "Bears")]
        store.seedFollowedForUITest([shared])
        let entry = TeamSchedule.entries(tourneys: [], singles: [], followed: store.followedTourneys)[0]
        XCTAssertFalse(store.canFinalize(entry))
    }
}
