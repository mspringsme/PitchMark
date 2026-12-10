//
//  QuickLineup.swift
//  PitchMark
//
//  Number-only batters #1-#9 for a team you already made (2026-12-09,
//  user): the team's roster on Home and the game's lineup sheet. The game
//  screen's Set Opponent sheet already had it, but only for a game with no
//  opponent team yet. And which team-screen sections belong to your own
//  teams only - an opponent shows them grayed.
//

import Foundation

enum QuickLineup {
    static let jerseys = (1...9).map(String.init)

    /// The numbers to add: #1-#9 minus any already worn on the roster.
    static func missing(existingJerseys: [String?]) -> [String] {
        let worn = Set(existingJerseys.compactMap { $0?.trimmingCharacters(in: .whitespaces) })
        return jerseys.filter { !worn.contains($0) }
    }
}

enum TeamScreenRules {
    /// Schedule, sponsors, trading cards, members and followers are for a
    /// team you coach; an opponent shows them grayed until it's moved to
    /// My Teams.
    static func coachOnlyLocked(isOwner: Bool, side: TeamSides.Side) -> Bool {
        isOwner && side == .opponent
    }
}

extension AuthManager {
    /// Adds the numbers as number-only players ("#3"), one after another,
    /// and hands back those made, in order.
    func addQuickLineup(teamId: String, jerseys: [String], completion: @escaping ([TeamPlayer]) -> Void) {
        var made: [TeamPlayer] = []
        func next(_ index: Int) {
            guard index < jerseys.count else {
                DispatchQueue.main.async { completion(made) }
                return
            }
            addTeamPlayerCreatingNewPlayer(teamId: teamId, name: JoinedTracking.quickPlayerName(jerseys[index]),
                                           jerseyNumber: jerseys[index]) { result in
                if case .success(let player) = result { made.append(player) }
                next(index + 1)
            }
        }
        next(0)
    }
}

/// Putting each side's pitcher back (2026-12-09, user: the opponent's
/// pitcher was forgotten after a force quit). Only the coach's own picks
/// are remembered; the app's restores read memory, never write it.
enum SidePitcherRestore {
    /// The pitcher to put on an empty button: the side's remembered one if
    /// they still belong to the side and are loaded, else whoever is at P.
    static func pitcherToRestore(remembered: String?, atP: String?,
                                 belongs: (String) -> Bool, loaded: Set<String>) -> String? {
        if let remembered, belongs(remembered), loaded.contains(remembered) { return remembered }
        if let atP, loaded.contains(atP) { return atP }
        return nil
    }

    /// Until the opponent's pitchers are known every pitcher looks like
    /// ours, so no side check or restore can be trusted yet.
    static func sidesKnown(hasAwayTeam: Bool, awayPitchersLoadedForThisGame: Bool) -> Bool {
        !hasAwayTeam || awayPitchersLoadedForThisGame
    }

    static func remembers(_ change: TrackerSelectionMemory.PitcherChange) -> Bool {
        change == .picked
    }
}
