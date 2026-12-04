//
//  LastLive.swift
//  PitchMark
//
//  Home's top-right "Last / Live" tile (2026-11-30), the mirror of the
//  NEXT tile. Plain rules here, kept out of the view so they can be
//  tested and reproduced on Android:
//
//  - The app has no game status (no Final, no end time), so - user's
//    calls - LIVE = the game open in this phone's tracker, started, with
//    scoring activity in the last `staleAfter` (4h, the live-room
//    lifetime). Close Game, or 4h with no activity, ends LIVE.
//  - LAST = the most recent started game that isn't live. A game never
//    started (a scheduled one) never counts.
//  - Only this coach's own games (a game whose participants don't include
//    them - another account's, or a stale list after an account switch -
//    is ignored). Joined live rooms are left out (no score on Home).
//  - Elapsed time counts from `Game.startedAt`, set once when the first
//    real activity of a game is saved; games without it show no timer.
//

import Foundation
import Combine

enum LastLiveCard {
    static let staleAfter: TimeInterval = 4 * 3600

    enum Result: String, Equatable {
        case win = "W", loss = "L", tie = "T"
    }

    struct Live: Equatable {
        var gameId: String
        var opponent: String
        var us: Int
        var them: Int
        var inning: Int
        /// Nil = no saved start, so no timer.
        var startedAt: Date?
        /// False when the games list couldn't be refreshed from the server
        /// - shown, but not as a confirmed live game.
        var isConfirmed: Bool
    }

    struct Last: Equatable {
        var gameId: String
        var opponent: String
        var us: Int
        var them: Int
        var date: Date
        var result: Result?
        /// A team schedule entry's official final, not a tracked game
        /// (2026-12-01: a coach who only enters finals on the schedule
        /// saw "No games yet").
        var isScheduled = false
    }

    /// A finished game on the team schedule that nobody here tracked.
    struct ScheduledFinal: Equatable {
        var id: String
        var opponent: String
        var final: FinalScore
        var date: Date
        /// When the final was entered (else the game's time).
        var finalizedAt: Date?
    }

    enum State: Equatable {
        /// Nothing loaded yet - never flash "No games yet".
        case loading
        case live(Live)
        case last(Last)
        case empty
    }

    /// Where the games list stands (`GamesLoadStatus`).
    enum Load: String, Equatable {
        case notStarted, loading, cached, confirmed, failed
    }

    static func opponentName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Opponent" : trimmed
    }

    /// Real play on the saved scoreboard, or a saved start. Opening a game
    /// stamps `progressUpdatedAt` without any play, so that alone isn't it.
    static func hasStarted(_ game: Game) -> Bool {
        game.startedAt != nil || game.finalizedAt != nil
            || game.us > 0 || game.them > 0 || game.hits > 0 || game.walks > 0
            || game.balls > 0 || game.strikes > 0 || game.inning > 1
    }

    /// When the game last moved.
    static func lastActivity(_ game: Game) -> Date? {
        [game.progressUpdatedAt, game.startedAt, game.finalizedAt].compactMap { $0 }.max()
    }

    /// Only this coach's games. An empty participants map (older games)
    /// is taken as the owner's own list.
    static func isOwn(_ game: Game, uid: String?) -> Bool {
        guard let uid, !uid.isEmpty else { return true }   // signed out: the in-memory demo list
        return game.participants.isEmpty || game.participants[uid] == true
    }

    static func result(us: Int, them: Int) -> Result {
        us > them ? .win : (us < them ? .loss : .tie)
    }

    static func state(games: [Game], openGameId: String?, uid: String?, load: Load, now: Date,
                      scheduledFinals: [ScheduledFinal] = []) -> State {
        let candidates = games.filter { $0.id != nil && !$0.isArchived && isOwn($0, uid: uid) && hasStarted($0) }

        // LIVE: open here and moved within `staleAfter`. Several (not
        // possible from one phone today, but the rule is defined): the one
        // that moved most recently.
        let live = candidates
            .filter { game in
                // A finalized game is over (2026-12-01), open or not.
                guard game.id == openGameId, game.finalizedAt == nil, let moved = lastActivity(game) else { return false }
                return now.timeIntervalSince(moved) <= staleAfter
            }
            .max { (lastActivity($0) ?? .distantPast) < (lastActivity($1) ?? .distantPast) }
        if let game = live, let id = game.id {
            return .live(Live(gameId: id, opponent: opponentName(game.opponent), us: game.us, them: game.them,
                              inning: max(1, game.inning), startedAt: game.startedAt,
                              isConfirmed: load == .confirmed))
        }

        // LAST: the most recent tracked game or finalized schedule entry,
        // by when it last moved (a schedule entry: when its final was put in).
        let last = candidates
            .filter { $0.id != live?.id }
            .max { (lastActivity($0) ?? $0.date) < (lastActivity($1) ?? $1.date) }
        let lastScheduled = scheduledFinals
            .filter { $0.date <= now }
            .max { ($0.finalizedAt ?? $0.date) < ($1.finalizedAt ?? $1.date) }
        let trackedMoved = last.map { lastActivity($0) ?? $0.date }
        if let entry = lastScheduled,
           trackedMoved.map({ (entry.finalizedAt ?? entry.date) > $0 }) ?? true {
            return .last(Last(gameId: entry.id, opponent: opponentName(entry.opponent), us: entry.final.ours,
                              them: entry.final.theirs, date: entry.date,
                              result: result(us: entry.final.ours, them: entry.final.theirs), isScheduled: true))
        }
        if let game = last, let id = game.id {
            // Its final score when one was entered, else the scoreboard.
            let us = game.finalizedAt != nil ? (game.finalUs ?? game.us) : game.us
            let them = game.finalizedAt != nil ? (game.finalThem ?? game.them) : game.them
            return .last(Last(gameId: id, opponent: opponentName(game.opponent), us: us, them: them,
                              date: game.date, result: result(us: us, them: them)))
        }

        // Nothing to show: say so only once the list has arrived (or
        // failed with nothing saved) - a cache read may still be missing
        // games the server has, so "loading" until one answers.
        switch load {
        case .notStarted, .loading: return .loading
        case .cached, .confirmed, .failed: return .empty
        }
    }

    /// A later cache read never downgrades a server answer, and a failed
    /// refresh after a confirmed one leaves it unconfirmed.
    static func nextLoad(from current: Load, to new: Load) -> Load {
        if current == .confirmed, new == .cached { return .confirmed }
        return new
    }

    /// Whether a progress save should also stamp the game's start: the
    /// first save that carries real play, on a game with no start yet.
    static func shouldStampStart(alreadyStarted: Date?, balls: Int, strikes: Int, us: Int, them: Int,
                                 hits: Int, walks: Int, inning: Int, pitchCount: Int) -> Bool {
        guard alreadyStarted == nil else { return false }
        return pitchCount > 0 || balls > 0 || strikes > 0 || us > 0 || them > 0
            || hits > 0 || walks > 0 || inning > 1
    }

    /// "1:05" since the start; nil without one. Never negative.
    static func elapsedText(since start: Date?, now: Date) -> String? {
        guard let start else { return nil }
        let minutes = max(0, Int(now.timeIntervalSince(start)) / 60)
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }

    /// The same for VoiceOver, in words, to the minute.
    static func elapsedSpoken(since start: Date?, now: Date) -> String? {
        guard let start else { return nil }
        let minutes = max(0, Int(now.timeIntervalSince(start)) / 60)
        let h = minutes / 60, m = minutes % 60
        let hours = h == 0 ? "" : "\(h) hour\(h == 1 ? "" : "s") "
        return "\(hours)\(m) minute\(m == 1 ? "" : "s") elapsed"
    }
}

/// Whether the games list has come in: written by `AuthManager.loadGames`
/// (cache, then server, or a failure). Read by Home's Last / Live tile so
/// it never shows "No games yet" before the list arrives.
@MainActor
final class GamesLoadStatus: ObservableObject {
    static let shared = GamesLoadStatus()
    @Published private(set) var load: LastLiveCard.Load = .notStarted
    private var observer: NSObjectProtocol? = nil

    init() {
        observer = NotificationCenter.default.addObserver(forName: AuthManager.gamesLoadChanged, object: nil,
                                                          queue: .main) { [weak self] note in
            let state = note.userInfo?["state"] as? String ?? ""
            MainActor.assumeIsolated {
                if state == "reset" { self?.reset() } else if let load = LastLiveCard.Load(rawValue: state) { self?.set(load) }
            }
        }
    }

    func set(_ load: LastLiveCard.Load) {
        self.load = LastLiveCard.nextLoad(from: self.load, to: load)
    }

    /// Sign-out / account change.
    func reset() { load = .notStarted }
}
