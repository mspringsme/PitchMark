//
//  GameRecord.swift
//  PitchMark
//
//  Final scores and the team record (2026-12-01, user's calls):
//
//  - Any game can be finalized with a final score, quickly and editable
//    later - many parents only score their own kid and add the final at
//    the end. Finalizing never locks the game.
//  - A tracked game keeps its own final (`Game.finalUs/finalThem`); the
//    team's official score lives on its schedule entry
//    (`TeamScheduledGame` / `TourneyGame` `ourScore/theirScore`), written
//    only by the coach and Schedulers - a Family's own final never reaches
//    the team. Home shows your own final, else the official one; the team
//    page and record use only the official one.
//  - The record counts Games and tourney games, never Scrimmages; a
//    Friendly counts only if the person finalizing said so.
//
//  Plain rules, kept out of the views so they can be tested and reproduced
//  on Android.
//

import Foundation

struct FinalScore: Equatable {
    var ours: Int
    var theirs: Int

    var result: GameResult {
        ours > theirs ? .win : (ours < theirs ? .loss : .tie)
    }

    /// "W 5–3".
    var label: String { "\(result.rawValue) \(ours)–\(theirs)" }
}

enum GameResult: String, Equatable {
    case win = "W", loss = "L", tie = "T"
}

struct TeamRecord: Equatable {
    var wins = 0
    var losses = 0
    var ties = 0

    var gamesPlayed: Int { wins + losses + ties }

    /// "6-2" or "6-2-1" (ties only when there are any).
    var label: String { ties > 0 ? "\(wins)-\(losses)-\(ties)" : "\(wins)-\(losses)" }

    mutating func add(_ result: GameResult) {
        switch result {
        case .win: wins += 1
        case .loss: losses += 1
        case .tie: ties += 1
        }
    }
}

enum GameRecordRules {
    /// Whether a game counts in the team record: never a Scrimmage; a
    /// Friendly only when the person finalizing it said yes.
    static func counts(kind: GameKind?, countsInRecord: Bool?) -> Bool {
        switch kind ?? .game {
        case .game: return true
        case .scrimmage: return false
        case .friendly: return countsInRecord == true
        }
    }

    /// Finalizing a Friendly asks whether it counts.
    static func asksAboutRecord(kind: GameKind?) -> Bool { kind == .friendly }

    /// A game's final, if both scores were entered.
    static func final(ours: Int?, theirs: Int?) -> FinalScore? {
        guard let ours, let theirs, ours >= 0, theirs >= 0 else { return nil }
        return FinalScore(ours: ours, theirs: theirs)
    }

    /// One game on the team's schedule, for the record.
    struct Game: Equatable {
        var id: String
        var time: Date
        var final: FinalScore?
        var counts: Bool
        var canceled: Bool
    }

    /// The season so far and, for each counted game, the record right
    /// after it (by date; ties in time broken by id). Canceled games,
    /// games with no final and games that don't count are left out.
    static func record(_ games: [Game]) -> (season: TeamRecord, after: [String: TeamRecord]) {
        var record = TeamRecord()
        var after: [String: TeamRecord] = [:]
        let ordered = games.sorted { $0.time == $1.time ? $0.id < $1.id : $0.time < $1.time }
        for game in ordered where !game.canceled && game.counts {
            guard let final = game.final else { continue }
            record.add(final.result)
            after[game.id] = record
        }
        return (record, after)
    }

    /// What a game row shows: your own final first, else the team's
    /// official one.
    static func shown(own: FinalScore?, official: FinalScore?) -> FinalScore? {
        own ?? official
    }

    /// After a game is finalized, its scoreboard IS the final (user,
    /// 2026-12-01): a score change in the tracker moves the final with it.
    /// The new final, or nil when nothing should change.
    static func finalFollowingScoreboard(finalized: Bool, current: FinalScore?, us: Int, them: Int) -> FinalScore? {
        guard finalized else { return nil }
        let board = FinalScore(ours: us, theirs: them)
        return board == current ? nil : board
    }

    /// The team's official score changed (team page, a game editor): the
    /// coach's / a Scheduler's own tracked game for that entry takes it,
    /// so Home, the summary and the LAST tile agree. Never a Family's own
    /// (they can't edit the official score). Nil = leave it.
    static func ownFinalFollowingOfficial(own: FinalScore?, official: FinalScore?, canEditOfficial: Bool) -> FinalScore? {
        guard canEditOfficial, let official, official != own else { return nil }
        return official
    }

    /// Whether a final entered by this person also goes on the team's
    /// schedule entry: only from someone who schedules for that team, and
    /// only for a game that came from the schedule.
    static func writesOfficial(scheduledGameId: String?, canEditTeam: Bool) -> Bool {
        guard let id = scheduledGameId, !id.isEmpty else { return false }
        return canEditTeam
    }
}

extension Game {
    /// This game's own final score (FinalScore), if it was finalized.
    var finalScore: FinalScore? {
        guard finalizedAt != nil else { return nil }
        return GameRecordRules.final(ours: finalUs, theirs: finalThem)
    }
}

extension TeamScheduledGame {
    /// The team's official final score.
    var officialFinal: FinalScore? {
        guard finalizedAt != nil else { return nil }
        return GameRecordRules.final(ours: ourScore, theirs: theirScore)
    }
}

extension TourneyGame {
    var officialFinal: FinalScore? {
        guard finalizedAt != nil else { return nil }
        return GameRecordRules.final(ours: ourScore, theirs: theirScore)
    }
}
