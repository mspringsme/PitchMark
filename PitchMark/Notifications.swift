import Foundation

extension Notification.Name {
    // Fired when a pitch color override is saved in the color picker
    static let pitchColorDidChange = Notification.Name("pitchColorDidChange")

    // Fired when the jersey order (lineup) changes via drag/drop or move actions
    static let jerseyOrderChanged = Notification.Name("jerseyOrderChanged")

    // Fired when a game session is chosen from a sheet
    static let gameOrSessionChosen = Notification.Name("gameOrSessionChosen")

    // Fired when a game session is deleted
    static let gameOrSessionDeleted = Notification.Name("gameOrSessionDeleted")

    // Fired from Home's "Close Game" action to take the open game out of
    // in-use status (clears activeGameId and tears the tracker's listeners
    // down), so the game - and the teams/players on it - become deletable.
    static let activeGameShouldClose = Notification.Name("activeGameShouldClose")
    // The tracker's "Final Score…" (2026-12-01): Home opens its Final Score
    // sheet for this game ("gameId"), which knows the team schedule rules.
    static let finalScoreRequested = Notification.Name("finalScoreRequested")
    // The tracker's "Game Summary…" (2026-12-03): Home opens this game's
    // past-game card with its summary ("gameId"), even mid-game.
    static let gameSummaryRequested = Notification.Name("gameSummaryRequested")
    // A finalized game's score changed in the tracker ("gameId", "us",
    // "them"): Home moves its final (and the team's official one).
    static let finalizedScoreChanged = Notification.Name("finalizedScoreChanged")
    // Home set a game's final ("gameId", "us", "them"): the tracker's
    // scoreboard follows when that game is open.
    static let finalScoreApplied = Notification.Name("finalScoreApplied")

    // Fired by the tracker when creating a code grid key is the only thing
    // that can clear the screen the coach is looking at (no key exists, so
    // the tracker's content section is blurred and non-interactive). Home
    // responds by expanding Code Grid Keys and opening a new-key editor -
    // the same thing that section's own "+" does. The tracker switches to
    // the Home tab either way, so a missed notification costs the coach one
    // extra tap rather than stranding them.
    static let createCodeGridKeyRequested = Notification.Name("createCodeGridKeyRequested")

    // Fired to request that progress be reset for a given session (or general)
    static let practiceProgressReset = Notification.Name("practiceProgressReset")

    // Fired when the selected template changes (e.g., from SettingsView)
    static let templateSelectionDidChange = Notification.Name("templateSelectionDidChange")

    // Fired when pitcher sharing/ownership updates should refresh UI
    static let pitcherSharedUpdated = Notification.Name("pitcherSharedUpdated")

    // Fired when a local pitcher portrait is saved or removed
    static let pitcherPortraitDidChange = Notification.Name("pitcherPortraitDidChange")

    // Fired to close the display-only window
    static let displayOnlyExitRequested = Notification.Name("displayOnlyExitRequested")

    // Fired to present the display-only full-screen view
    static let displayOnlyPresentRequested = Notification.Name("displayOnlyPresentRequested")

    // Fired after Stripe returns from a successful retail checkout
    static let retailCheckoutSucceeded = Notification.Name("retailCheckoutSucceeded")

    // Fired only after permanent server-side account deletion succeeds, allowing
    // mounted views to discard private in-memory buffers before local files vanish.
    static let permanentAccountLocalDataWillPurge = Notification.Name("permanentAccountLocalDataWillPurge")
}
