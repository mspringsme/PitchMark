//
//  GuideContent.swift
//  PitchMark
//
//  The in-app Guide (2026-12-05). Every word of it lives in Guide.json -
//  articles, role paths, categories, the button reference and search
//  synonyms - so changing the Guide is a data edit, never a screen edit.
//  GuideTests checks the file against the code (ids, code names, icons).
//
//  An article with `"draft": true` is a reserved slot (the subscription
//  article, until the new model is final): kept in the file, never shown
//  or searched.
//

import Foundation

struct GuideArticle: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let summary: String
    let icon: String
    let steps: [String]
    let tips: [String]?
    let related: [String]?
    /// Swift names this article describes. GuideTests fails if one
    /// disappears from the source - the article needs a look.
    let codeNames: [String]?
    let keywords: [String]?
    /// When the article was last checked against the app (yyyy-MM-dd).
    let verified: String
    let draft: Bool?

    var isDraft: Bool { draft == true }
}

struct GuideRole: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let articles: [String]
}

struct GuideCategory: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String
    let articles: [String]
}

struct GuideButtonItem: Decodable, Hashable {
    let icon: String
    let label: String
    let detail: String
}

/// "What does this button do?" for one screen.
struct GuideButtonScreen: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String
    /// The article to read next.
    let article: String?
    let items: [GuideButtonItem]
}

struct GuideContent: Decodable {
    let version: Int
    let startHere: [String]
    let roles: [GuideRole]
    let categories: [GuideCategory]
    let synonyms: [String: [String]]
    let articles: [GuideArticle]
    let buttons: [GuideButtonScreen]

    static let fileName = "Guide"

    /// The bundled Guide. Empty if the file is missing or broken (a test
    /// catches that); the screen then says so instead of crashing.
    static let bundled: GuideContent = load(bundle: .main) ?? .empty

    static func load(bundle: Bundle) -> GuideContent? {
        guard let url = bundle.url(forResource: fileName, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? decode(data)
    }

    static func decode(_ data: Data) throws -> GuideContent {
        try JSONDecoder().decode(GuideContent.self, from: data)
    }

    static let empty = GuideContent(version: 0, startHere: [], roles: [], categories: [],
                                    synonyms: [:], articles: [], buttons: [])

    /// A shown (non-draft) article by id.
    func article(_ id: String) -> GuideArticle? {
        articles.first { $0.id == id && !$0.isDraft }
    }

    func articles(_ ids: [String]) -> [GuideArticle] {
        ids.compactMap { article($0) }
    }

    func buttonScreen(_ id: String) -> GuideButtonScreen? {
        buttons.first { $0.id == id }
    }
}

// MARK: - Search

/// One search hit: an article or a button-reference screen.
enum GuideSearchHit: Hashable, Identifiable {
    case article(GuideArticle)
    case buttons(GuideButtonScreen)

    var id: String {
        switch self {
        case .article(let a): return "article:\(a.id)"
        case .buttons(let s): return "buttons:\(s.id)"
        }
    }
}

/// Local search, built to be quick in the dugout: every word typed must
/// match something (directly or through a synonym); a title match outranks
/// a keyword/summary match, which outranks a match in the steps.
enum GuideSearch {
    static let titleWeight = 6
    static let summaryWeight = 3
    static let bodyWeight = 1

    static func results(_ query: String, in content: GuideContent) -> [GuideSearchHit] {
        let tokens = words(query)
        guard !tokens.isEmpty else { return [] }

        var scored: [(hit: GuideSearchHit, score: Int, title: String)] = []
        for article in content.articles where !article.isDraft {
            let doc = Document(
                title: article.title,
                summary: ([article.summary] + (article.keywords ?? [])).joined(separator: " "),
                body: (article.steps + (article.tips ?? [])).joined(separator: " ")
            )
            if let score = score(tokens, doc, synonyms: content.synonyms) {
                scored.append((.article(article), score, article.title))
            }
        }
        for screen in content.buttons {
            let doc = Document(
                title: screen.title,
                summary: screen.items.map(\.label).joined(separator: " "),
                body: screen.items.map(\.detail).joined(separator: " ")
            )
            if let score = score(tokens, doc, synonyms: content.synonyms) {
                scored.append((.buttons(screen), score, screen.title))
            }
        }
        return scored
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.title < $1.title }
            .map(\.hit)
    }

    struct Document {
        let title: [String]
        let summary: [String]
        let body: [String]
        let titleText: String
        let summaryText: String
        let bodyText: String

        init(title: String, summary: String, body: String) {
            self.title = GuideSearch.words(title)
            self.summary = GuideSearch.words(summary)
            self.body = GuideSearch.words(body)
            titleText = self.title.joined(separator: " ")
            summaryText = self.summary.joined(separator: " ")
            bodyText = self.body.joined(separator: " ")
        }
    }

    /// nil = some word matched nothing.
    static func score(_ tokens: [String], _ doc: Document, synonyms: [String: [String]]) -> Int? {
        var total = 0
        for token in tokens {
            let candidates = [token] + (synonyms[token] ?? [])
            var best = 0
            for candidate in candidates {
                best = max(best, fieldScore(candidate, doc))
            }
            guard best > 0 else { return nil }
            total += best
        }
        return total
    }

    private static func fieldScore(_ candidate: String, _ doc: Document) -> Int {
        let phrase = words(candidate)
        guard !phrase.isEmpty else { return 0 }
        if phrase.count > 1 {
            let joined = phrase.joined(separator: " ")
            if doc.titleText.contains(joined) { return titleWeight }
            if doc.summaryText.contains(joined) { return summaryWeight }
            if doc.bodyText.contains(joined) { return bodyWeight }
            return 0
        }
        let word = phrase[0]
        if matches(word, doc.title) { return titleWeight }
        if matches(word, doc.summary) { return summaryWeight }
        if matches(word, doc.body) { return bodyWeight }
        return 0
    }

    /// Short words ("k", "bb", "dh") must match a whole word, or "k" would
    /// find every "key"; longer ones match a word's start ("bench" finds
    /// "benched").
    static func matches(_ token: String, _ words: [String]) -> Bool {
        if token.count <= 2 { return words.contains(token) }
        return words.contains { $0.hasPrefix(token) }
    }

    /// Lowercased, accents folded, split on anything that isn't a letter
    /// or digit ("fielder's" → "fielder", "s").
    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}
