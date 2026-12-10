//
//  KeyRestoreTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-09 (K2): the app putting a pitcher back never forgets a
//  pitcher's key; the coach's own pitching change still does. The "No key
//  for..." pop-up is only for the coach's own pick; an app restore with no
//  remembered key is quiet (own key, else No Key).
//

import XCTest
@testable import PitchMark

final class KeyRestoreTests: XCTestCase {

    func testAnAppSwapNeverForgetsAKey() {
        XCTAssertNil(TrackerKeyRules.replacedPitcher(previousPitcherId: "kenzie", newPitcherId: "legacy-5",
                                                     sameSide: true, byUser: false),
                     "a load-time swap (their #5 looked like ours) keeps Kenzie's key")
        XCTAssertEqual(TrackerKeyRules.replacedPitcher(previousPitcherId: "kenzie", newPitcherId: "juju",
                                                       sameSide: true, byUser: true), "kenzie",
                       "the coach's own pitching change still forgets it")
    }

    func testThePopUpIsOnlyForTheCoachsPick() {
        XCTAssertEqual(TrackerKeyRules.planForPitcher(previousPitcherId: nil, newPitcherId: "kenzie",
                                                      remembered: nil, rememberedKeyExists: false, byUser: true), .ask)
        XCTAssertEqual(TrackerKeyRules.planForPitcher(previousPitcherId: nil, newPitcherId: "kenzie",
                                                      remembered: nil, rememberedKeyExists: false, byUser: false), .quiet,
                       "put back by the app: no pop-up")
    }

    func testARestoreUsesTheRememberedKey() {
        XCTAssertEqual(TrackerKeyRules.planForPitcher(previousPitcherId: nil, newPitcherId: "kenzie",
                                                      remembered: .key("k1"), rememberedKeyExists: true, byUser: false),
                       .restore(.key("k1")))
        XCTAssertEqual(TrackerKeyRules.planForPitcher(previousPitcherId: "x", newPitcherId: "legacy-5",
                                                      remembered: .noKey, rememberedKeyExists: false, byUser: false),
                       .restore(.noKey))
    }

    func testAKeyRememberedAcrossASwapComesBack() {
        // Kenzie had key k1; a load-time swap puts their #5 on and then
        // Kenzie back - her key is still there.
        var memory = TrackerSelectionMemory()
        memory.setKeyChoice(TrackerKeyRules.KeyChoice.key("k1").stored, for: "kenzie")
        if let replaced = TrackerKeyRules.replacedPitcher(previousPitcherId: "kenzie", newPitcherId: "legacy-5",
                                                          sameSide: true, byUser: false) {
            memory.setKeyChoice(nil, for: replaced)
        }
        let back = TrackerKeyRules.KeyChoice(stored: memory.keyChoice(for: "kenzie"))
        XCTAssertEqual(TrackerKeyRules.planForPitcher(previousPitcherId: "legacy-5", newPitcherId: "kenzie",
                                                      remembered: back, rememberedKeyExists: true, byUser: false),
                       .restore(.key("k1")))
    }
}

/// K2 (same approval): the pitcher already on the button when a game
/// opens gets their remembered key - a force quit brought Kenzie back on
/// No Key until a side switch.
final class KeyOnEntryTests: XCTestCase {
    func testThePitcherOnTheButtonGetsTheirKey() {
        XCTAssertEqual(TrackerKeyRules.keyForPitcherOnButton(remembered: .key("k1"), rememberedKeyExists: true), .key("k1"))
        XCTAssertEqual(TrackerKeyRules.keyForPitcherOnButton(remembered: .noKey, rememberedKeyExists: false), .noKey)
        XCTAssertNil(TrackerKeyRules.keyForPitcherOnButton(remembered: .key("gone"), rememberedKeyExists: false),
                     "a deleted key counts as no choice")
        XCTAssertNil(TrackerKeyRules.keyForPitcherOnButton(remembered: nil, rememberedKeyExists: false))
    }
}
