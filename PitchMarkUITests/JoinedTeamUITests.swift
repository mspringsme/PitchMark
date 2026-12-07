//
//  JoinedTeamUITests.swift
//  PitchMarkUITests
//
//  A Family member's view of a coach's team (2026-12-01, approved):
//  under My Teams marked Joined, view only, the coach's games with pitch
//  cards + Replay, and stats.
//

import XCTest

@MainActor
final class JoinedTeamUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    func testTheRosterIsViewOnlyWithTheCoachsGamesAndStats() {
        let app = launch(["-UITestJoinedTeam"])
        XCTAssertTrue(app.staticTexts["Juju"].waitForExistence(timeout: 10), "the coach's roster")
        XCTAssertFalse(app.staticTexts["Add Player"].exists, "no Add Player")
        XCTAssertFalse(app.buttons["Add"].exists)

        // Team Batting reads the coach's game: Maya's single.
        app.buttons["team.battingStats"].tap()
        XCTAssertTrue(app.staticTexts["Maya"].waitForExistence(timeout: 8), "Maya's line")
        app.buttons["Done"].firstMatch.tap()

        // A player's own stats.
        let hitting = app.buttons["joinedTeam.hitting"].firstMatch
        XCTAssertTrue(hitting.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["joinedTeam.pitching"].exists)

        // The coach's game, read only, with Replay.
        let game = app.buttons["joinedTeam.game"].firstMatch
        for _ in 0..<6 where !game.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(game.waitForExistence(timeout: 5), "the Games section")
        XCTAssertTrue(game.label.contains("Storm"))
        game.tap()
        let replay = app.buttons["Replay the pitch and the play"].firstMatch
        XCTAssertTrue(replay.waitForExistence(timeout: 8), "pitch cards with Replay")
        replay.tap()
        XCTAssertTrue(app.descendants(matching: .any)["replay.canvas"].waitForExistence(timeout: 8), "the replay sheet")
    }

    /// Pass 1 of the blend (2026-12-02): the parent tracked the same game
    /// (Maya: a single, then a strikeout; the coach only has her single).
    /// Marking Maya as My Kid (♡) makes her line come from the parent's game.
    func testMyPlayersBlendsYourGameForYourChild() {
        // The My Kid note shows once per phone; start every run unseen.
        let app = launch(["-UITestJoinedTeam", "-myKid.explained", "NO"])
        XCTAssertTrue(app.staticTexts["Juju"].waitForExistence(timeout: 10))

        app.buttons["team.battingStats"].tap()
        XCTAssertTrue(app.staticTexts["1.000"].firstMatch.waitForExistence(timeout: 8), "before: the coach's game only")
        app.buttons["Done"].firstMatch.tap()

        // My Kid is the ♡ on her roster row (2026-12-06; was a My Players sheet).
        let heart = app.buttons["roster.myKid.Maya"]
        for _ in 0..<4 where !heart.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(heart.waitForExistence(timeout: 5))
        heart.tap()
        let gotIt = app.buttons["Got It"]
        XCTAssertTrue(gotIt.waitForExistence(timeout: 5), "the first ♡ explains My Kid")
        gotIt.tap()
        XCTAssertEqual(heart.value as? String, "on")
        XCTAssertTrue(app.descendants(matching: .any)["roster.myKidTag"].exists, "the row says My Kid")
        for _ in 0..<4 where !app.buttons["team.battingStats"].isHittable { app.swipeDown(velocity: .slow) }

        app.buttons["team.battingStats"].tap()
        XCTAssertTrue(app.staticTexts[".500"].firstMatch.waitForExistence(timeout: 8),
                      "Maya 1 for 2 from your game, not 1 for 1")
        let note = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Includes 1 game you tracked'")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), "says so")
        app.buttons["Done"].firstMatch.tap()

        let yours = app.descendants(matching: .any)["joinedTeam.yours"].firstMatch
        for _ in 0..<6 where !yours.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(yours.waitForExistence(timeout: 5), "your game is marked Yours")
    }

    func testAJoinedTeamIsUnderMyTeamsAndOpensItsRoster() {
        let app = launch(["-UITestHomeSchedule", "-UITestJoinedTeam"])
        if app.buttons["Skip for Now"].waitForExistence(timeout: 8) { app.buttons["Skip for Now"].tap() }
        if app.buttons["Home"].waitForExistence(timeout: 8) { app.buttons["Home"].tap() }
        let teams = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Teams'")).firstMatch
        for _ in 0..<4 where !teams.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(teams.waitForExistence(timeout: 10))
        teams.tap()

        let row = app.buttons["teams.joined.Reds"].firstMatch
        for _ in 0..<6 where !row.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.waitForExistence(timeout: 8), "listed")
        XCTAssertTrue(row.label.contains("Joined"), "marked Joined")
        let myTeams = app.descendants(matching: .any)["teams.group.My Teams"]
        XCTAssertTrue(myTeams.exists)
        XCTAssertLessThan(myTeams.frame.minY, row.frame.minY, "under My Teams")
        row.tap()
        XCTAssertTrue(app.staticTexts["Juju"].waitForExistence(timeout: 8), "opens the team's roster")
        XCTAssertTrue(app.buttons["joinedTeam.hitting"].firstMatch.exists, "view only, with stats")
    }
}
