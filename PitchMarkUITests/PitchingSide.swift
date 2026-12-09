//
//  PitchingSide.swift
//  PitchMarkUITests
//
//  The pitching card names the pitching and batting teams and has one
//  Switch (2026-12-07); it replaced the "Our team pitching" / "Opponent
//  pitching" chips. `home` = our team pitching, `away` = the opponent.
//

import XCTest

extension XCUIApplication {
    func setPitchingSide(_ side: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = descendants(matching: .any)["pitching.side"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "the pitching card", file: file, line: line)
        for _ in 0..<3 where !row.isHittable { swipeDown() }
        guard (row.value as? String) != side else { return }
        let switchButton = buttons["pitching.switch"].firstMatch
        XCTAssertTrue(switchButton.waitForExistence(timeout: 5), "Switch", file: file, line: line)
        switchButton.tap()
    }
}
