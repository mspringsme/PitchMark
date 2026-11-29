//
//  CardReplayUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-11-28 (5), on the demo game: a saved pitch plays inline
//  on its card; the card's Pitch button opens the replay; once the batter
//  has two at-bats the sheet offers AB 1 / AB 2.
//

import XCTest

@MainActor
final class CardReplayUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestDemo"]
        app.launch()
    }

    /// A ball at Ball Up, saved through the review (Ball starts on).
    private func saveBall(first: Bool) {
        let chip = app.buttons["4 Seam"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        if first { chip.pickChip() }
        app.buttons["Ball Up"].tap()
        sleep(1)
        app.buttons["Ball Up"].firstMatch.tap()
        let save = app.buttons["result.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        save.tap()
        let confirm = app.buttons["Save"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8), "saved")
    }

    /// The cards are the panel behind the Cards button beside the count;
    /// the demo opens on the count / runners panel.
    private func showCards(_ element: XCUIElement) {
        if !app.descendants(matching: .any)["pitchCard.coach"].firstMatch.exists {
            let cards = app.buttons["Cards"].firstMatch
            XCTAssertTrue(cards.waitForExistence(timeout: 10))
            cards.tap()
        }
        for _ in 0..<4 where !element.exists {
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
        }
    }

    func testTheCardPlaysInlineAndOpensTheAtBats() {
        saveBall(first: true)
        let inline = app.descendants(matching: .any)["card.inlineReplay"]
        showCards(inline)
        XCTAssertTrue(inline.waitForExistence(timeout: 8), "the saved pitch plays on its card")
        XCTAssertTrue(inline.waitForNonExistence(timeout: 15), "then the card goes back to normal")

        // Three more balls walk the batter; a fifth pitch starts a new at-bat.
        for _ in 0..<4 {
            app.scrollViews.firstMatch.swipeDown(velocity: .fast)
            app.scrollViews.firstMatch.swipeDown(velocity: .fast)
            saveBall(first: false)
        }

        let replay = app.buttons["Pitch replay"].firstMatch
        showCards(replay)
        XCTAssertTrue(replay.waitForExistence(timeout: 8), "the card's Pitch button")
        replay.tap()
        XCTAssertTrue(app.descendants(matching: .any)["replay.canvas"].waitForExistence(timeout: 8), "the replay sheet")
        let atBats = app.descendants(matching: .any)["cardReplay.atBats"]
        XCTAssertTrue(atBats.waitForExistence(timeout: 5), "AB 1 / AB 2 once the batter has two at-bats")
        XCTAssertTrue(app.buttons["AB 1"].exists)
        XCTAssertTrue(app.buttons["AB 2"].exists)
        app.buttons["AB 1"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["replay.canvas"].waitForExistence(timeout: 5))
    }
}
