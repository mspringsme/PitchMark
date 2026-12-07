//
//  GuideViews.swift
//  PitchMark
//
//  The Guide's screens. Content comes only from Guide.json
//  (GuideContent.swift) - nothing here names a feature.
//
//  Ways in: Account → Guide, the sign-in screen's Guide, and the game
//  screen's Key menu / assistant's mode menu (GuidePresenter). A screen's
//  own "?" uses GuideLink(article:), which opens straight on that article.
//

import SwiftUI

enum GuideRoute: Hashable {
    case article(String)
    case role(String)
    case category(String)
    case buttons(String)
}

struct GuideView: View {
    var content: GuideContent = .bundled
    /// Open straight on this article (a screen's "?").
    var startArticleId: String? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var path: [GuideRoute] = []
    @State private var query = ""
    @State private var didOpenStart = false

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationTitle("Guide")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { doneButton }
                .navigationDestination(for: GuideRoute.self) { route in
                    // Done on every page: a "?" opens straight on an
                    // article, with no front page to go back to.
                    destination(route)
                        .toolbar { doneButton }
                }
        }
        .onAppear {
            guard !didOpenStart else { return }
            didOpenStart = true
            if let id = startArticleId, content.article(id) != nil {
                path = [.article(id)]
            }
        }
    }

    private var doneButton: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Done") { dismiss() }
                .accessibilityIdentifier("guide.done")
        }
    }

    @ViewBuilder
    private var root: some View {
        if content.articles.isEmpty {
            ContentUnavailableView("Guide Not Found", systemImage: "book.closed",
                                   description: Text("The Guide couldn't be loaded."))
        } else {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    homeSections
                } else {
                    searchSection
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search: walk, bench, join code…")
        }
    }

    @ViewBuilder
    private var homeSections: some View {
        Section("Start here") {
            ForEach(Array(content.articles(content.startHere).enumerated()), id: \.element.id) { index, article in
                NavigationLink(value: GuideRoute.article(article.id)) {
                    GuideRow(icon: article.icon, title: "\(index + 1). \(article.title)", subtitle: article.summary)
                }
            }
        }
        Section("I'm a…") {
            ForEach(content.roles) { role in
                NavigationLink(value: GuideRoute.role(role.id)) {
                    GuideRow(icon: role.icon, title: role.title, subtitle: role.subtitle)
                }
                .accessibilityIdentifier("guide.role.\(role.id)")
            }
        }
        Section("All topics") {
            ForEach(content.categories.filter { !content.articles($0.articles).isEmpty }) { category in
                NavigationLink(value: GuideRoute.category(category.id)) {
                    GuideRow(icon: category.icon, title: category.title, subtitle: nil)
                }
            }
        }
        Section("What does this button do?") {
            ForEach(content.buttons) { screen in
                NavigationLink(value: GuideRoute.buttons(screen.id)) {
                    GuideRow(icon: screen.icon, title: screen.title, subtitle: nil)
                }
            }
        }
    }

    @ViewBuilder
    private var searchSection: some View {
        let hits = GuideSearch.results(query, in: content)
        if hits.isEmpty {
            Section {
                Text("Nothing found for \u{201C}\(query)\u{201D}. Try another word, or browse All topics.")
                    .foregroundStyle(.secondary)
            }
        } else {
            Section("Results") {
                ForEach(hits) { hit in
                    switch hit {
                    case .article(let article):
                        NavigationLink(value: GuideRoute.article(article.id)) {
                            GuideRow(icon: article.icon, title: article.title, subtitle: article.summary)
                        }
                    case .buttons(let screen):
                        NavigationLink(value: GuideRoute.buttons(screen.id)) {
                            GuideRow(icon: screen.icon, title: "Buttons: \(screen.title)", subtitle: nil)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func destination(_ route: GuideRoute) -> some View {
        switch route {
        case .article(let id):
            if let article = content.article(id) {
                GuideArticleView(article: article, content: content)
            }
        case .role(let id):
            if let role = content.roles.first(where: { $0.id == id }) {
                GuideArticleList(title: role.title, intro: role.subtitle, numbered: true,
                                 articles: content.articles(role.articles))
            }
        case .category(let id):
            if let category = content.categories.first(where: { $0.id == id }) {
                GuideArticleList(title: category.title, intro: nil, numbered: false,
                                 articles: content.articles(category.articles))
            }
        case .buttons(let id):
            if let screen = content.buttonScreen(id) {
                GuideButtonScreenView(screen: screen, content: content)
            }
        }
    }
}

struct GuideRow: View {
    let icon: String
    let title: String
    let subtitle: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color.pitchMarkActiveGray)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

struct GuideArticleList: View {
    let title: String
    let intro: String?
    let numbered: Bool
    let articles: [GuideArticle]

    var body: some View {
        List {
            if let intro {
                Section { Text(intro).foregroundStyle(.secondary) }
            }
            Section {
                ForEach(Array(articles.enumerated()), id: \.element.id) { index, article in
                    NavigationLink(value: GuideRoute.article(article.id)) {
                        GuideRow(icon: article.icon,
                                 title: numbered ? "\(index + 1). \(article.title)" : article.title,
                                 subtitle: article.summary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct GuideArticleView: View {
    let article: GuideArticle
    let content: GuideContent

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: article.icon)
                        .font(.title2)
                        .foregroundStyle(Color.pitchMarkActiveGray)
                    Text(article.title)
                        .font(.title2.weight(.bold))
                        .accessibilityIdentifier("guide.article.title")
                }
                Text(article.summary)
                    .font(.body)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(article.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.callout.weight(.bold).monospacedDigit())
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(Color(.tertiarySystemFill)))
                            Text(GuideText.markdown(step))
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if let tips = article.tips, !tips.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Good to know", systemImage: "lightbulb")
                            .font(.subheadline.weight(.semibold))
                        ForEach(tips, id: \.self) { tip in
                            Text(GuideText.markdown(tip))
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                }

                let related = content.articles(article.related ?? [])
                if !related.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Related")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(related) { other in
                            NavigationLink(value: GuideRoute.article(other.id)) {
                                HStack {
                                    Image(systemName: other.icon).frame(width: 24)
                                    Text(other.title)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption)
                                }
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Text("Checked \(GuideText.date(article.verified))")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The heading already says it; a bar title repeated it.
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct GuideButtonScreenView: View {
    let screen: GuideButtonScreen
    let content: GuideContent

    var body: some View {
        List {
            Section {
                ForEach(screen.items, id: \.label) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: item.icon)
                            .foregroundStyle(Color.pitchMarkActiveGray)
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.label).font(.body.weight(.semibold))
                            Text(item.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            if let id = screen.article, let article = content.article(id) {
                Section("Read next") {
                    NavigationLink(value: GuideRoute.article(article.id)) {
                        GuideRow(icon: article.icon, title: article.title, subtitle: article.summary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(screen.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum GuideText {
    /// Steps use **bold** for button names.
    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }

    static func date(_ ymd: String) -> String {
        let input = DateFormatter()
        input.dateFormat = "yyyy-MM-dd"
        input.locale = Locale(identifier: "en_US_POSIX")
        guard let date = input.date(from: ymd) else { return ymd }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

// MARK: - Ways in

/// Presents the Guide as a sheet. A modifier struct so the game screen's
/// body gains one small frame (see the stack notes on PitchTrackerView in
/// CLAUDE.md), and the one place every entry point shares.
struct GuidePresenter: ViewModifier {
    @Binding var isPresented: Bool
    var articleId: String? = nil

    func body(content: Content) -> some View {
        content.appSheet(isPresented: $isPresented, chrome: .handle) {
            GuideView(startArticleId: articleId)
        }
    }
}

/// A screen's own "?" - opens the Guide on one article. GuideTests checks
/// every `GuideLink(article: "...")` in the source names a real article.
struct GuideLink: View {
    let article: String
    /// 32 pt tall instead of 44, for a row that mustn't grow (the result
    /// sheet, the review header, panels over the zone).
    var compact: Bool = false
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Image(systemName: "questionmark.circle")
                .imageScale(compact ? .medium : .large)
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: compact ? 32 : 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("How to")
        .accessibilityIdentifier("guide.link.\(article)")
        .modifier(GuidePresenter(isPresented: $isPresented, articleId: article))
    }
}
