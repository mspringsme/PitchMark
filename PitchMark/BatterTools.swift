//
//  BatterTools.swift
//  PitchMark
//
//  Batting and Spray beside the game clock (2026-12-10, user): each opens
//  this game's batters (the team at bat first, in batting order); a pick
//  opens their Player Stats or this game's spray chart. Rules first (unit
//  tested), then the small top-level views - the tracker's own type is at
//  the stack limit (CLAUDE.md).
//

import SwiftUI

enum BatterToolsMode: String, Identifiable {
    case stats, spray
    var id: String { rawValue }
    var title: String { self == .stats ? "Batting Stats" : "Spray Chart" }
}

enum BatterTools {
    struct Entry: Identifiable, Equatable {
        let id: UUID
        let jersey: String
        let name: String?
        /// The batter's hitting record. Nil = a bare number, on no roster:
        /// no stats, but this game's spray still works.
        let hitterId: String?
        let teamTitle: String
        let isBatting: Bool

        var label: String { name.map { "#\(jersey) \($0)" } ?? "#\(jersey)" }
    }

    /// This game's batters: the team at bat first, each in batting order.
    static func entries(groups: [LineupBatterGroup], hitterIdByCell: [UUID: String],
                        nameById: [UUID: String]) -> [Entry] {
        groups.sorted { $0.isBatting && !$1.isBatting }.flatMap { group in
            group.cells.map { cell in
                Entry(id: cell.id, jersey: cell.jerseyNumber, name: nameById[cell.id],
                      hitterId: hitterIdByCell[cell.id], teamTitle: group.title, isBatting: group.isBatting)
            }
        }
    }

    static func canOpenStats(_ entry: Entry) -> Bool { entry.hitterId?.isEmpty == false }

    /// A batter's pitches in this game: their lineup spot, else (older
    /// pitches) their jersey.
    static func gameEvents(_ events: [PitchEvent], cellId: UUID, jersey: String) -> [PitchEvent] {
        let id = cellId.uuidString
        let number = jersey.trimmingCharacters(in: .whitespaces)
        return events.filter { event in
            if let batter = event.opponentBatterId, !batter.isEmpty { return batter == id }
            return event.opponentJersey?.trimmingCharacters(in: .whitespaces) == number
        }
    }

    // MARK: The stats sheet's heat map, game by game

    /// Games this batter has pitches in, newest first.
    static func heatmapGames(eventGameIds: [String?], games: [Game]) -> [Game] {
        let ids = Set(eventGameIds.compactMap { $0 })
        return games.filter { ids.contains($0.id ?? "") }.sorted { $0.date > $1.date }
    }

    /// Starts on the current game when they've batted in it, else their
    /// most recent game.
    static func defaultHeatmapGame(focusGameId: String?, games: [Game]) -> String? {
        if let focusGameId, games.contains(where: { $0.id == focusGameId }) { return focusGameId }
        return games.first?.id
    }
}

// MARK: - Views

/// "Batting" and "Spray" beside the clock.
struct BatterToolButton: View {
    let title: String
    let systemImage: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // The icon goes first when the row is tight (a long clock on a
            // 16e), so the clock never gets cut off.
            ViewThatFits(in: .horizontal) {
                Label(title, systemImage: systemImage)
                Text(title)
            }
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color(.systemBackground)))
                .overlay(Capsule().stroke(Color.black.opacity(0.15), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// The batter list: a sheet-hosted List (a Menu loses its place when the
/// game screen re-renders, CLAUDE.md).
struct BatterToolsListSheet: View {
    let mode: BatterToolsMode
    let entries: [BatterTools.Entry]
    let onPick: (BatterTools.Entry) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if entries.isEmpty {
                    Text("No batters in this game's lineup yet.").foregroundStyle(.secondary)
                }
                ForEach(groupTitles, id: \.self) { title in
                    Section(title) {
                        ForEach(entries.filter { $0.teamTitle == title }) { entry in
                            let enabled = mode == .spray || BatterTools.canOpenStats(entry)
                            Button {
                                onPick(entry)
                            } label: {
                                HStack {
                                    Text(entry.label).foregroundStyle(enabled ? Color.primary : Color.secondary)
                                    Spacer()
                                    if !enabled {
                                        Text("Not on a roster").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .disabled(!enabled)
                            .accessibilityIdentifier("batterTools.\(entry.jersey)")
                        }
                    }
                }
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
    }

    private var groupTitles: [String] {
        var seen: [String] = []
        for entry in entries where !seen.contains(entry.teamTitle) { seen.append(entry.teamTitle) }
        return seen
    }
}

/// One batter's spray chart for this game.
struct GameSprayChartSheet: View {
    let title: String
    let events: [PitchEvent]
    @Environment(\.dismiss) private var dismiss

    private var inPlay: [PitchEvent] { events.filter { $0.battedBallTapX != nil && $0.battedBallTapY != nil } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("\(inPlay.count) ball\(inPlay.count == 1 ? "" : "s") in play this game")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("spray.count")
                FieldSprayOverlay(fieldImageName: "FieldImage2", events: inPlay,
                                  homePlateNormalized: CGPoint(x: 0.5, y: 0.69),
                                  focalNormalized: CGPoint(x: 0.5, y: 0.45), overscan: 1.0)
                    .frame(maxWidth: .infinity)
                    .frame(height: 360)
                    .clipped()
                    .allowsHitTesting(false)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Spacer()
            }
            .padding()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct BatterSprayTarget: Identifiable {
    let id: UUID
    let title: String
    let events: [PitchEvent]
}

/// The list, then the stats or spray sheet - one after the other, never
/// stacked. A modifier so the tracker's body stays small.
struct BatterToolsPresenter: ViewModifier {
    @ObservedObject var ui: TrackerUIState
    let entries: () -> [BatterTools.Entry]
    let gameEvents: () -> [PitchEvent]
    let games: [Game]
    let currentGameId: String?

    @EnvironmentObject private var authManager: AuthManager
    @State private var pendingStats: LineupStatsTarget?
    @State private var pendingSpray: BatterSprayTarget?
    @State private var stats: LineupStatsTarget?
    @State private var spray: BatterSprayTarget?

    func body(content: Content) -> some View {
        content
            .appSheet(item: $ui.batterToolsMode, onDismiss: {
                if let pendingStats { stats = pendingStats }
                if let pendingSpray { spray = pendingSpray }
                pendingStats = nil
                pendingSpray = nil
            }, chrome: .handle) { mode in
                BatterToolsListSheet(mode: mode, entries: entries()) { entry in
                    switch mode {
                    case .stats:
                        if let hitterId = entry.hitterId {
                            pendingStats = LineupStatsTarget(hitterId: hitterId, name: entry.name ?? "#\(entry.jersey)")
                        }
                    case .spray:
                        pendingSpray = BatterSprayTarget(
                            id: entry.id, title: "Spray · \(entry.label)",
                            events: BatterTools.gameEvents(gameEvents(), cellId: entry.id, jersey: entry.jersey))
                    }
                    ui.batterToolsMode = nil
                }
            }
            .appSheet(item: $stats, chrome: .handle) { target in
                HitterStatsView(
                    hitter: Hitter(id: target.hitterId, name: target.name, ownerUid: ""),
                    combinedHitterIds: [target.hitterId],
                    games: games,
                    teams: [],
                    focusGameId: currentGameId
                )
                .environmentObject(authManager)
                .fixedAppDynamicType()
            }
            .appSheet(item: $spray, chrome: .handle) { target in
                GameSprayChartSheet(title: target.title, events: target.events)
            }
    }
}

// MARK: - The batter buttons' badges (2026-12-10, user)

/// Top-left: the batter's average for their team this season (".355",
/// "NA"); top-right: this game's hits-at bats ("1-1").
struct BatterBadge: Equatable {
    var average: String
    var game: String
}

enum BatterBadges {
    /// ".355", "1.000"; "NA" with no at-bats or no record.
    static func averageText(_ line: HittingStatLine?) -> String {
        guard let line, line.atBats > 0 else { return "NA" }
        return HittingStatLine.formatRate(line.average)
    }

    /// "1-1": hits - at-bats (walks and HBP aren't at-bats).
    static func gameRecord(_ line: HittingStatLine) -> String {
        "\(line.hits)-\(line.atBats)"
    }

    /// A season: spring (Mar-May), summer, fall, winter (Dec-Feb, named for
    /// the December it starts in).
    struct Season: Hashable {
        let name: TeamSeason
        let year: Int

        init(date: Date) {
            let calendar = Calendar(identifier: .gregorian)
            let month = calendar.component(.month, from: date)
            let year = calendar.component(.year, from: date)
            switch month {
            case 3...5: name = .spring; self.year = year
            case 6...8: name = .summer; self.year = year
            case 9...11: name = .fall; self.year = year
            case 12: name = .winter; self.year = year
            default: name = .winter; self.year = year - 1
            }
        }
    }

    /// The team's other games that count in stats - the open game's
    /// pitches come live from the tracker. A team is one season (every team
    /// is made with its season and year), so this is the season. A
    /// calendar-season cut (2026-12-10, first try) called December winter
    /// and dropped a fall team's whole season: every average read NA.
    static func seasonGames(_ games: [Game], teamId: String, currentGame: Game,
                            countsInStats: (Game) -> Bool) -> [Game] {
        games.filter { game in
            game.id != currentGame.id
                && (game.teamId == teamId || game.awayTeamId == teamId)
                && countsInStats(game)
        }
    }

    /// One batter's average for a team: the team's batting pitches (its
    /// season games plus this one), this batter's line.
    static func average(hitterId: String?, teamId: String, events: [PitchEvent], games: [Game],
                        rosterHitterIds: Set<String>) -> String {
        guard let hitterId, !hitterId.isEmpty else { return "NA" }
        let batting = TeamBatting.battingEvents(events, teamId: teamId, games: games, rosterHitterIds: rosterHitterIds)
        return averageText(TeamBatting.playerLine(hitterId: hitterId, battingEvents: batting, runnerEvents: []))
    }
}
