//
//  GuideUITests.swift
//  PitchMarkUITests
//
//  Approved 2026-12-05 (the in-app Guide, phase 1):
//  G10 Account → Guide opens; search finds an article and it opens.
//  G11 the game screen's Key menu opens the Guide over the game, and Done
//      goes back to the same game.
//  G12 the sign-in screen's Guide opens (Start here) and Done closes it.
//

import XCTest

@MainActor
final class GuideUITests: XCTestCase {

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func assertGuideOpen(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.buttons["guide.done"].waitForExistence(timeout: 8), "the Guide opened", file: file, line: line)
        XCTAssertTrue(app.staticTexts["Start here"].waitForExistence(timeout: 5) || app.otherElements["Start here"].exists,
                      "Start here is first", file: file, line: line)
    }

    func testAccountOpensTheGuideAndSearchFindsAnArticle() {
        let app = XCUIApplication()
        app.launch()
        let skip = app.buttons["Skip for Now"]
        if skip.waitForExistence(timeout: 10) { skip.tap() }
        let homeTab = app.buttons["Home"]
        if homeTab.waitForExistence(timeout: 10) { homeTab.tap() }

        let account = app.buttons["home.action.account"]
        XCTAssertTrue(account.waitForExistence(timeout: 10))
        account.tap()
        let guide = app.buttons["account.guide"]
        XCTAssertTrue(guide.waitForExistence(timeout: 5), "Guide in the Account sheet")
        guide.tap()
        assertGuideOpen(app)

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("walk")
        let result = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Walks, strikeouts'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5), "search found the walks article")
        result.tap()
        let title = app.staticTexts["guide.article.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(title.label.contains("Walks"), "the article opened")
    }

    func testTheKeyMenuOpensTheGuideOverTheGame() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestDemo"]
        app.launch()
        let batter = app.descendants(matching: .any)["atBat.1"]
        XCTAssertTrue(batter.waitForExistence(timeout: 20), "demo game open")

        let keyMenu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Key'")).firstMatch
        XCTAssertTrue(keyMenu.waitForExistence(timeout: 5))
        keyMenu.tap()
        let open = app.buttons["Guide…"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), "Guide… in the Key menu")
        open.tap()
        assertGuideOpen(app)

        app.buttons["guide.done"].tap()
        XCTAssertTrue(app.buttons["guide.done"].waitForNonExistence(timeout: 5), "Done closed it")
        XCTAssertTrue(batter.waitForExistence(timeout: 5), "back on the same game")
    }

    func testTheSignInScreenOpensTheGuide() {
        let app = XCUIApplication()
        app.launch()
        let guide = app.buttons["signIn.guide"]
        XCTAssertTrue(guide.waitForExistence(timeout: 10), "Guide on the sign-in screen")
        guide.tap()
        assertGuideOpen(app)
        app.buttons["guide.done"].tap()
        XCTAssertTrue(guide.waitForExistence(timeout: 5), "back on sign-in")
    }
}
