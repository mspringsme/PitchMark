//
//  ScheduleAndPlayersTests.swift
//  PitchMarkTests
//
//  Approved 2026-11-30: practices and events on the schedule (merge by
//  date, never tracked, save -> load), Home's Next tile, and the Players
//  list's stats hub.
//

import XCTest
import FirebaseFirestore
@testable import PitchMark

final class TeamEventScheduleTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ hours: Double) -> Date { now.addingTimeInterval(hours * 3600) }

    private func entry(_ id: String, _ time: Date, canceled: Bool = false) -> TeamSchedule.Entry {
        var single = TeamScheduledGame(id: id, teamId: "reds", time: time, opponent: "Hawks")
        single.canceled = canceled
        return TeamSchedule.entries(tourneys: [], singles: [single])[0]
    }

    func testEventsMergeWithGamesByDateOnTheTeamSchedule() {
        let practice = TeamEvent(id: "p1", teamId: "reds", start: at(30))
        let parts = TeamScheduleRows.split(entries: [entry("g1", at(50)), entry("g0", at(-100))],
                                           events: [practice, TeamEvent(id: "p0", teamId: "reds", start: at(-30))],
                                           now: now)
        XCTAssertEqual(parts.upcoming.map(\.id), ["e-p1", "g-g1"], "soonest first, practice before the game")
        XCTAssertEqual(parts.past.map(\.id), ["e-p0", "g-g0"], "most recent first")
    }

    func testEventsJoinHomesGamesListAsEventsNeverAsGames() {
        let practice = TeamEvent(id: "p1", teamId: "reds", start: at(5))
        let listed = HomeGameList.items(tracked: [], scheduled: [entry("g1", at(10))], events: [practice, practice], now: now)
        XCTAssertEqual(listed.upcoming.map(\.id), ["e-p1", "s-g1"], "by date, the practice once")
        guard case .event(let event) = listed.upcoming[0] else { return XCTFail("an event, not a game") }
        XCTAssertEqual(event.id, "p1")
        XCTAssertTrue(listed.upcoming[0].isEvent)
        XCTAssertTrue(HomeGameList.opensCard(listed.upcoming[0], now: now), "opens its card, never the tracker")
    }

    func testATitledEventSaysWhatKindUnderneath() {
        var photos = TeamEvent(teamId: "reds", kind: .other, title: "Team photos", start: at(1))
        XCTAssertEqual(photos.displayTitle, "Team photos")
        XCTAssertEqual(HomeGameList.Item.event(photos).detail, "Event")
        photos.title = "  "
        XCTAssertEqual(photos.displayTitle, "Event")
        XCTAssertNil(HomeGameList.Item.event(photos).detail, "an untitled one is already called that")
    }

    func testSaveThenLoadKeepsEverything() throws {
        var event = TeamEvent(id: "p1", teamId: "reds", kind: .practice, title: "Hitting", start: at(2), end: at(3.5))
        event.place = TourneyPlace(name: "Lions Park", address: "1 Main St", latitude: 40.1, longitude: -105.2)
        event.spot = "Cage 2"
        event.notes = "Bring helmets"
        event.canceled = true
        let loaded = try XCTUnwrap(TeamEvent(id: "p1", firestoreData: event.firestoreData))
        XCTAssertEqual(loaded, event)

        var noEnd = event
        noEnd.end = nil
        XCTAssertNil(TeamEvent(id: "p1", firestoreData: noEnd.firestoreData)?.end, "an open end stays open")
        XCTAssertNil(TeamEvent(id: "x", firestoreData: ["kind": "practice"]), "no team or start = not an event")
    }

    func testEndTimeText() {
        let event = TeamEvent(teamId: "reds", start: at(1), end: at(2.5))
        XCTAssertTrue(event.timeText.contains("–"), event.timeText)
        XCTAssertFalse(TeamEvent(teamId: "reds", start: at(1)).timeText.contains("–"))
    }
}

final class NextUpTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ hours: Double) -> Date { now.addingTimeInterval(hours * 3600) }

    private func scheduled(_ id: String, _ time: Date, canceled: Bool = false) -> HomeGameList.Item {
        var single = TeamScheduledGame(id: id, teamId: "reds", time: time, opponent: "Hawks")
        single.canceled = canceled
        return .scheduled(TeamSchedule.entries(tourneys: [], singles: [single])[0])
    }

    private func practice(_ id: String, _ time: Date, canceled: Bool = false) -> HomeGameList.Item {
        var event = TeamEvent(id: id, teamId: "reds", start: time)
        event.canceled = canceled
        return .event(event)
    }

    func testTheEarliestGameOrPracticeWins() {
        XCTAssertEqual(NextUp.pick([scheduled("g", at(10)), practice("p", at(4))], now: now)?.id, "e-p")
        XCTAssertEqual(NextUp.pick([scheduled("g", at(3)), practice("p", at(4))], now: now)?.id, "s-g")
    }

    func testCanceledOnesAreSkipped() {
        XCTAssertEqual(NextUp.pick([practice("p", at(1), canceled: true), scheduled("g", at(5))], now: now)?.id, "s-g")
    }

    func testOneThatStartedUnderTwoHoursAgoStillCounts() {
        XCTAssertEqual(NextUp.pick([practice("p", at(-1.5)), scheduled("g", at(1))], now: now)?.id, "e-p")
        XCTAssertEqual(NextUp.pick([practice("p", at(-2.5)), scheduled("g", at(1))], now: now)?.id, "s-g",
                       "past the two hours it's done")
    }

    func testNothingScheduled() {
        XCTAssertNil(NextUp.pick([], now: now))
        XCTAssertNil(NextUp.pick([practice("p", at(-5)), scheduled("g", at(2), canceled: true)], now: now))
    }

    func testTheDayLine() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Denver")!
        let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 12))!
        XCTAssertEqual(NextUp.dayText(noon.addingTimeInterval(-600), now: noon, calendar: calendar), "Now")
        XCTAssertEqual(NextUp.dayText(noon.addingTimeInterval(3600), now: noon, calendar: calendar), "Today")
        XCTAssertEqual(NextUp.dayText(noon.addingTimeInterval(86_400), now: noon, calendar: calendar), "Tomorrow")
        XCTAssertNotEqual(NextUp.dayText(noon.addingTimeInterval(3 * 86_400), now: noon, calendar: calendar), "Tomorrow")
    }
}

final class PlayerStatsHubTests: XCTestCase {
    func testWhichStatsAPlayerHas() {
        XCTAssertEqual(PlayerStatsHubRules.sides(canPitch: true, canHit: true), [.pitching, .hitting], "two-way: a switch, pitching first")
        XCTAssertEqual(PlayerStatsHubRules.sides(canPitch: false, canHit: true), [.hitting])
        XCTAssertEqual(PlayerStatsHubRules.sides(canPitch: true, canHit: false), [.pitching])
        XCTAssertEqual(PlayerStatsHubRules.sides(canPitch: false, canHit: false), [])
    }
}

final class EventTeamPickerOrderTests: XCTestCase {
    func testMyTeamsComeFirstInThePracticesTeamPicker() {
        let teams: [TourneyStore.TeamAccess] = [
            .init(id: "z", name: "Zebras", canEdit: true), .init(id: "h", name: "Hawks", canEdit: true),
            .init(id: "r", name: "Reds", canEdit: true), .init(id: "a", name: "Aces", canEdit: true)
        ]
        let groups = TeamPickerOrder.scheduleGroups(teams, mineTeamIds: ["z", "r"])
        XCTAssertEqual(groups.map(\.title), ["My Teams", "Other Teams"])
        XCTAssertEqual(groups[0].teams.map(\.name), ["Reds", "Zebras"])
        XCTAssertEqual(groups[1].teams.map(\.name), ["Aces", "Hawks"])
        XCTAssertEqual(TeamPickerOrder.scheduleGroups(teams, mineTeamIds: nil).first?.teams.map(\.name),
                       ["Aces", "Hawks", "Reds", "Zebras"], "no sides known: one list by name")
    }

    func testANewPracticeStartsOnTheFirstOfMyTeams() {
        let teams: [TourneyStore.TeamAccess] = [.init(id: "a", name: "Aces", canEdit: true), .init(id: "r", name: "Reds", canEdit: true)]
        let first = TeamPickerOrder.scheduleGroups(teams, mineTeamIds: ["r"]).first?.teams.first
        XCTAssertEqual(first?.id, "r", "Reds, not alphabetically-first Aces")
    }
}
