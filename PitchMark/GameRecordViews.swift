//
//  GameRecordViews.swift
//  PitchMark
//
//  The quick Final Score sheet and a past game's summary card (2026-12-01).
//  Rules: GameRecord.swift.
//

import SwiftUI

/// What a Final Score sheet saves.
struct FinalScoreAnswer: Equatable {
    var final: FinalScore
    /// A Friendly's "count it in the team record?" (nil for other kinds).
    var countsInRecord: Bool?
}

/// Us / Them, two taps each way. A Friendly also asks whether it counts in
/// the team record before Save turns on. Never locks the game.
struct FinalScoreSheet: View {
    let title: String
    var usLabel: String = "Us"
    var themLabel: String = "Them"
    let kind: GameKind?
    /// Shown under the score: where this final goes.
    var footnote: String? = nil
    let onSave: (FinalScoreAnswer) -> Void
    /// Clear an existing final. Nil = nothing to clear.
    var onClear: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var us: Int
    @State private var them: Int
    @State private var counts: Bool?

    init(title: String, usLabel: String = "Us", themLabel: String = "Them", kind: GameKind?,
         start: FinalScore?, countsInRecord: Bool?, footnote: String? = nil,
         onSave: @escaping (FinalScoreAnswer) -> Void, onClear: (() -> Void)? = nil) {
        self.title = title
        self.usLabel = usLabel
        self.themLabel = themLabel
        self.kind = kind
        self.footnote = footnote
        self.onSave = onSave
        self.onClear = onClear
        _us = State(initialValue: start?.ours ?? 0)
        _them = State(initialValue: start?.theirs ?? 0)
        _counts = State(initialValue: countsInRecord)
    }

    private var asksRecord: Bool { GameRecordRules.asksAboutRecord(kind: kind) }
    private var canSave: Bool { !asksRecord || counts != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    scoreRow(usLabel, value: $us, id: "finalScore.us")
                    scoreRow(themLabel, value: $them, id: "finalScore.them")
                    HStack {
                        Text("Result")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(FinalScore(ours: us, theirs: them).label)
                            .font(.headline.monospacedDigit())
                            .accessibilityIdentifier("finalScore.result")
                    }
                } footer: {
                    if let footnote { Text(footnote) }
                }
                if asksRecord {
                    Section {
                        Picker("Count this Friendly in the team record?", selection: $counts) {
                            Text("Choose").tag(Bool?.none)
                            Text("Yes, count it").tag(Bool?.some(true))
                            Text("No").tag(Bool?.some(false))
                        }
                        .accessibilityIdentifier("finalScore.countsInRecord")
                    } footer: {
                        Text("Games always count; Scrimmages never do.")
                    }
                }
                if let onClear {
                    Section {
                        Button("Remove Final Score", role: .destructive) {
                            onClear()
                            dismiss()
                        }
                        .accessibilityIdentifier("finalScore.clear")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { GuideLink(article: "final-scores") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(FinalScoreAnswer(final: FinalScore(ours: us, theirs: them),
                                                countsInRecord: asksRecord ? counts : nil))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                    .accessibilityIdentifier("finalScore.save")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func scoreRow(_ label: String, value: Binding<Int>, id: String) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Text("\(value.wrappedValue)")
                .font(.title2.weight(.bold).monospacedDigit())
                .frame(minWidth: 36)
                .accessibilityIdentifier("\(id).value")
            Stepper(label, value: value, in: 0...99)
                .labelsHidden()
                .accessibilityIdentifier(id)
        }
    }
}

/// The Final score section inside the schedule's game editors (single
/// game, tourney game): a Final switch, then Us / Them, and a Friendly's
/// record question.
struct FinalScoreFields: View {
    @Binding var ours: Int?
    @Binding var theirs: Int?
    @Binding var finalizedAt: Date?
    var kind: GameKind? = nil
    var countsInRecord: Binding<Bool?>? = nil

    var body: some View {
        Section {
            Toggle("Final", isOn: Binding(
                get: { finalizedAt != nil },
                set: { on in
                    if on {
                        finalizedAt = finalizedAt ?? Date()
                        ours = ours ?? 0
                        theirs = theirs ?? 0
                    } else {
                        finalizedAt = nil
                        ours = nil
                        theirs = nil
                        countsInRecord?.wrappedValue = nil
                    }
                }))
                .accessibilityIdentifier("gameEditor.final")
            if finalizedAt != nil {
                Stepper("Us: \(ours ?? 0)", value: Binding(get: { ours ?? 0 }, set: { ours = $0 }), in: 0...99)
                    .accessibilityIdentifier("gameEditor.us")
                Stepper("Them: \(theirs ?? 0)", value: Binding(get: { theirs ?? 0 }, set: { theirs = $0 }), in: 0...99)
                    .accessibilityIdentifier("gameEditor.them")
                if GameRecordRules.asksAboutRecord(kind: kind), let countsInRecord {
                    Picker("Count in team record?", selection: countsInRecord) {
                        Text("Choose").tag(Bool?.none)
                        Text("Yes").tag(Bool?.some(true))
                        Text("No").tag(Bool?.some(false))
                    }
                }
            }
        } header: {
            Text("Final score")
        } footer: {
            Text("Families see it on the schedule, and it counts in the team record (Scrimmages never do).")
        }
    }
}

/// What a Final Score sheet is for: the labels, where it starts, and
/// where the answer goes (this person's game, the team's entry, or both).
struct FinalScoreRequest: Identifiable {
    let id = UUID()
    var title: String
    var usLabel: String
    var themLabel: String
    var kind: GameKind?
    var start: FinalScore?
    var countsInRecord: Bool?
    var footnote: String?
    var hadFinal: Bool
    /// This person's own tracked game, if any.
    var gameId: String?
    /// The team's schedule entry, only when this person may write it.
    var officialEntry: TeamSchedule.Entry?
}

/// Presents the Final Score sheet; nil answer = cleared. A modifier so
/// Home's type doesn't grow.
struct FinalScoreSheets: ViewModifier {
    @Binding var request: FinalScoreRequest?
    /// The LAST tile's game: always its summary, even a game from earlier
    /// today that isn't finalized (the Games list opens the tracker then).
    @Binding var summaryItem: HomeGameList.Item?
    let summary: (HomeGameList.Item) -> AnyView
    let onAnswer: (FinalScoreAnswer?, FinalScoreRequest) -> Void

    init(request: Binding<FinalScoreRequest?>,
         summaryItem: Binding<HomeGameList.Item?> = .constant(nil),
         summary: @escaping (HomeGameList.Item) -> AnyView = { _ in AnyView(EmptyView()) },
         onAnswer: @escaping (FinalScoreAnswer?, FinalScoreRequest) -> Void) {
        _request = request
        _summaryItem = summaryItem
        self.summary = summary
        self.onAnswer = onAnswer
    }

    func body(content: Content) -> some View {
        content
            .appSheet(item: $summaryItem) { item in summary(item) }
            .appSheet(item: $request, chrome: .handle) { r in
            FinalScoreSheet(title: r.title, usLabel: r.usLabel, themLabel: r.themLabel, kind: r.kind,
                            start: r.start, countsInRecord: r.countsInRecord, footnote: r.footnote,
                            onSave: { onAnswer($0, r) },
                            onClear: r.hadFinal ? { onAnswer(nil, r) } : nil)
        }
    }
}

/// "Remove from Schedule?" for a team's single game, at Home's root (a
/// dialog on a row only takes taps inside the row - CLAUDE.md).
struct ScheduleEntryRemovalDialog: ViewModifier {
    @Binding var pending: TeamScheduledGame?
    let onRemove: (TeamScheduledGame) -> Void
    // The dialog sets its flag false before running an action, so it gets
    // its own Bool and its own copy of the game (CLAUDE.md, Call Sheet).
    @State private var showing = false
    @State private var target: TeamScheduledGame? = nil

    func body(content: Content) -> some View {
        content
            .onChange(of: pending?.id) { _, id in
                guard id != nil, let game = pending else { return }
                target = game
                showing = true
                pending = nil
            }
            .appConfirmationDialog(
                isPresented: $showing,
                title: "Remove from Schedule?",
                message: "For a game added by mistake. Families stop seeing it. If it was called off, Mark Canceled keeps it on the schedule instead.",
                primaryTitle: "Remove",
                primaryRole: .destructive,
                primaryAction: {
                    if let game = target { onRemove(game) }
                    target = nil
                },
                secondaryTitle: "Cancel",
                secondaryAction: { target = nil }
            )
    }
}

/// A past game at a glance: final score and result, the team's record
/// after it, when and where, and what to do next.
struct PastGameCard: View {
    let title: String
    let date: Date
    let kindOrTourney: String?
    let canceled: Bool
    /// What this person sees as the final: their own, else the official.
    let final: FinalScore?
    /// The tracked game's last scoreboard, shown (as not final) when
    /// there's no final yet - what the LAST tile showed.
    var scoreboard: FinalScore? = nil
    /// The team's record right after this game, when it counted.
    var recordAfter: TeamRecord? = nil
    var teamName: String? = nil
    let details: NewGameDetails
    /// Nil = this person can't enter a final here (a Family on a team game).
    var onFinalScore: (() -> Void)? = nil
    var onOpenGame: (() -> Void)? = nil
    /// The game's summary (GameSummaryLoader), for a tracked game.
    var summary: AnyView? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if canceled {
                    Section {
                        Label("This game was canceled", systemImage: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                            .font(.headline)
                    }
                }
                Section {
                    if let final {
                        HStack(alignment: .firstTextBaseline) {
                            Text(final.result == .win ? "Win" : final.result == .loss ? "Loss" : "Tie")
                                .font(.title3.weight(.bold))
                            Spacer()
                            Text("\(final.ours)–\(final.theirs)")
                                .font(.largeTitle.weight(.bold).monospacedDigit())
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("pastGame.final")
                        if let recordAfter {
                            row("Record after", "\(recordAfter.label)\(teamName.map { " · \($0)" } ?? "")")
                        }
                    } else {
                        Text("No final score yet")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("pastGame.noFinal")
                        if let scoreboard {
                            row("Scoreboard", "\(scoreboard.ours)–\(scoreboard.theirs) · not final")
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("pastGame.scoreboard")
                        }
                    }
                    if let onFinalScore {
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { onFinalScore() }
                        } label: {
                            Label(final == nil ? "Add Final Score" : "Edit Final Score", systemImage: "number.square")
                                .font(.headline)
                        }
                        .accessibilityIdentifier("pastGame.finalScore")
                    }
                }
                if let summary { summary }
                Section {
                    row("When", date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().hour().minute()))
                    if let kindOrTourney { row("Type", kindOrTourney) }
                    let field = details.field.trimmingCharacters(in: .whitespaces)
                    if !field.isEmpty { row("Field", field.lowercased().hasPrefix("field") ? field : "Field \(field)") }
                    let notes = details.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !notes.isEmpty { row("Notes", notes) }
                }
                if !details.venue.isEmpty {
                    Section("Where it was played") {
                        TourneyDirectionsRow(place: details.venue)
                    }
                }
                if let onOpenGame {
                    Section {
                        Button {
                            dismiss()
                            onOpenGame()
                        } label: {
                            Label("Open Game", systemImage: "baseball")
                        }
                        .accessibilityIdentifier("pastGame.open")
                    } footer: {
                        Text("Its pitch cards, and each pitcher's game summary.")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("pastGame.card")
        }
        // A summary's Replay (GameSummary) opens from here, the card's root.
        .modifier(CardReplayPresenter(autoPlayId: .constant(nil)))
        .modifier(GameClipPresenter())
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
    }
}

/// "W 5–3" on a game row; "Add final" when a past game has none and this
/// person can enter one.
struct GameRowScore: View {
    let final: FinalScore?
    var onAddFinal: (() -> Void)? = nil

    var body: some View {
        if let final, let onAddFinal {
            // A final this person may change: the badge edits it.
            Button(action: onAddFinal) { badge(final) }
                .buttonStyle(.plain)
                .accessibilityHint("Edits the final score")
        } else if let final {
            badge(final)
        } else if let onAddFinal {
            Button(action: onAddFinal) {
                Label("Add final", systemImage: "plus")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(Color.pitchMarkActiveGray)
            .accessibilityIdentifier("gameRow.addFinal")
        }
    }

    private func badge(_ final: FinalScore) -> some View {
            Text(final.label)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color(.secondarySystemFill)))
                .accessibilityLabel("Final \(final.label), \(final.result == .win ? "won" : final.result == .loss ? "lost" : "tied") \(final.ours) to \(final.theirs)")
                .accessibilityIdentifier("gameRow.final")
    }
}

#Preview("Final Score - Friendly") {
    FinalScoreSheet(title: "Reds vs. Hawks", usLabel: "Reds", themLabel: "Hawks", kind: .friendly,
                    start: FinalScore(ours: 5, theirs: 3), countsInRecord: nil,
                    footnote: "Also goes on the Reds' schedule, so families see it.", onSave: { _ in })
}

#Preview("Past game") {
    PastGameCard(title: "Reds vs. Hawks", date: Date(), kindOrTourney: "Summer Slam", canceled: false,
                 final: FinalScore(ours: 5, theirs: 3), recordAfter: TeamRecord(wins: 4, losses: 1),
                 teamName: "Reds", details: NewGameDetails(field: "7", notes: "Away jerseys"),
                 onFinalScore: {}, onOpenGame: {})
}
