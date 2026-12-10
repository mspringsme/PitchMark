//
//  SideScope.swift
//  PitchMark
//
//  Which batters and which pitchers belong to the side that's up, for the
//  At Bat scroll, the lineup sheet and the pitcher button.
//
//  A team whose roster *loaded* and is empty has no batters: its At Bat
//  scroll is blank until players are added (2026-11-02). Before, an empty
//  roster read as "still loading" and the scroll fell back to showing
//  everyone, so switching to that team changed nothing. A roster that
//  hasn't loaded (or failed to) still shows everything - blanking a real
//  lineup on a slow read is worse.
//

import Foundation

enum SideScope {
    /// Hitter ids of the batting team, or nil for "don't filter".
    static func battingHitterIds(teamId: String?, roster: [TeamPlayer], rosterLoaded: Bool) -> Set<String>? {
        guard teamId != nil else { return nil }
        let ids = Set(roster.compactMap { $0.hitterId })
        if ids.isEmpty && !rosterLoaded { return nil }
        return ids
    }

    /// The lineup cells to show. A cell with no roster link (a typed-in
    /// jersey number) always shows; a linked one only for its own team.
    static func visibleCells(_ cells: [JerseyCell], links: [UUID: String], battingHitterIds: Set<String>?) -> [JerseyCell] {
        guard let battingHitterIds else { return cells }
        return cells.filter { cell in
            guard let hitterId = links[cell.id] else { return true }
            return battingHitterIds.contains(hitterId)
        }
    }

    /// Away pitchers are the away roster's; everyone else pitches for us -
    /// except a pitcher the coach chose for a side in this game (a sub from
    /// another team, or whoever was put at P), who belongs to that side
    /// (2026-11-29: a side switch used to drop them and ask again).
    static func pitcher(_ pitcherId: String, belongsTo side: GameSide, awayPitcherIds: Set<String>,
                        chosen: [GameSide: Set<String>] = [:]) -> Bool {
        if chosen[side]?.contains(pitcherId) == true { return true }
        let other: GameSide = side == .home ? .away : .home
        if chosen[other]?.contains(pitcherId) == true { return false }
        return side == .away ? awayPitcherIds.contains(pitcherId) : !awayPitcherIds.contains(pitcherId)
    }
}

/// Putting a player at P makes them that team's pitcher (2026-11-29,
/// user's call). The lineup cells newly at P in a position change - one
/// per team at most, since a team has one P.
enum PitcherPositionRule {
    static let position = "P"

    /// Picking a pitcher puts them at P (2026-12-10, user) - the other way
    /// round from putting a player at P. The new map, or nil when they
    /// aren't in this team's lineup or are already at P. The team's old P
    /// loses it (one per position per team).
    static func placingPitcher(cellId: UUID?, positions: [UUID: String], teamCellIds: Set<UUID>) -> [UUID: String]? {
        guard let cellId, teamCellIds.contains(cellId), positions[cellId] != position else { return nil }
        return LineupFieldPositions.assign(position, to: cellId, in: positions, teamCellIds: teamCellIds)
    }

    static func newPitcherCells(old: [UUID: String], new: [UUID: String]) -> [UUID] {
        new.filter { $0.value == position && old[$0.key] != position }.map(\.key).sorted { $0.uuidString < $1.uuidString }
    }

    /// The cell at P among `teamCellIds`, if any.
    static func cellAtP(in positions: [UUID: String], teamCellIds: Set<UUID>) -> UUID? {
        positions.first { $0.value == position && teamCellIds.contains($0.key) }?.key
    }
}
