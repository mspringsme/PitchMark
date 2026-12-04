//
//  JoinedTracking.swift
//  PitchMark
//
//  A parent tracking a game for a team they joined (2026-12-02, device
//  report): the tracker must use THAT team - its name, its roster's
//  pitchers - never the parent's own team; an opponent with no roster gets
//  a one-tap batters 1-9 lineup; and when the coach already started the same
//  scheduled game, his lineup comes along. Plain rules, tested.
//

import Foundation

enum JoinedTracking {
    /// A game tracked for a team someone else created (Game.teamOwnerUid).
    static func isJoinedTeamGame(_ game: Game?, uid: String?) -> Bool {
        !TeamStatsBlend.writesCareerCopies(game: game, uid: uid)
    }

    // MARK: Mode

    /// A family member tracking a team they joined only tracks - Track Game
    /// is the default and the only mode (2026-12-02, user's call: calling
    /// pitches is the coach's).
    static func trackingMode(for game: Game?, uid: String?, stored: TrackingMode) -> TrackingMode {
        isJoinedTeamGame(game, uid: uid) ? .scout : stored
    }

    static func allowsCallPitches(_ game: Game?, uid: String?) -> Bool {
        !isJoinedTeamGame(game, uid: uid)
    }

    // MARK: Names

    /// "Reds vs. Sycos" - the game's teams looked up among every team this
    /// person is on (their own and the ones they joined), else the
    /// opponent's name as typed.
    static func matchupTitle(for game: Game, teams: [Team]) -> String {
        func team(_ id: String?) -> Team? {
            guard let id, !id.isEmpty else { return nil }
            return teams.first { $0.id == id }
        }
        let away = team(game.awayTeamId)?.nameWithClass ?? game.opponent
        guard let home = team(game.teamId) else { return away }
        return away.isEmpty ? home.nameWithClass : "\(home.nameWithClass) vs. \(away)"
    }

    /// The tracker's name for a side: the team when it's found, else
    /// nothing - never the previous game's name.
    static func teamName(_ teamId: String?, in teams: [Team]) -> String {
        guard let teamId, !teamId.isEmpty else { return "" }
        return teams.first { $0.id == teamId }?.name ?? ""
    }

    // MARK: Pitchers

    /// The joined team's pitchers, from its roster (the coach owns the
    /// records; the picker only needs id + name). Pitchers first: rows
    /// with P, then everyone else with a pitching record.
    static func rosterPitchers(_ roster: [TeamPlayer], ownerUid: String) -> [Pitcher] {
        var seen = Set<String>()
        return roster
            .filter { $0.archivedAt == nil }
            .sorted { ($0.positions ?? []).contains(.pitcher) && !($1.positions ?? []).contains(.pitcher) }
            .compactMap { player in
                guard let id = player.pitcherId, !id.isEmpty, seen.insert(id).inserted else { return nil }
                return Pitcher(id: id, name: player.name, templateId: nil, ownerUid: ownerUid,
                               sharedWith: [], claimedByUid: nil)
            }
    }

    /// In a joined team's game, "our" pitcher must be on that team's roster
    /// (or chosen for the side) - a pitcher left over from another team's
    /// game doesn't belong (Lauren from the Knights in a Reds game).
    static func pitcherBelongsToJoinedTeam(_ pitcherId: String, rosterPitcherIds: Set<String>,
                                           chosenForSide: Set<String>) -> Bool {
        rosterPitcherIds.contains(pitcherId) || chosenForSide.contains(pitcherId)
    }

    // MARK: Quick opponent lineup

    /// The quick opponent: named from the game, with our team's designation
    /// (so nothing is required), batting 1-9 as number-only players.
    struct QuickOpponent: Equatable {
        var teamName: String
        var designation: TeamDesignation
        var jerseys: [String]
    }

    /// `coachJerseys`: the opponent's numbers from the coach's lineup for
    /// the same game; none = batters 1-9. A team saved before designations
    /// existed lends nothing, so the game's season and year are used, any
    /// age, Open division.
    static func quickOpponent(gameOpponent: String, ourDesignation: TeamDesignation?, gameDate: Date,
                              coachJerseys: [String] = []) -> QuickOpponent {
        let name = gameOpponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let jerseys = coachJerseys.isEmpty ? (1...9).map(String.init) : coachJerseys
        return QuickOpponent(teamName: name.isEmpty ? "Opponent" : name,
                             designation: ourDesignation ?? fallbackDesignation(for: gameDate),
                             jerseys: jerseys)
    }

    static func fallbackDesignation(for date: Date) -> TeamDesignation {
        let calendar = Calendar(identifier: .gregorian)
        let month = calendar.component(.month, from: date)
        let season: TeamSeason = switch month {
        case 3...5: .spring
        case 6...8: .summer
        case 9...11: .fall
        default: .winter
        }
        return TeamDesignation(seasonStart: season, seasonEnd: season,
                               startYear: calendar.component(.year, from: date),
                               ageGroup: TeamAgeGroup.allCases.first ?? .u10, division: .open)
    }

    /// "#7" - a number-only player's saved name (NumberOnlyName).
    static func quickPlayerName(_ jersey: String) -> String { "#\(jersey)" }

    // MARK: The coach's lineup

    /// The coach's game for the same scheduled game - matched by the
    /// schedule entry, never by date.
    static func coachGame(for game: Game, in coachGames: [Game]) -> Game? {
        guard let entry = game.scheduledGameId, !entry.isEmpty else { return nil }
        return coachGames.first { $0.scheduledGameId == entry && $0.archivedAt == nil }
    }

    struct CopiedLineup: Equatable {
        /// Our side, in the coach's batting order: (jersey, hitter id).
        var ours: [(jersey: String, hitterId: String)]
        /// The opponent's jersey numbers, in order (names stay the coach's).
        var opponentJerseys: [String]
        /// Our side's field positions, by hitter id.
        var positionByHitterId: [String: String]

        static func == (a: CopiedLineup, b: CopiedLineup) -> Bool {
            a.ours.map(\.jersey) == b.ours.map(\.jersey) && a.ours.map(\.hitterId) == b.ours.map(\.hitterId)
                && a.opponentJerseys == b.opponentJerseys && a.positionByHitterId == b.positionByHitterId
        }
    }

    /// `game` with these batters added to its lineup, in order (linked
    /// cells), and their field positions.
    static func seed(_ game: Game, with batters: [(jersey: String, hitterId: String)],
                     positions: [String: String], makeId: () -> String = { UUID().uuidString }) -> Game {
        var result = game
        var ids = game.batterIds ?? []
        var jerseys = game.jerseyNumbers
        var links = game.hitterIdByBatterId ?? [:]
        var fieldPositions = game.fieldPositionByBatterId ?? [:]
        let inGame = Set(links.values)
        for batter in batters where !inGame.contains(batter.hitterId) {
            let id = makeId()
            ids.append(id)
            jerseys.append(batter.jersey)
            links[id] = batter.hitterId
            if let position = positions[batter.hitterId] { fieldPositions[id] = position }
        }
        result.batterIds = ids
        result.jerseyNumbers = jerseys
        result.hitterIdByBatterId = links
        result.fieldPositionByBatterId = fieldPositions.isEmpty ? game.fieldPositionByBatterId : fieldPositions
        return result
    }

    /// The coach's lineup split by side: a cell linked to one of our
    /// roster's hitters is ours (kept with its link and position); every
    /// other cell is the opponent's (jersey only).
    static func copiedLineup(from coach: Game, ourHitterIds: Set<String>) -> CopiedLineup {
        let ids = coach.batterIds ?? []
        let links = coach.hitterIdByBatterId ?? [:]
        let positions = coach.fieldPositionByBatterId ?? [:]
        var ours: [(jersey: String, hitterId: String)] = []
        var theirs: [String] = []
        var positionByHitterId: [String: String] = [:]
        for (index, jersey) in coach.jerseyNumbers.enumerated() {
            let cellId = ids.indices.contains(index) ? ids[index] : ""
            if let hitterId = links[cellId], ourHitterIds.contains(hitterId) {
                ours.append((jersey, hitterId))
                if let position = positions[cellId] { positionByHitterId[hitterId] = position }
            } else {
                let trimmed = jersey.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { theirs.append(trimmed) }
            }
        }
        return CopiedLineup(ours: ours, opponentJerseys: theirs, positionByHitterId: positionByHitterId)
    }
}

// MARK: - Writes

extension AuthManager {
    /// Makes the quick opponent: the team (marked as an opponent) and one
    /// number-only player per jersey. Hands back the team and its players
    /// in `plan.jerseys` order; nil if the team couldn't be made.
    func createQuickOpponent(_ plan: JoinedTracking.QuickOpponent,
                             completion: @escaping ((team: Team, players: [TeamPlayer])?) -> Void) {
        createTeam(name: plan.teamName, designation: plan.designation) { result in
            guard case .success(let team) = result, let teamId = team.id else {
                completion(nil)
                return
            }
            Task { @MainActor in TeamSidesStore.shared.markMadeAsOpponent(teamId) }
            var made: [String: TeamPlayer] = [:]
            let group = DispatchGroup()
            for jersey in plan.jerseys {
                group.enter()
                self.addTeamPlayerCreatingNewPlayer(teamId: teamId, name: JoinedTracking.quickPlayerName(jersey),
                                                    jerseyNumber: jersey) { result in
                    DispatchQueue.main.async {
                        if case .success(let player) = result { made[jersey] = player }
                        group.leave()
                    }
                }
            }
            group.notify(queue: .main) {
                completion((team, plan.jerseys.compactMap { made[$0] }))
            }
        }
    }

    /// Start Tracking on a team you joined (2026-12-02): when the coach
    /// already started the same scheduled game, his lineup comes along -
    /// our batting order and positions, and the opponent's numbers as a
    /// quick opponent. Without his game, `game` comes back unchanged.
    func seedFromCoachLineup(_ game: Game, ownerUid: String, completion: @escaping (Game) -> Void) {
        guard let teamId = game.teamId, game.scheduledGameId?.isEmpty == false else {
            completion(game)
            return
        }
        loadJoinedTeamGames(ownerUid: ownerUid, teamId: teamId) { coachGames in
            guard let coach = JoinedTracking.coachGame(for: game, in: coachGames) else {
                completion(game)
                return
            }
            self.loadTeamPlayers(teamId: teamId) { roster in
                let copied = JoinedTracking.copiedLineup(from: coach, ourHitterIds: Set(roster.compactMap(\.hitterId)))
                var seeded = JoinedTracking.seed(game, with: copied.ours, positions: copied.positionByHitterId)
                guard !copied.opponentJerseys.isEmpty, (seeded.awayTeamId ?? "").isEmpty else {
                    completion(seeded)
                    return
                }
                self.loadMyTeams(includeJoined: true) { teams, _ in
                    let ours = teams.first { $0.team.id == teamId }?.team.designation
                    let plan = JoinedTracking.quickOpponent(gameOpponent: game.opponent, ourDesignation: ours,
                                                            gameDate: game.date, coachJerseys: copied.opponentJerseys)
                    self.createQuickOpponent(plan) { made in
                        if let made {
                            seeded.awayTeamId = made.team.id
                            seeded = JoinedTracking.seed(seeded, with: made.players.compactMap { player in
                                player.hitterId.map { (jersey: player.jerseyNumber ?? "", hitterId: $0) }
                            }, positions: [:])
                        }
                        completion(seeded)
                    }
                }
            }
        }
    }
}
