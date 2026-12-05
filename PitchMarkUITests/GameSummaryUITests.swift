//
//  GameSummaryUITests.swift
//  PitchMarkUITests
//
//  The game summary on the past-game card (2026-12-03, approved):
//  `-UITestGameSummary` gives yesterday's game (LAST) in-memory pitches.
//

import XCTest

@MainActor
final class GameSummaryUITests: XCTestCase {
    func testThePastGameCardShowsTheSummary() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestHomeSchedule", "-UITestLastLive", "-UITestGameSummary"]
        app.launch()
        if app.buttons["Skip for Now"].waitForExistence(timeout: 8) { app.buttons["Skip for Now"].tap() }
        if app.buttons["Home"].waitForExistence(timeout: 8) { app.buttons["Home"].tap() }
        let last = app.buttons["home.lastLive"]
        XCTAssertTrue(last.waitForExistence(timeout: 10))
        last.tap()

        XCTAssertTrue(app.descendants(matching: .any)["summary.lineScore"].waitForExistence(timeout: 10), "the line score")
        let sentence = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Maya' AND label CONTAINS '1st'")).firstMatch
        XCTAssertTrue(sentence.waitForExistence(timeout: 5), "Maya's double, in a sentence")
        let replay = app.buttons["summary.replay"].firstMatch
        for _ in 0..<4 where !replay.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(replay.exists, "with its Replay")
        replay.tap()
        XCTAssertTrue(app.descendants(matching: .any)["replay.canvas"].waitForExistence(timeout: 8), "the replay sheet")
    }

    /// 2026-12-04: the clip whose mark was reviewed into Maya's double.
    func testAKeyPlaysClipAndYourClips() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestHomeSchedule", "-UITestLastLive", "-UITestGameSummary"]
        app.launch()
        if app.buttons["Skip for Now"].waitForExistence(timeout: 8) { app.buttons["Skip for Now"].tap() }
        if app.buttons["Home"].waitForExistence(timeout: 8) { app.buttons["Home"].tap() }
        app.buttons["home.lastLive"].tap()
        let clip = app.buttons["summary.clip"].firstMatch
        XCTAssertTrue(clip.waitForExistence(timeout: 10), "Clip beside Replay")
        let yours = app.buttons["summary.yourClip"].firstMatch
        for _ in 0..<5 where !yours.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(yours.exists, "Your Clips lists it")
        for _ in 0..<5 where !clip.isHittable { app.swipeDown(velocity: .slow) }
        clip.tap()
        XCTAssertTrue(app.navigationBars["Clip"].waitForExistence(timeout: 8), "it opens")
    }

    /// 2026-12-04: Plays & Clips - Maya's play carries its clip; the loose
    /// clip is its own row.
    func testPlaysAndClipsTogether() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestHomeSchedule", "-UITestLastLive", "-UITestGameSummary"]
        app.launch()
        if app.buttons["Skip for Now"].waitForExistence(timeout: 8) { app.buttons["Skip for Now"].tap() }
        if app.buttons["Home"].waitForExistence(timeout: 8) { app.buttons["Home"].tap() }
        app.buttons["home.lastLive"].tap()
        let play = app.descendants(matching: .any)["summary.keyPlay"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        XCTAssertTrue(play.buttons["summary.clip"].exists, "the linked clip on Maya's play")
        let loose = app.buttons["summary.yourClip"].firstMatch
        for _ in 0..<5 where !loose.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(loose.exists, "the other clip as its own row")
        XCTAssertEqual(app.buttons.matching(identifier: "summary.yourClip").count, 1, "only the loose one")
        XCTAssertTrue(app.buttons["summary.standoutClip"].firstMatch.exists, "Maya's standout has her clip")
    }
}
