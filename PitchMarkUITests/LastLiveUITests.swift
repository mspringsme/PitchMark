//
//  LastLiveUITests.swift
//  PitchMarkUITests
//
//  Home's Last / Live tile (2026-11-30), on Home with -UITestHomeSchedule
//  (in memory, signed out): with nothing played it says "No games yet" and
//  opens the new-game card; -UITestLastLive adds yesterday's 7-2 win (LAST);
//  -UITestLastLiveOpen also opens a game in progress (LIVE, 3-1 in the 4th,
//  started 65 minutes ago). The logo stays centred between the two tiles.
//

import XCTest

@MainActor
final class LastLiveUITests: XCTestCase {
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestHomeSchedule"] + extra
        app.launch()
        if app.buttons["Skip for Now"].waitForExistence(timeout: 10) { app.buttons["Skip for Now"].tap() }
        if app.buttons["Home"].waitForExistence(timeout: 10) { app.buttons["Home"].tap() }
        return app
    }

    private func waitForLabel(_ element: XCUIElement, contains text: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: 10)
        XCTAssertEqual(result, .completed, "\(element.identifier): '\(element.label)' lacks '\(text)'", file: file, line: line)
    }

    func testNothingPlayedSaysNoGamesYetAndOpensANewGame() {
        let app = launch()
        let tile = app.buttons["home.lastLive"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        waitForLabel(tile, contains: "No games yet")

        // Mirrors NEXT, logo centred between them.
        let next = app.buttons["home.nextUp"]
        let logo = app.descendants(matching: .any)["home.logo"]
        XCTAssertEqual(tile.frame.size.width, next.frame.size.width, accuracy: 1)
        XCTAssertEqual(tile.frame.size.height, next.frame.size.height, accuracy: 1)
        XCTAssertEqual(logo.frame.midX, app.windows.firstMatch.frame.midX, accuracy: 2, "logo centred")
        XCTAssertGreaterThan(tile.frame.minX, logo.frame.midX, "to the right of the logo")

        tile.tap()
        XCTAssertTrue(app.segmentedControls["newGame.kindOfNew"].waitForExistence(timeout: 5), "the new-game card")
    }

    func testLastShowsYesterdaysResultWithOurScoreFirst() {
        let app = launch(["-UITestLastLive"])
        let tile = app.buttons["home.lastLive"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        waitForLabel(tile, contains: "Last game")
        for part in ["Comets", "won", "us 7", "them 2"] { waitForLabel(tile, contains: part) }
        XCTAssertTrue(app.staticTexts["7–2"].exists, "the score, ours first")
        XCTAssertTrue(app.staticTexts["W"].exists, "the result")
        // Since 2026-12-01 LAST opens the game's summary; Open Game is there.
        tile.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pastGame.card"].waitForExistence(timeout: 5), "the summary")
        // Never finalized: the card says so and shows the scoreboard the
        // tile showed, not as a final.
        XCTAssertTrue(app.descendants(matching: .any)["pastGame.noFinal"].exists, "no final yet")
        let board = app.descendants(matching: .any)["pastGame.scoreboard"]
        XCTAssertTrue(board.exists && board.label.contains("7–2"), "the scoreboard, not final: \(board.label)")
        XCTAssertTrue(app.buttons["pastGame.finalScore"].exists, "Add Final Score is right there")
        let open = app.buttons["pastGame.open"]
        for _ in 0..<5 where !open.isHittable { app.swipeUp(velocity: .slow) }
        open.tap()
        let gameTab = app.buttons["Game"]
        XCTAssertTrue(gameTab.waitForExistence(timeout: 5))
        XCTAssertTrue(gameTab.isSelected || app.buttons["Lineup and Batter Detail"].waitForExistence(timeout: 8),
                      "Open Game opens it")
    }

    func testLiveShowsScoreInningAndTimeSinceItStarted() {
        let app = launch(["-UITestLastLiveOpen"])
        let tile = app.buttons["home.lastLive"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        waitForLabel(tile, contains: "Live game")
        for part in ["Blaze", "us 3", "them 1", "inning 4", "1 hour 5 minutes elapsed"] { waitForLabel(tile, contains: part) }
        XCTAssertFalse(tile.label.contains("Comets"), "LIVE wins over LAST")
        XCTAssertTrue(app.staticTexts["3–1"].exists)
        XCTAssertTrue(app.staticTexts["LIVE"].exists, "the word, not only a red dot")
        let line = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Inn 4 · 1:0'")).firstMatch
        XCTAssertTrue(line.exists, "inning and elapsed time from the saved start")
        let next = app.buttons["home.nextUp"]
        XCTAssertFalse(next.label.contains("Blaze"), "the live game isn't also NEXT: \(next.label)")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "SHOT_live"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
