//
//  Games.swift
//  PitchMark
//
//  Created by Mark Springer on 11/1/25.
//
import SwiftUI
import FirebaseFirestore





struct JerseyCell: Identifiable {
    let id: UUID
    var jerseyNumber: String
    init(id: UUID = UUID(), jerseyNumber: String) {
        self.id = id
        self.jerseyNumber = jerseyNumber
    }
}

//hi    

struct JerseyCellView: View {
    let cell: JerseyCell
    /// The game screen's at-bat column (2026-12-08): the batter's last name
    /// under the number, in a wider button. The number keeps its size.
    var lastName: String? = nil
    var size: CGSize = CGSize(width: 40, height: 40)
    /// The at-bat column's badges (2026-12-10): season average top-left,
    /// this game's H-AB top-right. Nil = none (Display, other lists).
    var topLeft: String? = nil
    var topRight: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            if topLeft != nil || topRight != nil {
                HStack(spacing: 0) {
                    Text(topLeft ?? "")
                        .accessibilityIdentifier("batter.avg")
                    Spacer(minLength: 2)
                    Text(topRight ?? "")
                        .accessibilityIdentifier("batter.game")
                }
                .font(.system(size: 9, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .opacity(0.75)
                .padding(.horizontal, 4)
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
            Text(cell.jerseyNumber)
                .font(.headline)
            if let lastName {
                Text(lastName)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 2)
            }
            Spacer(minLength: 0)
        }
            .frame(width: size.width, height: size.height)
            .background(Color.clear)
            .cornerRadius(6)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3), lineWidth: 1))
    }
}

let sampleJerseyCells: [JerseyCell] = [
]

/// Shown as "Call Pitches" / "Track Game" (2026-11-02). The raw values
/// stay coach/scout - they're stored on every saved pitch.
enum TrackingMode: String, Codable, CaseIterable {
    case coach
    case scout

    var displayName: String {
        switch self {
        case .coach:
            return "Call Pitches"
        case .scout:
            return "Track Game"
        }
    }
}

/// Which side's pitcher PitchTrackerView is currently tracking. Local/
/// ephemeral per device - not written to Game, since different viewers of
/// the same game may legitimately be looking at different sides, and it
/// always resets to .home when a game is (re)chosen.
enum GameSide: String, CaseIterable {
    case home
    case away

    /// **Fallback only.** Every side label in the tracker - the pitching
    /// toggle, the header score pills, the Score row's steppers - shows the
    /// actual team name now, via `PitchTrackerView.sideLabel(for:maxLength:)`.
    /// These two strings are what that falls back to when a side has no team
    /// linked yet (a game made before the new-game card asked for both sides,
    /// or one where the coach skipped a side).
    var displayName: String {
        switch self {
        case .home: return "Us"
        case .away: return "Them"
        }
    }
}

struct Game: Identifiable, Codable {
    // Firestore doc id
    @DocumentID var id: String?

    // Core
    var opponent: String
    var date: Date
    var createdAt: Date = Date()
    var archivedAt: Date? = nil
    var teamId: String? = nil
    /// Set when this game was tracked for a team someone else created (a
    /// team you joined, 2026-12-02): that team's creator. Its pitches never
    /// go into their career records (TeamStatsBlend.writesCareerCopies).
    var teamOwnerUid: String? = nil
    /// Game, Friendly or Scrimmage (2026-11-24). Nil = a Game (every game
    /// saved before).
    var kind: GameKind? = nil
    /// A Friendly or Scrimmage the coach chose to keep out of stats when
    /// tracking began. Nil/false = counts.
    var leftOutOfStats: Bool? = nil
    /// The team-schedule entry this game was tracked from (a tourney game's
    /// or single game's id), so the calendar shows it once.
    var scheduledGameId: String? = nil
    /// The rest of the game's details from the New Game form (2026-11-24):
    /// arrive by, where it's played, field and notes. All optional -
    /// older games have none.
    var arriveAt: Date? = nil
    var venueName: String? = nil
    var venueAddress: String? = nil
    var venueLatitude: Double? = nil
    var venueLongitude: Double? = nil
    var field: String? = nil
    var notes: String? = nil
    // Which Team's roster is the opponent for this game, so PitchTrackerView
    // can track the away pitcher's pitches to our batter alongside our own
    // pitcher, switchable mid-game. Optional - most games never set this.
    var awayTeamId: String? = nil
    // TeamPlayer ids from the away roster to actually show in the "Select
    // Batter" scroll (not every hitter-capable player on a large roster is
    // necessarily worth tracking). nil or empty = no restriction, show the
    // whole roster - this is what every game had before the feature existed,
    // and what a game stays at until the coach deliberately narrows it.
    var activeAwayBatterIds: [String]? = nil

    // Lineup / participants
    var jerseyNumbers: [String] = []
    var batterIds: [String]? = nil
    // Which jersey cell is which roster hitter: batterId (the cell's UUID
    // string) -> TeamPlayer.hitterId. This is what lets the At Bat scroll
    // scope itself to whoever is actually batting - without it every
    // restored cell looks unlinked and the scroll fails open, showing both
    // teams' cells on both sides of the Us/Them toggle.
    //
    // A map rather than a third parallel array on purpose: it needs no
    // agreement with jerseyNumbers/batterIds ordering (the one invariant
    // those two already have to maintain across seven rehydration sites and
    // the live merge), stale keys are harmless, and a cell added on another
    // device simply has no entry.
    var hitterIdByBatterId: [String: String]? = nil
    /// This game's field positions: batterId -> "SS", "CF", ... set from
    /// the gear sheet (LineupFieldPositions). Same targeted-write rule as
    /// the map above.
    var fieldPositionByBatterId: [String: String]? = nil
    var participants: [String: Bool] = [:]
    var selectedBatterId: String? = nil
    var selectedBatterJersey: String? = nil
    
    // Scoreboard
    var balls: Int = 0
    var strikes: Int = 0
    var hits: Int = 0
    var walks: Int = 0
    var inning: Int = 1
    /// Bottom of the inning (2026-12-09). Optional: older games have none
    /// (top).
    var inningBottom: Bool? = nil
    var us: Int = 0
    var them: Int = 0
    var progressUpdatedAt: Date? = nil
    /// When the game actually started (2026-11-30): set once, with the
    /// first real activity saved from the owner's tracker (a pitch, count,
    /// hit, walk, run or a later inning) - never the scheduled time. Nil on
    /// every game before this and on games started from older builds.
    /// Drives Home's Last / Live timer (LastLive.swift).
    var startedAt: Date? = nil
    /// The final score this user entered (2026-12-01, GameRecord.swift):
    /// set by "Final Score", editable later, never locks the game. Kept
    /// apart from the live `us`/`them` so later tracking can't change it.
    var finalUs: Int? = nil
    var finalThem: Int? = nil
    var finalizedAt: Date? = nil
    /// A Friendly's answer to "count it in the team record?" (nil = not
    /// asked; Games always count, Scrimmages never).
    var countsInRecord: Bool? = nil

    // Shared “pending pitch” state (owner sets; joiner reads; joiner can clear)
    var pending: PendingPitch? = nil
    var templateName: String? = nil
    var lastTemplateId: String? = nil
    var lastPitcherId: String? = nil
    var trackingMode: TrackingMode? = .coach

    var isArchived: Bool {
        archivedAt != nil
    }

    // MARK: - Nested types

    struct PendingPitch: Codable, Equatable {
        var isActive: Bool = false
        var id: String? = nil              // UUID string for correlation
        var label: String? = nil           // whatever you use to highlight UI
        var pitch: String? = nil           // called pitch name
        var location: String? = nil        // called location token/string
        var batterSide: String? = nil      // "L"/"R" or however you store it
        var createdAt: Date? = nil         // optional: when it was initiated
        var createdByUid: String? = nil    // optional: owner uid
        var isStrike: Bool? = nil  // "L" or "R"
    }

    // MARK: - Convenience

    var hasActivePendingPitch: Bool {
        pending?.isActive == true
    }

    // Minimal init (only what you truly need to create a new game)
    init(
        id: String? = nil,
        opponent: String,
        date: Date,
        jerseyNumbers: [String],
        batterIds: [String]? = nil,
        trackingMode: TrackingMode? = .coach
    ) {
        self.id = id
        self.opponent = opponent
        self.date = date
        self.jerseyNumbers = jerseyNumbers
        self.batterIds = batterIds
        self.trackingMode = trackingMode
    }
}

extension Game {
    /// Whether this game counts toward a viewer's stats: an open game always
    /// does; an archived one only if the viewer chose to keep it
    /// (`users/{uid}/meta/statsPreferences`). Every stats screen goes through
    /// `AuthManager.gameCountsInStats`, which asks this.
    func countsInStats(includedArchivedIds: Set<String>) -> Bool {
        // A Friendly or Scrimmage left out when tracking began.
        if leftOutOfStats == true { return false }
        guard isArchived else { return true }
        guard let id else { return false }
        return includedArchivedIds.contains(id)
    }
}


/// What kind of game (2026-11-24): a Game counts in stats; a Friendly or
/// Scrimmage asks when tracking begins (`GameKind.asksAboutStats`).
enum GameKind: String, Codable, CaseIterable, Identifiable {
    case game, friendly, scrimmage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .game: return "Game"
        case .friendly: return "Friendly"
        case .scrimmage: return "Scrimmage"
        }
    }

    /// Whether starting to track one asks "Count this in season stats?".
    var asksAboutStats: Bool { self != .game }
}
