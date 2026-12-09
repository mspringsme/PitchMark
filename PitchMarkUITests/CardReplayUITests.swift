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
        app.launchArguments = ["-UITestDemo", "-UITestReviewEveryPitch"]
        app.launch()
    }

    /// A ball at Ball Up, saved through the review (Ball starts on).
    private func saveBall(first: Bool) {
        let chip = app.buttons["4 Seam"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        // Every pitch re-picks the chip: it's what brings the zone forward
        // from behind the Game panel (2026-12-08).
        _ = first
        chip.pickChip()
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

    /// 2026-12-01 (user): one Replay button. The sheet plays the pitch,
    /// then - for a ball in play - the play on the field, with its own
    /// replay. A card no longer has a separate Play button.
    func testOneReplayPlaysThePitchThenThePlay() {
        let chip = app.buttons["4 Seam"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        chip.pickChip()
        app.buttons["Strike Middle"].tap()
        sleep(1)
        app.buttons["Strike Middle"].firstMatch.tap()
        XCTAssertTrue(app.buttons["result.save"].waitForExistence(timeout: 8))
        let sheet = app.scrollViews["result.scroll"]
        app.otherElements["result.field"].tapField(at: CGVector(dx: 0.40, dy: 0.40), scrolling: sheet)
        let out = app.buttons["Out"].firstMatch
        for _ in 0..<6 where !out.isHittable { sheet.swipeDown(velocity: .slow) }
        out.tap()
        sheet.swipeDown(velocity: .fast)
        app.buttons["result.save"].tap()
        let confirm = app.buttons["Save"]
        if confirm.waitForExistence(timeout: 5) { confirm.tap() }
        XCTAssertTrue(app.buttons["result.save"].waitForNonExistence(timeout: 8), "saved")

        let replay = app.buttons["Replay the pitch and the play"].firstMatch
        showCards(replay)
        XCTAssertTrue(replay.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["card.fieldReplay"].exists, "no separate Play button on a pitch card")
        replay.tap()
        XCTAssertTrue(app.descendants(matching: .any)["replay.canvas"].waitForExistence(timeout: 8), "the replay sheet")
        let field = app.descendants(matching: .any)["replay.fieldPlay"]
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the play on the field, after the pitch")
        XCTAssertTrue(app.buttons["replay.fieldReplay"].exists, "with its own replay")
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

        let replay = app.buttons["Replay the pitch and the play"].firstMatch
        showCards(replay)
        XCTAssertTrue(replay.waitForExistence(timeout: 8), "the card's Replay button")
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
