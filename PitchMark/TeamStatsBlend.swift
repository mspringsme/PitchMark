//
//  TeamStatsBlend.swift
//  PitchMark
//
//  A parent's own tracked games blended into a joined team's stats, on
//  their phone only (2026-12-02, user's call C):
//
//    the game                        their child           everyone else
//    both tracked it                 parent's game         coach's game
//    only the parent tracked it      parent's game         parent's game
//    only the coach tracked it       coach's game          coach's game
//
//  "Both tracked it" = both games were started from the same schedule entry
//  (`Game.scheduledGameId`) - never matched by date. Fielding in a game both
//  tracked: the team's totals stay the coach's; the child's own line comes
//  from the parent's game (`FieldingLedger(childOnly:)`). Nothing blended is
//  written anywhere.
//

import Foundation

enum TeamStatsBlend {
    /// The parent's children on this team (My Players): their Hitter and
    /// Pitcher ids, from the roster rows.
    struct MyPlayers: Equatable {
        var hitterIds: Set<String> = []
        var pitcherIds: Set<String> = []

        var isEmpty: Bool { hitterIds.isEmpty && pitcherIds.isEmpty }

        init(hitterIds: Set<String> = [], pitcherIds: Set<String> = []) {
            self.hitterIds = hitterIds
            self.pitcherIds = pitcherIds
        }

        init(rosterRows: [TeamPlayer]) {
            hitterIds = Set(rosterRows.compactMap(\.hitterId))
            pitcherIds = Set(rosterRows.compactMap(\.pitcherId))
        }

        /// A pitch that's the child's: they batted or pitched it.
        func owns(_ event: PitchEvent) -> Bool {
            hitterIds.contains(event.hitterId ?? "") || pitcherIds.contains(event.pitcherId ?? "")
        }

        func owns(_ runner: RunnerEvent) -> Bool {
            hitterIds.contains(runner.runner.hitterId ?? "")
        }
    }

    /// Which of the parent's games is the same game as one of the coach's.
    struct Pairing: Equatable {
        /// Coach's game id -> the parent's game id.
        var mineFor: [String: String] = [:]
        /// The parent's games the coach didn't track (or that weren't
        /// started from the schedule).
        var extraMine: [String] = []
    }

    static func pair(coach: [Game], mine: [Game]) -> Pairing {
        var coachByEntry: [String: String] = [:]
        for game in coach {
            guard let id = game.id, let entry = game.scheduledGameId, !entry.isEmpty else { continue }
            coachByEntry[entry] = coachByEntry[entry] ?? id
        }
        var pairing = Pairing()
        for game in mine {
            guard let id = game.id else { continue }
            if let entry = game.scheduledGameId, !entry.isEmpty, let coachId = coachByEntry[entry],
               pairing.mineFor[coachId] == nil {
                pairing.mineFor[coachId] = id
            } else {
                pairing.extraMine.append(id)
            }
        }
        return pairing
    }

    /// The games the stats screens list: the coach's, plus the parent's
    /// that aren't the same game as one of them.
    static func statsGames(coach: [Game], mine: [Game]) -> [Game] {
        let extra = Set(pair(coach: coach, mine: mine).extraMine)
        return (coach + mine.filter { extra.contains($0.id ?? "") }).sorted { $0.date > $1.date }
    }

    /// "Includes N games you tracked": the parent's games that changed
    /// anything - every extra one, and a paired one once My Players is set.
    static func gamesYouTracked(_ pairing: Pairing, players: MyPlayers) -> Int {
        pairing.extraMine.count + (players.isEmpty ? 0 : pairing.mineFor.count)
    }

    /// One game both tracked: the child's pitches from the parent's game,
    /// everyone else's from the coach's. No My Players = the coach's.
    static func pitches(coach: [PitchEvent], mine: [PitchEvent], players: MyPlayers) -> [PitchEvent] {
        guard !players.isEmpty else { return coach }
        return coach.filter { !players.owns($0) } + mine.filter { players.owns($0) }
    }

    static func runners(coach: [RunnerEvent], mine: [RunnerEvent], players: MyPlayers) -> [RunnerEvent] {
        guard !players.isEmpty else { return coach }
        return coach.filter { !players.owns($0) } + mine.filter { players.owns($0) }
    }

    struct Fielding: Equatable {
        /// Counted for the team and every player.
        var shared: [PitchEvent] = []
        /// The child's own credits only (`FieldingLedger(childOnly:)`).
        var childOnly: [PitchEvent] = []
    }

    /// One game both tracked: the coach's pitches with the child taken out
    /// of the defense (their spot still counts for the team), and the
    /// parent's pitches holding only the child's spots.
    static func fielding(coach: [PitchEvent], mine: [PitchEvent], players: MyPlayers) -> Fielding {
        guard !players.hitterIds.isEmpty else { return Fielding(shared: coach) }
        let shared = coach.map { event -> PitchEvent in
            var e = event
            e.defense = event.defense?.map { slot in
                var s = slot
                if players.hitterIds.contains(slot.hitterId ?? "") { s.hitterId = nil }
                return s
            }
            return e
        }
        let childOnly = mine.compactMap { event -> PitchEvent? in
            guard let defense = event.defense else { return nil }
            let kept = defense.filter { players.hitterIds.contains($0.hitterId ?? "") }
            guard !kept.isEmpty else { return nil }
            var e = event
            e.defense = kept
            return e
        }
        return Fielding(shared: shared, childOnly: childOnly)
    }

    /// Every game's pitches, blended - `coach` and `mine` keyed by game id.
    static func allPitches(coach: [String: [PitchEvent]], mine: [String: [PitchEvent]],
                           pairing: Pairing, players: MyPlayers) -> [PitchEvent] {
        var out: [PitchEvent] = []
        for (gameId, events) in coach {
            if let mineId = pairing.mineFor[gameId] {
                out += pitches(coach: events, mine: mine[mineId] ?? [], players: players)
            } else {
                out += events
            }
        }
        for id in pairing.extraMine { out += mine[id] ?? [] }
        return out
    }

    static func allRunners(coach: [String: [RunnerEvent]], mine: [String: [RunnerEvent]],
                           pairing: Pairing, players: MyPlayers) -> [RunnerEvent] {
        var out: [RunnerEvent] = []
        for (gameId, events) in coach {
            if let mineId = pairing.mineFor[gameId] {
                out += runners(coach: events, mine: mine[mineId] ?? [], players: players)
            } else {
                out += events
            }
        }
        for id in pairing.extraMine { out += mine[id] ?? [] }
        return out
    }

    static func allFielding(coach: [String: [PitchEvent]], mine: [String: [PitchEvent]],
                            pairing: Pairing, players: MyPlayers) -> Fielding {
        var out = Fielding()
        for (gameId, events) in coach {
            if let mineId = pairing.mineFor[gameId] {
                let blended = fielding(coach: events, mine: mine[mineId] ?? [], players: players)
                out.shared += blended.shared
                out.childOnly += blended.childOnly
            } else {
                out.shared += events
            }
        }
        for id in pairing.extraMine { out.shared += mine[id] ?? [] }
        return out
    }

    /// Tracking a game for a team someone else created: its pitches never
    /// go into that coach's career records (/pitchers, /hitters - theirs,
    /// and the rules refuse it). Your own team's games still write them.
    static func writesCareerCopies(game: Game?, uid: String?) -> Bool {
        guard let owner = game?.teamOwnerUid, !owner.isEmpty else { return true }
        return owner == uid
    }
}
