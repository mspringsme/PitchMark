//
//  ClipAndHeatmapFixesTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-08:
//  H1 heat map placement: a lefty's In and Out are swapped onto the righty
//     layout the map draws, so each pitch lands where it was tapped; a
//     righty's are unchanged; the tap spots are named for the batter's side.
//  S1 the Send Clips list has every Quick Send person: someone added after
//     a clip was recorded gets this game's clips they haven't had, and
//     sending marks them sent.
//  G1 a finished game clip gets the default game info and links nobody.
//

import XCTest
@testable import PitchMark

final class ClipAndHeatmapFixesTests: XCTestCase {

    // MARK: H1

    func testALeftysPitchesLandWhereTheyWereTapped() {
        let place = StrikeZoneHeatmapView.displayLocation
        // A righty: drawn as recorded.
        XCTAssertEqual(place("Ball Out", .right), "Ball Out")
        XCTAssertEqual(place("Strike Up & In", .right), "Strike Up & In")
        // A lefty: In and Out swap onto the righty layout.
        XCTAssertEqual(place("Ball Out", .left), "Ball In", "a lefty's outside ball is on the map's In side")
        XCTAssertEqual(place("Strike ↓ & In", .left), "Strike ↓ & Out")
        XCTAssertEqual(place("Ball Up & Out", .left), "Ball Up & In")
        // Nothing to swap.
        XCTAssertEqual(place("Strike Middle", .left), "Strike Middle")
        XCTAssertEqual(place("Ball Up", .left), "Ball Up")
    }

    func testTheTapSpotsAreNamedForTheBattersSide() {
        // The map's left-hand column is "Out" for a righty and "In" for a lefty.
        XCTAssertEqual(StrikeZoneHeatmapView.displayLocation("Out", batterSide: .right), "Out")
        XCTAssertEqual(StrikeZoneHeatmapView.displayLocation("Out", batterSide: .left), "In")
        XCTAssertEqual(StrikeZoneHeatmapView.displayLocation("↓ & Out", batterSide: .left), "↓ & In")
    }

    // MARK: S1

    private let grandma = QuickSendRecipient(id: "g", name: "Grandma", address: "5551112222")
    private let papa = QuickSendRecipient(id: "p", name: "Papa", address: "5553334444")
    private let aunt = QuickSendRecipient(id: "a", name: "Aunt", address: "aunt@example.com")

    private func clip(_ id: String, to ids: [String], at minute: Double, sent: [String: Date] = [:]) -> QueuedClip {
        QueuedClip(id: id, gameId: "g1", half: HalfInningKey(inning: 1, pitchingSide: "home"), batterName: nil,
                   pitchEventId: nil, recipientIds: ids, queuedAt: Date(timeIntervalSince1970: minute * 60), sentAt: sent)
    }

    func testEveryoneOnTheListIsOffered() {
        // Two clips recorded for Grandma and Papa; Aunt added afterwards.
        let clips = [clip("c1", to: ["g", "p"], at: 1), clip("c2", to: ["g"], at: 2)]
        let messages = ClipSendQueue.sendMessages(clips: clips, recipients: [grandma, papa, aunt])
        XCTAssertEqual(messages.map(\.recipient.name), ["Grandma", "Papa", "Aunt"], "nobody left off")
        guard messages.count == 3 else { return }
        XCTAssertEqual(messages[0].clipIds, ["c1", "c2"])
        XCTAssertFalse(messages[0].isCatchUp)
        XCTAssertEqual(messages[1].clipIds, ["c1"])
        XCTAssertEqual(messages[2].clipIds, ["c1", "c2"], "Aunt gets this game's clips")
        XCTAssertTrue(messages[2].isCatchUp)
    }

    func testACatchUpSendMarksThemSent() {
        let clips = [clip("c1", to: ["g"], at: 1, sent: ["g": Date()])]
        let sent = ClipSendQueue.markSent(clips, clipIds: ["c1"], recipientId: "a", at: Date())
        XCTAssertTrue(sent[0].recipientIds.contains("a"))
        XCTAssertNotNil(sent[0].sentAt["a"])
        XCTAssertTrue(sent[0].isFullySent)
        XCTAssertTrue(ClipSendQueue.sendMessages(clips: sent, recipients: [grandma, aunt]).isEmpty,
                      "nothing left to send to anyone")
    }

    // MARK: G1

    func testAGameClipGetsTheDefaultGameInfoAndLinksNobody() {
        let options = GameClipAutoCaption.options
        XCTAssertEqual(options, GameCaptionOptions(), "what Apply on the old sheet gave, untouched")
        XCTAssertTrue(options.batter && options.inning && options.gameName && options.date)
        XCTAssertEqual(options.seconds, 3)
        XCTAssertFalse(GameClipAutoCaption.linksPlayers)
    }
}
