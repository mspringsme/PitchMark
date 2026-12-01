//
//  NewGameLineup.swift
//  PitchMark
//
//  A new game starts with everyone in it (2026-11-29, user's call): every
//  active player on both teams' rosters who can bat goes into the lineup
//  when the game is created, not onto the bench - the coach benches
//  whoever isn't playing. The first time the game is opened on this phone
//  the tracker opens the lineup (gear) sheet, so that's the first thing
//  the coach sees.
//
//  Written into the Game before its first save (like a scanned lineup),
//  never added by the tracker afterwards: the tracker only reloads its
//  lineup while it's empty, and a late fill would race that load.
//

import Foundation

enum NewGameLineup {
    /// What a roster player's lineup chip shows - the jersey, or their
    /// initials (the tracker's `lineupDisplayNumber(for:)`).
    static func displayNumber(for player: TeamPlayer) -> String {
        if let jersey = player.jerseyNumber, !jersey.isEmpty { return jersey }
        return String(player.name.prefix(2)).uppercased()
    }

    /// `game` with every eligible roster player added after its existing
    /// lineup (a scanned one is kept as is). Rosters in order - ours, then
    /// the opponent's. Left out: removed roster rows, players this coach
    /// archived, anyone with no Hitter record, anyone already in (linked,
    /// or as a bare number matching theirs).
    static func fill(_ game: Game, rosters: [[TeamPlayer]], archivedPitcherIds: Set<String>,
                     makeId: () -> String = { UUID().uuidString }) -> Game {
        var result = game
        var batterIds = game.batterIds ?? []
        var jerseys = game.jerseyNumbers
        var links = game.hitterIdByBatterId ?? [:]
        // A lineup saved without ids (old games) gets ids for its cells so
        // the two arrays stay the same length.
        while batterIds.count < jerseys.count { batterIds.append(makeId()) }
        var inGame = Set(links.values)
        // A bare number already in the lineup (no player behind it) stands
        // for that player - the same de-dupe `addChosenBattersToLineup` uses.
        let unlinkedNumbers = Set(zip(batterIds, jerseys).filter { links[$0.0] == nil }.map { $0.1 })
        var added = false
        for roster in rosters {
            for player in roster.sorted(by: lineupOrder) {
                guard player.archivedAt == nil,
                      let hitterId = player.hitterId, !hitterId.isEmpty,
                      !inGame.contains(hitterId),
                      !unlinkedNumbers.contains(displayNumber(for: player)),
                      !(player.pitcherId.map(archivedPitcherIds.contains) ?? false) else { continue }
                let id = makeId()
                jerseys.append(displayNumber(for: player))
                batterIds.append(id)
                links[id] = hitterId
                inGame.insert(hitterId)
                added = true
            }
        }
        guard added else { return game }
        result.jerseyNumbers = jerseys
        result.batterIds = batterIds
        result.hitterIdByBatterId = links
        return result
    }

    /// Roster reads come back in no set order: jersey number (numbers
    /// first, low to high), then name. The coach reorders with Order.
    static func lineupOrder(_ a: TeamPlayer, _ b: TeamPlayer) -> Bool {
        let na = a.jerseyNumber.flatMap { Int($0) }, nb = b.jerseyNumber.flatMap { Int($0) }
        switch (na, nb) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    // MARK: Open the lineup sheet on first open (this phone)

    static let defaultsKey = "newGameOpensLineupSheet"

    static func markOpensLineup(gameId: String?, defaults: UserDefaults = .standard) {
        guard let gameId, !gameId.isEmpty else { return }
        var ids = defaults.stringArray(forKey: defaultsKey) ?? []
        guard !ids.contains(gameId) else { return }
        ids.append(gameId)
        defaults.set(Array(ids.suffix(20)), forKey: defaultsKey)
    }

    /// True once per game: the first open after it was created here.
    static func takeOpensLineup(gameId: String, defaults: UserDefaults = .standard) -> Bool {
        var ids = defaults.stringArray(forKey: defaultsKey) ?? []
        guard let index = ids.firstIndex(of: gameId) else { return false }
        ids.remove(at: index)
        defaults.set(ids, forKey: defaultsKey)
        return true
    }
}

extension LineupBatchSelection {
    /// Roster players to put in (Select mode): one per Hitter, none already
    /// in the game. PitchMark only - the Display has no TeamPlayer.
    static func notYetInGame(_ players: [TeamPlayer], inGameHitterIds: Set<String>) -> [TeamPlayer] {
        var seen = inGameHitterIds
        return players.filter { player in
            guard let hitterId = player.hitterId, !hitterId.isEmpty else { return false }
            return seen.insert(hitterId).inserted
        }
    }
}

extension AuthManager {
    /// Reads both teams' rosters and returns the game with everyone in the
    /// lineup (NewGameLineup.fill). A roster that fails to read adds no
    /// one - the game is still created, with whoever could be read.
    func fillNewGameLineup(_ game: Game, completion: @escaping (Game) -> Void) {
        let teamIds = [game.teamId, game.awayTeamId].compactMap { id -> String? in
            guard let id, !id.isEmpty else { return nil }
            return id
        }
        guard !teamIds.isEmpty else {
            completion(game)
            return
        }
        var rosters: [String: [TeamPlayer]] = [:]
        let group = DispatchGroup()
        for teamId in teamIds {
            group.enter()
            loadTeamPlayersResult(teamId: teamId) { result in
                if case .success(let players) = result { rosters[teamId] = players }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            completion(NewGameLineup.fill(game, rosters: teamIds.map { rosters[$0] ?? [] },
                                          archivedPitcherIds: self.archivedPitcherIds))
        }
    }
}
