//
//  GuideTests.swift
//  PitchMarkTests
//
//  Approved 2026-12-05 (the in-app Guide, phase 1):
//  G1 Guide.json is in the app and loads; ids are unique; every article
//     has a title, a summary and at least one step.
//  G2 every article id named by Start here, a role path, a category, a
//     "related" list or a button screen exists; Start here and role paths
//     never point at a draft (a draft is a reserved, hidden slot).
//  G3 every shown article is in at least one category.
//  G4 every GuideLink(article:) / GuidePresenter(articleId:) in the source
//     names a real, shown article.
//  G5 every code name an article lists still appears in the Swift source -
//     a renamed or removed feature fails its article until it's updated.
//  G6 every icon in the file is a real SF Symbol.
//  G7 search: synonyms find their article (K, BB, sub), short words match
//     whole words only, a title match outranks a step match, drafts are
//     never found, an empty search finds nothing (the screen shows Start
//     here).
//  G8 no article uses a retired name (Learn PitchMark, the tutorial
//     videos, Share Pitcher, Tourney Info, Code Grid Keys, Highlight Reel).
//  G9 the tutorial videos and LearnPitchMarkView are gone.
//
//  Approved 2026-12-05 (phase 2, the screens' "?"):
//  G13 the source has at least 10 "?" links, so a scan that finds none
//      can't pass G4 by default.
//

import XCTest
import UIKit
@testable import PitchMark

final class GuideTests: XCTestCase {

    private var content: GuideContent!

    override func setUpWithError() throws {
        content = try XCTUnwrap(GuideContent.load(bundle: .main), "Guide.json isn't in the app or doesn't decode")
    }

    // MARK: G1

    func testTheGuideLoadsAndEveryArticleIsComplete() {
        XCTAssertGreaterThan(content.articles.count, 50)
        XCTAssertFalse(GuideContent.bundled.articles.isEmpty, "the screen's copy loaded")
        for (name, ids) in [("articles", content.articles.map(\.id)), ("roles", content.roles.map(\.id)),
                            ("categories", content.categories.map(\.id)), ("buttons", content.buttons.map(\.id))] {
            XCTAssertEqual(Set(ids).count, ids.count, "duplicate \(name) id")
        }
        for article in content.articles {
            XCTAssertFalse(article.title.isEmpty, article.id)
            XCTAssertFalse(article.summary.isEmpty, article.id)
            XCTAssertFalse(article.steps.isEmpty, "\(article.id) has no steps")
            XCTAssertNotNil(ISO8601DateFormatter.ymd.date(from: article.verified), "\(article.id) verified date")
        }
    }

    // MARK: G2

    func testEveryReferencedArticleExists() {
        let all = Set(content.articles.map(\.id))
        var references: [(String, String)] = content.startHere.map { ("startHere", $0) }
        for role in content.roles { references += role.articles.map { ("role \(role.id)", $0) } }
        for category in content.categories { references += category.articles.map { ("category \(category.id)", $0) } }
        for article in content.articles { references += (article.related ?? []).map { ("related of \(article.id)", $0) } }
        for screen in content.buttons { if let id = screen.article { references.append(("buttons \(screen.id)", id)) } }
        let missing = references.filter { !all.contains($0.1) }.map { "\($0.0) → \($0.1)" }
        XCTAssertEqual(missing, [])

        let drafts = Set(content.articles.filter(\.isDraft).map(\.id))
        var shownPaths = content.startHere
        for role in content.roles { shownPaths += role.articles }
        XCTAssertEqual(shownPaths.filter { drafts.contains($0) }, [], "a Start here / role path step would be blank")
    }

    // MARK: G3

    func testEveryArticleIsInACategory() {
        let categorized = Set(content.categories.flatMap(\.articles))
        let orphans = content.articles.filter { !$0.isDraft && !categorized.contains($0.id) }.map(\.id)
        XCTAssertEqual(orphans, [])
    }

    // MARK: G4

    func testEveryHelpLinkInTheCodeNamesARealArticle() throws {
        let shown = Set(content.articles.filter { !$0.isDraft }.map(\.id))
        let patterns = [#"GuideLink\(article:\s*"([^"]*)""#, #"articleId:\s*"([^"]*)""#]
        var found: [(String, String)] = []
        for (file, code) in try Self.sourceFiles() {
            for pattern in patterns {
                let regex = try NSRegularExpression(pattern: pattern)
                for match in regex.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                    if let range = Range(match.range(at: 1), in: code) {
                        found.append((file, String(code[range])))
                    }
                }
            }
        }
        let broken = found.filter { !shown.contains($0.1) }.map { "\($0.0): \($0.1)" }
        XCTAssertEqual(broken, [], "a ? link opens nothing")
    }

    // MARK: G13

    func testTheScreensHaveTheirHelpLinks() throws {
        let links = try Self.sourceFiles()
            .map { $0.code.components(separatedBy: "GuideLink(article:").count - 1 }
            .reduce(0, +)
        XCTAssertGreaterThanOrEqual(links, 10, "the ten screens' ? links (phase 2)")
    }

    // MARK: G5

    func testEveryCodeNameAnArticleListsStillExists() throws {
        let source = try Self.sourceFiles().map(\.code).joined(separator: "\n")
        var missing: [String] = []
        var checked = 0
        for article in content.articles {
            for name in article.codeNames ?? [] {
                checked += 1
                let regex = try NSRegularExpression(pattern: "\\b\(NSRegularExpression.escapedPattern(for: name))\\b")
                if regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) == nil {
                    missing.append("\(article.id): \(name)")
                }
            }
        }
        XCTAssertGreaterThan(checked, 50, "too few code names checked - the scan is broken")
        XCTAssertEqual(missing, [], "these articles describe code that's gone - update them")
    }

    // MARK: G6

    func testEveryIconIsARealSymbol() {
        var icons: [(String, String)] = []
        icons += content.articles.map { ("article \($0.id)", $0.icon) }
        icons += content.roles.map { ("role \($0.id)", $0.icon) }
        icons += content.categories.map { ("category \($0.id)", $0.icon) }
        for screen in content.buttons {
            icons.append(("buttons \(screen.id)", screen.icon))
            icons += screen.items.map { ("buttons \(screen.id) · \($0.label)", $0.icon) }
        }
        let bad = icons.filter { UIImage(systemName: $0.1) == nil }.map { "\($0.0): \($0.1)" }
        XCTAssertEqual(bad, [])
    }

    // MARK: G7

    private func topArticleIds(_ query: String, _ n: Int = 3) -> [String] {
        GuideSearch.results(query, in: content).prefix(n).compactMap {
            if case .article(let a) = $0 { return a.id } else { return nil }
        }
    }

    func testSynonymsFindTheirArticle() {
        XCTAssertTrue(topArticleIds("K").contains("walks-ks-hbp"), "K → strikeout")
        XCTAssertTrue(topArticleIds("BB").contains("walks-ks-hbp"), "BB → walk")
        XCTAssertTrue(topArticleIds("sub").contains("bench-put-in"), "sub → bench")
        XCTAssertTrue(topArticleIds("hbp").contains("walks-ks-hbp"))
        XCTAssertTrue(topArticleIds("partner").contains("join-as-assistant"), "partner → assistant")
    }

    func testShortWordsMatchWholeWordsOnly() {
        XCTAssertTrue(GuideSearch.matches("k", ["k"]))
        XCTAssertFalse(GuideSearch.matches("k", ["key"]), "K mustn't find every key")
        XCTAssertTrue(GuideSearch.matches("bench", ["benched"]))
    }

    func testATitleMatchOutranksAStepMatch() {
        let title = GuideSearch.Document(title: "Bench players", summary: "", body: "")
        let step = GuideSearch.Document(title: "Lineups", summary: "", body: "tap bench")
        let t = GuideSearch.score(["bench"], title, synonyms: [:]) ?? 0
        let s = GuideSearch.score(["bench"], step, synonyms: [:]) ?? 0
        XCTAssertGreaterThan(t, s)
        XCTAssertEqual(topArticleIds("bench", 1), ["bench-put-in"], "the article titled Bench comes first")
        XCTAssertNil(GuideSearch.score(["bench", "zebra"], title, synonyms: [:]), "every word must match")
    }

    func testDraftsAndEmptySearchesFindNothing() {
        let drafts = Set(content.articles.filter(\.isDraft).map(\.id))
        XCTAssertFalse(drafts.isEmpty, "the subscription slot is reserved")
        for hit in GuideSearch.results("subscription", in: content) {
            if case .article(let a) = hit { XCTAssertFalse(drafts.contains(a.id), "found draft \(a.id)") }
        }
        XCTAssertNil(content.article("subscription"), "drafts aren't shown")
        XCTAssertTrue(GuideSearch.results("   ", in: content).isEmpty)
    }

    // MARK: G8

    func testNoArticleUsesARetiredName() {
        let retired = ["Learn PitchMark", "Tutorial", "Share Pitcher", "Reclaim", "Tourney Info", "Code Grid Keys", "Highlight Reel"]
        var hits: [String] = []
        for article in content.articles {
            let text = ([article.title, article.summary] + article.steps + (article.tips ?? [])).joined(separator: " ")
            for name in retired where text.localizedCaseInsensitiveContains(name) {
                hits.append("\(article.id): \(name)")
            }
        }
        for screen in content.buttons {
            let text = screen.items.map { $0.label + " " + $0.detail }.joined(separator: " ")
            for name in retired where text.localizedCaseInsensitiveContains(name) { hits.append("buttons \(screen.id): \(name)") }
        }
        XCTAssertEqual(hits, [])
    }

    // MARK: G9

    func testTheTutorialVideosAreGone() throws {
        let offenders = try Self.sourceFiles()
            .filter { $0.code.contains("LearnPitchMarkView") || $0.code.contains("Tutorial finished vids") }
            .map(\.file)
        XCTAssertEqual(offenders, [])
        let folder = Self.root.appendingPathComponent("PitchMark/Tutorial finished vids")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        let videos = (Bundle.main.urls(forResourcesWithExtension: "mp4", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("Tutorial") }
        XCTAssertEqual(videos, [], "a tutorial video still ships in the app")
    }

    // MARK: - Source

    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// Swift files in PitchMark/ and PitchMarkDisplay/, with `//` comments
    /// removed so a doc comment's example doesn't count.
    static func sourceFiles() throws -> [(file: String, code: String)] {
        var out: [(String, String)] = []
        for folder in ["PitchMark", "PitchMarkDisplay"] {
            let directory = root.appendingPathComponent(folder)
            let files = try XCTUnwrap(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil))
                .compactMap { $0 as? URL }
                .filter { $0.pathExtension == "swift" }
            for file in files {
                let code = try String(contentsOf: file, encoding: .utf8)
                    .components(separatedBy: "\n")
                    .map { $0.components(separatedBy: "//").first ?? "" }
                    .joined(separator: "\n")
                out.append((file.lastPathComponent, code))
            }
        }
        XCTAssertGreaterThan(out.count, 100, "found too little source - the scan is broken")
        return out
    }
}

private extension ISO8601DateFormatter {
    static let ymd: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}
