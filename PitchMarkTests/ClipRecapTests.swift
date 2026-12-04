//
//  ClipRecapTests.swift
//  PitchMarkTests
//
//  Clips in the game summary and game clips filed into Moments → Games
//  (2026-12-04, approved list).
//

import XCTest
@testable import PitchMark

@MainActor
final class ClipRecapTests: XCTestCase {
    private func clip(_ id: String, game: String?, at minutesAgo: Double = 0, marks: [ClipMark]? = nil,
                      folder: String? = nil) -> Moment {
        var moment = Moment(createdAt: Date(timeIntervalSince1970: 2_000_000 - minutesAgo * 60),
                            durationSeconds: 20, photoCount: 0)
        moment.id = id
        if let game {
            var context = MomentGameContext()
            context.gameId = game
            context.gameName = "Reds vs. Storm"
            moment.gameContext = context
        }
        moment.clipMarks = marks
        moment.momentFolderId = folder
        return moment
    }

    // 1
    func testSavingAReviewedMarkRecordsItsPitchOnThatMarkOnly() {
        let marks = [ClipMark(id: "a", kind: .ball, seconds: 3), ClipMark(id: "b", kind: .hit, seconds: 9)]
        let linked = ClipMarkLinks.link(marks, markId: "b", pitchId: "p-9")
        XCTAssertNil(linked[0].pitchId)
        XCTAssertEqual(linked[1].pitchId, "p-9")
        XCTAssertEqual(linked.map(\.seconds), [3, 9], "nothing else changes")

        let center = ClipMarkReviewCenter()
        center.begin(momentId: "clip-1", marks: marks, videoURL: nil)
        XCTAssertEqual(center.momentId, "clip-1")
        XCTAssertEqual(center.marksLinkingCurrent(to: "p-3")?.first { $0.id == "a" }?.pitchId, "p-3",
                       "the mark under review gets the pitch")
    }

    // 2
    func testAKeyPlayFindsItsClipAndTime() {
        let moments = [clip("c1", game: "g1", marks: [ClipMark(id: "m", kind: .hit, seconds: 14, pitchId: "p-2")])]
        let found = ClipRecapRules.clip(forPitch: "p-2", in: moments)
        XCTAssertEqual(found?.moment.id, "c1")
        XCTAssertEqual(found?.seconds, 14)
        XCTAssertNil(ClipRecapRules.clip(forPitch: "p-other", in: moments))
    }

    // 3
    func testTheGamesClipsAreThisGamesNewestFirst() {
        let moments = [clip("old", game: "g1", at: 30), clip("new", game: "g1", at: 5),
                       clip("family", game: "my-g1", at: 10), clip("other", game: "g2"), clip("plain", game: nil)]
        XCTAssertEqual(ClipRecapRules.gameClips(moments, gameIds: ["g1"]).compactMap(\.id), ["new", "old"])
        XCTAssertEqual(ClipRecapRules.gameClips(moments, gameIds: ["g1", "my-g1"]).compactMap(\.id), ["new", "family", "old"],
                       "a family's own game of the same scheduled game counts")
    }

    // 4
    func testAGamesSubFolderIsFoundByGameNotName() {
        let renamed = MomentBucket(id: "b1", name: "Best game ever", gameId: "g1")
        let other = MomentBucket(id: "b2", name: "Reds vs. Storm · Dec 5", gameId: "g2")
        XCTAssertEqual(GameFolderRules.bucket(forGameId: "g1", in: [renamed, other])?.id, "b1", "kept after a rename")
        XCTAssertEqual(GameFolderRules.bucket(forGameId: "g2", in: [renamed, other])?.id, "b2")
        XCTAssertNil(GameFolderRules.bucket(forGameId: "g3", in: [renamed, other]), "a new game gets its own")
    }

    // 5
    func testTheSubFolderIsNamedForTheGame() {
        var context = MomentGameContext()
        context.gameName = "Reds vs. Storm"
        context.gameDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 5))
        XCTAssertEqual(GameFolderRules.bucketName(context), "Reds vs. Storm · Dec 5")
        var bare = MomentGameContext()
        bare.ourName = "Reds"
        bare.theirName = "Storm"
        XCTAssertEqual(GameFolderRules.bucketName(bare), "Reds vs. Storm")
        XCTAssertEqual(GameFolderRules.bucketName(MomentGameContext()), "Game")
    }

    // 6
    func testOnlyUnfiledGameClipsAreFiled() {
        XCTAssertTrue(GameFolderRules.shouldAutoFile(clip("a", game: "g1")))
        XCTAssertFalse(GameFolderRules.shouldAutoFile(clip("b", game: nil)), "no game info")
        XCTAssertFalse(GameFolderRules.shouldAutoFile(clip("c", game: "g1", folder: "my-folder")),
                       "a folder the user picked is kept")
    }

    // 7
    func testOrganizeFilesEachOnceAndThenNothing() {
        let moments = [clip("a", game: "g1"), clip("b", game: "g2"), clip("c", game: nil), clip("d", game: "g1", folder: "f")]
        let first = GameFolderRules.toOrganize(moments)
        XCTAssertEqual(first.compactMap(\.id), ["a", "b"])
        let afterwards = moments.map { m -> Moment in
            var m = m
            if first.contains(where: { $0.id == m.id }) { m.momentFolderId = "games" }
            return m
        }
        XCTAssertTrue(GameFolderRules.toOrganize(afterwards).isEmpty, "running it again moves nothing")
    }

    // 8
    func testEveryTemplateUsesOnlyKnownPlaceholders() {
        let known: Set<String> = ["{b}", "{p}", "{f}", "{i}", "{r}", "{d}"]
        var count = 0
        for (_, list) in GameSummaryRules.templates {
            for template in list {
                count += 1
                let found = template.matches(of: /\{[a-z]+\}/).map { String(template[$0.range]) }
                XCTAssertTrue(Set(found).isSubset(of: known), template)
            }
        }
        XCTAssertEqual(count, 84)
        // Filled in, none is left behind.
        var pitch = Fixture.pitch(isStrike: true, outcome: "2B", balls: 0, strikes: 0, hitterId: "h-maya",
                                  play: BasePlay(batterCredit: "2B", moves: [RunnerMove(runner: RunnerMove.batterKey, from: 0, to: 2)]))
        pitch.fieldingTeamId = "storm"
        let input = GameSummaryInput(pitches: [], ourTeamId: "reds", ourTeamName: "Reds", opponentName: "Storm",
                                     names: ["h-maya": "Maya"])
        for kind in [GameSummary.PlayKind.double, .triple, .homeRun, .rbiHit, .doublePlay, .inningEndingStrikeout, .errorRun] {
            for n in 0..<40 {
                var p = pitch
                p.id = "probe-\(n)"
                let text = GameSummaryRules.sentence(for: kind, pitch: p, inning: 3, weBatted: true, input: input)
                XCTAssertFalse(text.contains("{"), text)
            }
        }
    }
}
