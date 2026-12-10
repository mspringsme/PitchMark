//
//  TrackerSelectionMemory.swift
//  PitchMark
//
//  Who was pitching and who was up, per game, so leaving a game (or the
//  app) and coming back lands on the same side, pitcher and batter
//  (2026-11-02). Each side keeps its own pitcher and batter: switching
//  Us/Them and back returns to whoever was there.
//
//  Device-local (UserDefaults), like the per-game key and pitcher maps. A
//  live room's partner still follows the owner through the room.
//

import Foundation

struct TrackerSelectionMemory: Codable, Equatable {
    struct SideState: Codable, Equatable {
        var pitcherId: String? = nil
        var batterId: String? = nil
    }

    /// The side that was pitching.
    var pitchingSide: String = GameSide.home.rawValue
    var sides: [String: SideState] = [:]
    /// Each pitcher's key in this game (2026-11-22): "nokey" or "key:<id>"
    /// (TrackerKeyRules.KeyChoice). Optional - memories saved before have
    /// none.
    var keyChoices: [String: String]? = nil
    /// The first opponent half-inning's answer (2026-12-09): "nokey" = the
    /// opponent's pitchers all start on No Key without asking; "key" = ask
    /// per pitcher as usual. Nil = not asked yet.
    var opponentKey: String? = nil

    /// Pitchers the coach chose for a side in this game who aren't on its
    /// roster's pitcher list - a sub picked from All Teams' Players, or a
    /// player put at P (SideScope.pitcher). Keyed by side; optional -
    /// memories saved before have none.
    var chosenPitcherIds: [String: [String]]? = nil

    var chosenPitchers: [GameSide: Set<String>] {
        var result: [GameSide: Set<String>] = [:]
        for (raw, ids) in chosenPitcherIds ?? [:] {
            if let side = GameSide(rawValue: raw) { result[side] = Set(ids) }
        }
        return result
    }

    /// Marks a pitcher as this side's (and no longer the other side's).
    mutating func choosePitcher(_ pitcherId: String, for side: GameSide) {
        var all = chosenPitcherIds ?? [:]
        for key in all.keys { all[key]?.removeAll { $0 == pitcherId } }
        all[side.rawValue, default: []].append(pitcherId)
        chosenPitcherIds = all
    }

    func keyChoice(for pitcherId: String) -> String? { keyChoices?[pitcherId] }

    mutating func setKeyChoice(_ stored: String?, for pitcherId: String) {
        var choices = keyChoices ?? [:]
        choices[pitcherId] = stored
        keyChoices = choices
    }

    var side: GameSide { GameSide(rawValue: pitchingSide) ?? .home }

    /// The side a game reopens on - Away only if the game still has an away
    /// team. Opening from Home and relaunching into an open game both use
    /// it; the relaunch path used to skip it and always came back on Home
    /// (2026-11-28: Hawks were pitching, the relaunch showed Reds).
    func restoredSide(hasAwayTeam: Bool) -> GameSide {
        side == .away && hasAwayTeam ? .away : .home
    }

    func pitcherId(for side: GameSide) -> String? { sides[side.rawValue]?.pitcherId }

    func batterId(for side: GameSide) -> UUID? {
        sides[side.rawValue]?.batterId.flatMap(UUID.init(uuidString:))
    }

    mutating func setPitchingSide(_ side: GameSide) {
        pitchingSide = side.rawValue
    }

    mutating func setPitcher(_ id: String?, for side: GameSide) {
        sides[side.rawValue, default: SideState()].pitcherId = id
    }

    /// Why the pitcher on the button changed (2026-12-09).
    enum PitcherChange {
        /// The coach picked someone (or no one), or a player was put at P.
        case picked
        /// Taken off because they're on the other team - not a choice.
        case offSide
        /// Put back by the app (remembered, P, a reload) - not a choice
        /// either (2026-12-09: a launch-time "first pitcher" pick saved over
        /// the opponent's remembered pitcher after a force quit).
        case restored
    }

    /// The button's pitcher changed. Only a pick is remembered for the side:
    /// taking the other team's pitcher off the button used to save "nobody"
    /// as this side's pitcher, and when the restore that follows ran before
    /// the rosters loaded, the opponent's pitcher was forgotten for good -
    /// the coach re-picked them over and over (2026-12-09, user).
    mutating func notePitcherOnButton(_ id: String?, side: GameSide, change: PitcherChange) {
        guard SidePitcherRestore.remembers(change) else { return }
        setPitcher(id, for: side)
    }

    mutating func setBatter(_ id: UUID?, for side: GameSide) {
        sides[side.rawValue, default: SideState()].batterId = id?.uuidString
    }

    // MARK: Storage

    static let defaultsKey = "trackerSelectionMemoryByGameId"

    static func load(gameId: String, defaults: UserDefaults = .standard) -> TrackerSelectionMemory {
        guard let all = defaults.dictionary(forKey: defaultsKey) as? [String: Data],
              let data = all[gameId],
              let memory = try? JSONDecoder().decode(TrackerSelectionMemory.self, from: data)
        else { return TrackerSelectionMemory() }
        return memory
    }

    /// Reads, changes and writes back one game's memory.
    static func update(gameId: String, defaults: UserDefaults = .standard, _ change: (inout TrackerSelectionMemory) -> Void) {
        guard !gameId.isEmpty else { return }
        var memory = load(gameId: gameId, defaults: defaults)
        change(&memory)
        var all = defaults.dictionary(forKey: defaultsKey) as? [String: Data] ?? [:]
        guard let data = try? JSONEncoder().encode(memory) else { return }
        all[gameId] = data
        defaults.set(all, forKey: defaultsKey)
    }
}
