//
//  LastLiveCardTests.swift
//  PitchMarkTests
//
//  Home's Last / Live tile rules (2026-11-30, LastLive.swift): state
//  priority, loading / empty / load failure, several live games, stale
//  unfinished games, scheduled games, missing data, games that aren't
//  this coach's (view-only / joined / another account), account changes,
//  the start-time stamp and elapsed time after a relaunch.
//

import XCTest
import FirebaseFirestore
@testable import PitchMark

final class LastLiveCardTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let me = "coach-1"
    private func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    private func game(_ id: String, opponent: String = "Hawks", us: Int = 0, them: Int = 0, inning: Int = 1,
                      date: Date? = nil, moved: Date? = nil, startedAt: Date? = nil,
                      owner: String? = "coach-1", archived: Bool = false) -> Game {
        var g = Game(id: id, opponent: opponent, date: date ?? now, jerseyNumbers: [])
        g.us = us
        g.them = them
        g.inning = inning
        g.progressUpdatedAt = moved
        g.startedAt = startedAt
        if let owner { g.participants = [owner: true] }
        if archived { g.archivedAt = now }
        return g
    }

    private func state(_ games: [Game], open: String? = nil, uid: String? = "coach-1",
                       load: LastLiveCard.Load = .confirmed,
                       scheduled: [LastLiveCard.ScheduledFinal] = []) -> LastLiveCard.State {
        LastLiveCard.state(games: games, openGameId: open, uid: uid, load: load, now: now, scheduledFinals: scheduled)
    }

    // MARK: Priority

    func testLiveBeatsLast() {
        let finished = game("old", us: 6, them: 2, date: ago(2000), moved: ago(1900))
        let playing = game("now", us: 1, them: 0, moved: ago(5), startedAt: ago(40))
        guard case .live(let live) = state([finished, playing], open: "now") else { return XCTFail("LIVE") }
        XCTAssertEqual(live.gameId, "now")
        XCTAssertEqual(live.startedAt, ago(40))
        XCTAssertTrue(live.isConfirmed)
    }

    func testWithNoLiveGameTheMostRecentlyPlayedIsLast() {
        let older = game("a", us: 3, them: 3, date: ago(5000), moved: ago(4900))
        let newer = game("b", us: 2, them: 5, date: ago(3000), moved: ago(2900))
        guard case .last(let last) = state([older, newer]) else { return XCTFail("LAST") }
        XCTAssertEqual(last.gameId, "b")
        XCTAssertEqual(last.result, .loss)
        XCTAssertEqual(state([older]), .last(.init(gameId: "a", opponent: "Hawks", us: 3, them: 3, date: ago(5000), result: .tie)))
    }

    func testAGameThatIsntOpenHereIsNeverLive() {
        let playing = game("now", us: 1, moved: ago(5))
        guard case .last(let last) = state([playing], open: nil) else { return XCTFail("not open = LAST") }
        XCTAssertEqual(last.gameId, "now")
    }

    // MARK: Empty, loading, failure

    func testNothingPlayedIsEmptyOnceLoaded() {
        XCTAssertEqual(state([]), .empty)
        XCTAssertEqual(state([], load: .cached), .empty)
    }

    func testNeverEmptyWhileLoading() {
        XCTAssertEqual(state([], load: .notStarted), .loading)
        XCTAssertEqual(state([], load: .loading), .loading)
        XCTAssertEqual(state([game("sched", date: now.addingTimeInterval(86_400))], load: .loading), .loading,
                       "a cache with only a scheduled game may still be missing what the server has")
        // A game to show is shown even while loading.
        guard case .last = state([game("a", us: 1, moved: ago(100))], load: .loading) else { return XCTFail() }
    }

    func testALoadFailureKeepsWhatWasSavedButNotAsConfirmedLive() {
        let playing = game("now", us: 2, them: 1, moved: ago(10), startedAt: ago(30))
        guard case .live(let live) = state([playing], open: "now", load: .failed) else { return XCTFail() }
        XCTAssertFalse(live.isConfirmed, "shown, never as confirmed live")
        guard case .live(let cached) = state([playing], open: "now", load: .cached) else { return XCTFail() }
        XCTAssertFalse(cached.isConfirmed, "cache alone isn't confirmed either")
        XCTAssertEqual(state([], load: .failed), .empty, "nothing saved and the load failed")
    }

    func testALaterCacheReadNeverDowngradesTheServersAnswer() {
        XCTAssertEqual(LastLiveCard.nextLoad(from: .confirmed, to: .cached), .confirmed)
        XCTAssertEqual(LastLiveCard.nextLoad(from: .cached, to: .confirmed), .confirmed)
        XCTAssertEqual(LastLiveCard.nextLoad(from: .confirmed, to: .loading), .loading, "a refresh starts over")
        XCTAssertEqual(LastLiveCard.nextLoad(from: .loading, to: .failed), .failed)
    }

    // MARK: Several live, stale, scheduled

    func testSeveralLiveGamesShowTheOneThatMovedLast() {
        // Only one game can be open on a phone today; the rule still picks
        // the most recent activity among live candidates.
        var a = game("a", us: 1, moved: ago(30))
        var b = game("b", us: 2, moved: ago(5))
        a.id = "same"
        b.id = "same"
        guard case .live(let live) = state([a, b], open: "same") else { return XCTFail() }
        XCTAssertEqual(live.us, 2)
    }

    func testAnOldUnfinishedGameDoesntStayLive() {
        let stale = game("open", us: 4, them: 4, moved: ago(4 * 60 + 1), startedAt: ago(6 * 60))
        guard case .last(let last) = state([stale], open: "open") else { return XCTFail("stale = LAST") }
        XCTAssertEqual(last.gameId, "open")
        let fresh = game("open", us: 4, them: 4, moved: ago(4 * 60 - 1), startedAt: ago(6 * 60))
        guard case .live = state([fresh], open: "open") else { return XCTFail("inside 4h = LIVE") }
    }

    func testScheduledGamesNeverCountAsLastOrLive() {
        let upcoming = game("sched", date: now.addingTimeInterval(86_400))
        let openedNotPlayed = game("opened", moved: ago(1))   // opening stamps progressUpdatedAt only
        XCTAssertEqual(state([upcoming, openedNotPlayed], open: "opened"), .empty)
        XCTAssertFalse(LastLiveCard.hasStarted(openedNotPlayed))
        XCTAssertTrue(LastLiveCard.hasStarted(game("x", inning: 2)))
        XCTAssertTrue(LastLiveCard.hasStarted(game("y", startedAt: ago(5))))
    }

    func testArchivedGamesAreLeftOut() {
        XCTAssertEqual(state([game("a", us: 3, moved: ago(100), archived: true)]), .empty)
    }

    // MARK: Missing data

    func testMissingOpponentAndIdAreSafe() {
        guard case .last(let last) = state([game("a", opponent: "   ", us: 1, moved: ago(50))]) else { return XCTFail() }
        XCTAssertEqual(last.opponent, "Opponent")
        var noId = game("a", us: 1, moved: ago(50))
        noId.id = nil
        XCTAssertEqual(state([noId]), .empty, "a game not yet saved has nothing to open")
        guard case .live(let live) = state([game("z", us: 1, inning: 0, moved: ago(1))], open: "z") else { return XCTFail() }
        XCTAssertEqual(live.inning, 1, "never 'Inn 0'")
        XCTAssertNil(live.startedAt, "no saved start - no timer")
    }

    // MARK: Whose games

    func testAGameThatIsntThisCoachsIsNeverShown() {
        // Another coach's game (a joined room's, or view-only) - not on the
        // card, so it can never hand out scoring controls.
        let theirs = game("theirs", us: 9, moved: ago(5), owner: "coach-2")
        XCTAssertEqual(state([theirs], open: "theirs"), .empty)
        let older = game("old", us: 1, moved: ago(10), owner: nil)   // saved before participants existed
        guard case .last = state([older]) else { return XCTFail("an older own game still shows") }
    }

    func testAnAccountChangeShowsNothingFromTheOldAccount() {
        let previous = game("p", us: 5, moved: ago(5), owner: "coach-1")
        XCTAssertEqual(state([previous], open: "p", uid: "coach-9"), .empty,
                       "the old account's list, before it's replaced, is ignored")
        XCTAssertEqual(state([], uid: "coach-9", load: .notStarted), .loading,
                       "after the reset the new account's list is awaited, not 'No games yet'")
    }

    // MARK: Finals entered on the schedule (2026-12-01)

    private func scheduledFinal(_ id: String, _ ours: Int, _ theirs: Int, date: Date, entered: Date? = nil)
        -> LastLiveCard.ScheduledFinal {
        LastLiveCard.ScheduledFinal(id: id, opponent: "Storm", final: FinalScore(ours: ours, theirs: theirs),
                                    date: date, finalizedAt: entered)
    }

    func testAFinalOnTheScheduleIsLastWhenNothingWasTracked() {
        let state = LastLiveCard.state(games: [], openGameId: nil, uid: me, load: .confirmed, now: now,
                                       scheduledFinals: [scheduledFinal("s", 4, 1, date: ago(1500))])
        XCTAssertEqual(state, .last(.init(gameId: "s", opponent: "Storm", us: 4, them: 1, date: ago(1500),
                                          result: .win, isScheduled: true)))
    }

    func testTheMoreRecentOfATrackedGameAndAScheduleFinalIsLast() {
        let tracked = game("t", us: 2, them: 3, date: ago(3000), moved: ago(2900))
        let newer = scheduledFinal("s", 4, 1, date: ago(1500), entered: ago(1400))
        guard case .last(let a) = state([tracked], uid: me, load: .confirmed, scheduled: [newer]) else { return XCTFail() }
        XCTAssertEqual(a.gameId, "s")
        let older = scheduledFinal("s", 4, 1, date: ago(5000), entered: ago(4900))
        guard case .last(let b) = state([tracked], uid: me, load: .confirmed, scheduled: [older]) else { return XCTFail() }
        XCTAssertEqual(b.gameId, "t")
        XCTAssertFalse(b.isScheduled)
    }

    func testLiveBeatsAScheduleFinalAndAFutureOneNeverCounts() {
        let playing = game("now", us: 1, moved: ago(5), startedAt: ago(30))
        guard case .live = state([playing], open: "now", uid: me, load: .confirmed,
                                 scheduled: [scheduledFinal("s", 9, 0, date: ago(100), entered: ago(1))]) else {
            return XCTFail("LIVE first")
        }
        XCTAssertEqual(state([], uid: me, load: .confirmed,
                             scheduled: [scheduledFinal("f", 1, 0, date: now.addingTimeInterval(86_400))]), .empty,
                       "a game that hasn't happened yet")
    }

    // MARK: Start time and the timer

    func testTheStartIsStampedOnceWithRealPlayOnly() {
        XCTAssertFalse(LastLiveCard.shouldStampStart(alreadyStarted: nil, balls: 0, strikes: 0, us: 0, them: 0,
                                                     hits: 0, walks: 0, inning: 1, pitchCount: 0), "just opened")
        XCTAssertTrue(LastLiveCard.shouldStampStart(alreadyStarted: nil, balls: 1, strikes: 0, us: 0, them: 0,
                                                    hits: 0, walks: 0, inning: 1, pitchCount: 1))
        XCTAssertFalse(LastLiveCard.shouldStampStart(alreadyStarted: ago(30), balls: 1, strikes: 0, us: 0, them: 0,
                                                     hits: 0, walks: 0, inning: 1, pitchCount: 1), "never moved")
    }

    func testElapsedTimeComesFromTheSavedStartSoItSurvivesARelaunch() {
        let start = ago(65)
        XCTAssertEqual(LastLiveCard.elapsedText(since: start, now: now), "1:05")
        // A relaunch an hour later: same saved start, later clock - no
        // counter to reset.
        XCTAssertEqual(LastLiveCard.elapsedText(since: start, now: now.addingTimeInterval(3600)), "2:05")
        XCTAssertNil(LastLiveCard.elapsedText(since: nil, now: now), "no start, no timer")
        XCTAssertEqual(LastLiveCard.elapsedText(since: now.addingTimeInterval(120), now: now), "0:00", "clock skew never negative")
        XCTAssertEqual(LastLiveCard.elapsedSpoken(since: start, now: now), "1 hour 5 minutes elapsed")
        XCTAssertEqual(LastLiveCard.elapsedSpoken(since: ago(1), now: now), "1 minute elapsed")
    }

    func testStartedAtSurvivesSaveAndLoadAndOldGamesLoadWithout() throws {
        // The same encoder/decoder the app's saveGame / loadGames use.
        var g = game("a", startedAt: Date(timeIntervalSince1970: 1_799_990_000))
        g.id = nil
        var data = try Firestore.Encoder().encode(g)
        XCTAssertNotNil(data["startedAt"])
        XCTAssertEqual(try Firestore.Decoder().decode(Game.self, from: data, in: Firestore.firestore().document("users/u/games/a")).startedAt, g.startedAt)
        data.removeValue(forKey: "startedAt")
        XCTAssertNil(try Firestore.Decoder().decode(Game.self, from: data, in: Firestore.firestore().document("users/u/games/a")).startedAt,
                     "games saved before the field load fine")
    }
}
