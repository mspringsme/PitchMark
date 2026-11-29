//
//  CountDraft.swift
//  PitchMark
//
//  The pitch result sheet's count: the count before this pitch (the seed),
//  an optional hand correction, and when a change may be published to the
//  tracker. The count shown is always *derived* - seed + current selection
//  through AtBatCountRules - never accumulated, so changing a selection
//  replaces its effect instead of stacking it.
//
//  Pulled out of PitchResultSheetView (2026-10-31) so it can be unit tested.
//  Compiled into the Display target too (PitchResultsSheetView is), so it is
//  listed in that target's membershipExceptions.
//

import Foundation

/// The coach changed the count by hand on the tracker (the ball/strike
/// circles) - e.g. 3-2 back to 3-1. It wins over the batter's last saved
/// pitch for that batter's next pitch, but only while no newer pitch has
/// been saved: the saved pitch beats the live count otherwise, because a
/// partner's live count can lag (the "Ball 1 instead of Ball 4" fix).
struct CountCorrection: Equatable {
    /// GameProgress.batterKey of the batter it was made for.
    var batterKey: String
    /// That batter's latest saved pitch when the change was made (nil =
    /// none yet). Timestamps, not ids: a just-saved pitch gets its id later.
    var afterPitchAt: Date?
    var count: AtBatCount

    /// The correction, if it still holds for this batter's next pitch.
    func applies(batterKey key: String?, latestPitchAt: Date?) -> AtBatCount? {
        guard let key, key == batterKey, latestPitchAt == afterPitchAt else { return nil }
        return count
    }

    /// The batter's latest saved pitch - by batter id, else by jersey. The
    /// result sheet seeds from this same pitch, so the two always agree.
    static func latestPitch(batterId: String?, jersey: String?, in events: [PitchEvent]) -> PitchEvent? {
        let jersey = jersey?.trimmingCharacters(in: .whitespacesAndNewlines)
        return events
            .filter { existing in
                if let batterId, !batterId.isEmpty { return existing.opponentBatterId == batterId }
                if let jersey, !jersey.isEmpty {
                    return existing.opponentJersey?.trimmingCharacters(in: .whitespacesAndNewlines) == jersey
                }
                return false
            }
            .max(by: { $0.timestamp < $1.timestamp })
    }
}

struct CountDraft: Equatable {
    /// The count before this pitch.
    var seed: AtBatCount = .start
    /// Set only when the user taps the count circles by hand. Kept apart from
    /// the seed so the pitch rules never add the pitch on top a second time.
    var manualOverride: AtBatCount? = nil
    /// True once seeded for the current presentation of the sheet.
    private(set) var isSeeded = false

    /// Where the next pitch's count starts, best source first: when editing a
    /// saved pitch, the count it was thrown at; else a hand correction made on
    /// the tracker since this batter's last pitch (CountCorrection); else the active batter's last
    /// saved pitch (its stored count is already the reset 0-0 after an at-bat
    /// ended), else the tracker's live count, else the per-batter memory,
    /// else 0-0.
    static func seed(
        editedPitchSeed: AtBatCount? = nil,
        handCorrection: AtBatCount? = nil,
        lastSavedPitchCount: (balls: Int?, strikes: Int?)?,
        liveCount: (balls: Int, strikes: Int)?,
        rememberedCount: (balls: Int, strikes: Int)?
    ) -> AtBatCount {
        if let editedPitchSeed { return editedPitchSeed }
        if let handCorrection { return handCorrection }
        if let saved = lastSavedPitchCount, let balls = saved.balls, let strikes = saved.strikes {
            return AtBatCount(balls: balls, strikes: strikes)
        }
        let fallback = liveCount ?? rememberedCount ?? (0, 0)
        return AtBatCount(balls: fallback.balls, strikes: fallback.strikes)
    }

    /// The sheet opened: start from `seed` with no correction.
    mutating func open(seed: AtBatCount) {
        self.seed = seed
        manualOverride = nil
        isSeeded = true
    }

    /// The sheet closed (or is about to re-seed).
    mutating func close() {
        manualOverride = nil
        isSeeded = false
    }

    /// The count shown in the sheet and written onto the saved pitch.
    func resolved(_ facts: AtBatCountRules.PitchFacts) -> AtBatCount {
        manualOverride ?? AtBatCountRules.apply(facts, to: seed).count
    }

    /// The count the circles show (2026-11-28, user's call): the count the
    /// at-bat reached. A pitch that ends it (walk, strikeout, hit, out) keeps
    /// the count it was thrown at on screen - 3-1 on a walk, not 0-0 - while
    /// the saved pitch still stores the reset count (`resolved`).
    func shown(_ facts: AtBatCountRules.PitchFacts) -> AtBatCount {
        terminal(facts) == nil ? resolved(facts) : seed
    }

    /// How the at-bat ended on this pitch, if it did. A hand-corrected count
    /// is the user stating the result directly, so nothing is inferred.
    func terminal(_ facts: AtBatCountRules.PitchFacts) -> AtBatTerminal? {
        guard manualOverride == nil else { return nil }
        return AtBatCountRules.apply(facts, to: seed).terminal
    }

    /// A ball circle tapped by hand: tapping the filled value steps down by
    /// one, any other value sets it.
    mutating func tapBall(_ value: Int, facts: AtBatCountRules.PitchFacts) {
        let current = shown(facts)
        let next = current.balls == value ? max(0, value - 1) : value
        manualOverride = AtBatCount(balls: next, strikes: current.strikes)
    }

    mutating func tapStrike(_ value: Int, facts: AtBatCountRules.PitchFacts) {
        let current = shown(facts)
        let next = current.strikes == value ? max(0, value - 1) : value
        manualOverride = AtBatCount(balls: current.balls, strikes: next)
    }

    /// The count the tracker goes back to when the sheet closes unsaved
    /// (2026-11-28): what it showed when the sheet opened - but only if the
    /// sheet's own preview is still what it shows. Anything else (a
    /// partner's pitch arriving meanwhile) is newer and stays.
    static func restoreOnClose(opened: AtBatCount?, lastPublished: AtBatCount?, trackerNow: AtBatCount?) -> AtBatCount? {
        guard let opened, let lastPublished, trackerNow == lastPublished, opened != lastPublished else { return nil }
        return opened
    }

    /// Whether a change to the shown count goes out to the tracker. Only
    /// while the sheet is open and seeded: tearing it down clears the
    /// selection, the shown count falls back to the pre-pitch seed, and
    /// publishing that would overwrite the count the save just committed.
    func shouldPublish(isPresented: Bool) -> Bool {
        isPresented && isSeeded
    }
}
