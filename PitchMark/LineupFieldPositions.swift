//
//  LineupFieldPositions.swift
//  PitchMark
//
//  The gear sheet's batting-order arrows and in-game field positions
//  (2026-11-03). Arrows replaced drag-to-reorder; each lineup row's
//  position button sets where that player is on the field this game.
//
//  Positions are this game's, stored on the Game as
//  `fieldPositionByBatterId` (cell UUID string -> abbreviation) - not the
//  roster's `TeamPlayer.positions`, which says what a player can play.
//  Plain strings because the sheet is compiled into the Display target,
//  which doesn't have `FieldPosition`.
//

import Foundation

enum LineupFieldPositions {
    /// The nine on the field, then the designated hitter (baseball) and
    /// the designated player (softball's DP).
    static let choices = ["P", "C", "1B", "2B", "3B", "SS", "LF", "CF", "RF", "DH", "DP"]
    static let fieldingNine = ["P", "C", "1B", "2B", "3B", "SS", "LF", "CF", "RF"]

    /// What the position menu offers for a sport: the nine, plus DP
    /// (softball) or DH (baseball). Rules are recorded, not enforced
    /// (user's call, 2026-12-04).
    static func choices(for sport: LineupSport) -> [String] {
        fieldingNine + [sport == .softball ? "DP" : "DH"]
    }

    /// Stored after a position for a player who fields but doesn't bat -
    /// softball's Flex, or the pitcher a DH bats for (2026-12-04). Kept in
    /// the same map so it saves with the game and rides the live room.
    static let notBattingSuffix = "~nb"

    /// Gives `cellId` `position` (nil clears it). One player per position
    /// per team: anyone else on `teamCellIds` holding it loses it. The
    /// other team's cells are never touched.
    static func assign(
        _ position: String?,
        to cellId: UUID,
        in map: [UUID: String],
        teamCellIds: Set<UUID>
    ) -> [UUID: String] {
        var result = map
        if let position {
            for (id, held) in map where held == position && id != cellId && teamCellIds.contains(id) {
                result[id] = nil
            }
            result[cellId] = position
        } else {
            result[cellId] = nil
        }
        return result
    }

    /// The stored map, keyed by cell. Unknown keys and values are dropped.
    static func decode(_ stored: [String: String]?) -> [UUID: String] {
        var result: [UUID: String] = [:]
        for (key, value) in stored ?? [:] {
            let base = value.replacingOccurrences(of: notBattingSuffix, with: "")
            guard let id = UUID(uuidString: key), choices.contains(base) else { continue }
            result[id] = base
        }
        return result
    }

    /// The players marked as not batting (Flex / a pitcher with a DH).
    static func notBatting(_ stored: [String: String]?) -> Set<UUID> {
        Set((stored ?? [:]).compactMap { key, value in
            value.hasSuffix(notBattingSuffix) ? UUID(uuidString: key) : nil
        })
    }

    static func encode(_ map: [UUID: String], notBatting: Set<UUID> = []) -> [String: String] {
        var result = Dictionary(uniqueKeysWithValues: map.map { ($0.key.uuidString, $0.value) })
        for id in notBatting { result[id.uuidString] = (map[id] ?? "") + notBattingSuffix }
        return result
    }

    /// The batting order: the lineup minus anyone not batting.
    static func batting(_ cells: [JerseyCell], notBatting: Set<UUID>) -> [JerseyCell] {
        cells.filter { !notBatting.contains($0.id) }
    }

    /// The row's position label: "1B · FLEX" / "P · no bat".
    static func label(position: String?, bats: Bool, sport: LineupSport) -> String? {
        guard !bats else { return position }
        let tag = sport == .softball ? "FLEX" : "no bat"
        return position.map { "\($0) · \(tag)" } ?? tag
    }
}

enum LineupOrder {
    enum Direction { case up, down }

    /// The batter `cellId` would swap places with, moving one spot within
    /// its own team's order (`teamCells`, in batting order). nil at either
    /// end, or when the cell isn't on that team.
    static func neighbor(of cellId: UUID, in teamCells: [JerseyCell], direction: Direction) -> JerseyCell? {
        guard let index = teamCells.firstIndex(where: { $0.id == cellId }) else { return nil }
        let target = direction == .up ? index - 1 : index + 1
        guard teamCells.indices.contains(target) else { return nil }
        return teamCells[target]
    }
}


/// Softball or baseball for lineups (DP/Flex or DH) - the same choice as
/// Pitch Replay's Sport picker (one per phone, `pitchReplaySport`), so
/// changing either changes both.
enum LineupSport: String, CaseIterable, Identifiable {
    case softball, baseball

    static let storageKey = "pitchReplaySport"
    var id: String { rawValue }
    var label: String { self == .softball ? "Softball" : "Baseball" }

    static var current: LineupSport {
        LineupSport(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .softball
    }
}

/// The "i" guide on the lineup sheet (2026-12-04, user's call): how to use
/// DP/Flex (softball) or DH (baseball) before and during a game, and how to
/// tell the umpire about changes. Rules vary by league - the app records
/// what you set, it doesn't enforce.
enum LineupRulesGuide {
    struct Section: Identifiable, Equatable {
        var title: String
        var points: [String]
        var id: String { title }
    }

    static func sections(for sport: LineupSport) -> [Section] {
        switch sport {
        case .softball:
            return [
                Section(title: "Before the game", points: [
                    "The DP (Designated Player) bats for the Flex. List the DP in the batting order like anyone else.",
                    "List the Flex 10th on the lineup card - below the nine who bat - with the position they play.",
                    "In PitchMark's lineup sheet: set the DP's position to DP, and in the Flex's position menu pick Flex - Not Batting (their row shows \"1B · FLEX\").",
                    "Hand the lineup card to the plate umpire at the plate meeting, and give the other dugout a copy."
                ]),
                Section(title: "During the game", points: [
                    "Flex bats for the DP: the Flex takes the DP's spot in the order and the DP leaves the lineup. In PitchMark pick Batting Again for the Flex, and bench the DP.",
                    "DP plays defense for the Flex: the DP keeps batting and takes the Flex's position; the Flex sits but can re-enter. Change their positions in PitchMark.",
                    "DP plays defense for someone else: both keep batting; just change positions.",
                    "Re-entry: starters (DP and Flex included) can usually re-enter once, in their own spot. Check your league's rule."
                ]),
                Section(title: "Telling the umpire", points: [
                    "Ask for time, then walk to the plate umpire before the next pitch.",
                    "Say it plainly, with numbers: \"Blue, #12 is the Flex now batting for #7, the DP.\"",
                    "Tell the other team's scorekeeper too, so the books match.",
                    "Make the same change in PitchMark right away so the batting order and fielding stay right."
                ]),
                Section(title: "Rules vary", points: [
                    "USA Softball, NFHS (high school), NCAA and travel leagues word DP/Flex a little differently. When in doubt, ask the umpire before the game."
                ])
            ]
        case .baseball:
            return [
                Section(title: "Before the game", points: [
                    "The DH (Designated Hitter) bats for the pitcher, who plays the field but doesn't bat.",
                    "List the DH in the batting order; list the pitcher on the card as pitching only.",
                    "In PitchMark's lineup sheet: set the DH's position to DH, and in the pitcher's position menu pick Not Batting (DH bats) (their row shows \"P · no bat\").",
                    "Hand the lineup card to the plate umpire at the plate meeting, and give the other dugout a copy."
                ]),
                Section(title: "During the game", points: [
                    "Pinch hitter for the DH: the new player becomes the DH.",
                    "If the DH or the pitcher moves to another defensive spot, the DH is usually lost for the game - the pitcher then bats in that spot. In PitchMark pick Batting Again for the pitcher.",
                    "A new pitcher: the DH keeps batting; set the new pitcher at P and pick Not Batting (DH bats).",
                    "Re-entry and two-way rules (like a pitcher who is also the DH) differ by league - check yours."
                ]),
                Section(title: "Telling the umpire", points: [
                    "Ask for time, then walk to the plate umpire before the next pitch.",
                    "Say it plainly, with numbers: \"Blue, #22 is pinch hitting for #8, the DH. #22 is the new DH.\"",
                    "Tell the other team's scorekeeper too, so the books match.",
                    "Make the same change in PitchMark right away so the batting order and fielding stay right."
                ]),
                Section(title: "Rules vary", points: [
                    "Little League, Babe Ruth, NFHS (high school) and travel leagues handle the DH differently. When in doubt, ask the umpire before the game."
                ])
            ]
        }
    }
}
