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
