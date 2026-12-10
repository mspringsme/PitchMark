//
//  TrackerLayout.swift
//  PitchMark
//
//  The game screen's layout (2026-12-08, user's redesign): a top row
//  (matchup + Key menu), a left column that runs to the tab bar (Switch,
//  the at-bat list, who's pitching, Map / gear), and on the right the pitch
//  chips, a Game | Zone toggle, and the Game panel drawn over the strike
//  zone. There's more time between pitches than on them, so the Game panel
//  is in front; a chip tap (or Zone) brings the zone forward, and a saved
//  pitch puts the panel back unless the coach picked Zone themselves.
//  Nothing scrolls the whole screen.
//
//  Small top-level views: PitchTrackerView's own type is at the edge of the
//  stack (see CLAUDE.md), so its new parts live here.
//

import SwiftUI

/// Widths and heights, plain so they can be tested per device.
enum TrackerLayout {
    /// The least height the game screen fits in (the iPhone 16e's, the
    /// smallest that fits); shorter phones scroll (FitOrScroll).
    static let minimumGameHeight: CGFloat = 714
    /// The at-bat column (was 60; it now holds the pitcher too).
    static let leftColumnWidth: CGFloat = 84
    static let gap: CGFloat = 8
    static let sideMargin: CGFloat = 12

    /// A batter button in the at-bat column: wider than the old 40 x 40 so
    /// the last name fits under the number.
    /// Taller for the average / game-record line on top (2026-12-10).
    static let batterButtonSize = CGSize(width: 64, height: 60)

    /// The last word of a player's name ("Kenzie Smith" -> "Smith"; a
    /// one-word name is itself). None for a number-only player ("#12") or
    /// an empty name - the button then shows just the number.
    static func batterLastName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, NumberOnlyName.number(in: trimmed) == nil else { return nil }
        return trimmed.split(whereSeparator: { $0.isWhitespace }).last.map(String.init)
    }

    /// The right column's width on a screen this wide.
    static func rightColumnWidth(screenWidth: CGFloat, hasLeftColumn: Bool) -> CGFloat {
        screenWidth - sideMargin * 2 - (hasLeftColumn ? leftColumnWidth + gap : 0)
    }
}

/// Game | Zone, under the chips.
struct TrackerViewToggle: View {
    @ObservedObject var ui: TrackerUIState

    var body: some View {
        Picker("Show", selection: Binding(
            get: { ui.zoneInFront },
            set: { zone in
                ui.zoneInFront = zone
                // Picking Zone yourself keeps it there after a pitch saves.
                ui.zonePinnedByUser = zone
            }
        )) {
            Text("Game").tag(false)
            Text("Zone").tag(true)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("tracker.view")
    }
}

/// The two columns, with the Game panel drawn over the zone. Normally the
/// panel fills the right column from the zone's top to the tab bar; on the
/// Cards tab it spans the whole width (over the at-bat column too), because
/// the pitch cards don't fit the narrow column (user, 2026-12-08). The panel
/// steps aside while a clip's pitch mark is reviewed - that needs a zone tap;
/// a run mark doesn't, and the score stays in view for it.
///
/// Its rows stack to fit (ViewThatFits) - never shrunk with a scale effect:
/// that drew right but sent taps to the wrong control (2nd base opened 3rd).
struct TrackerColumns: View {
    @ObservedObject var ui: TrackerUIState
    @ObservedObject var clipReview: ClipMarkReviewCenter
    /// Above the at-bat list: Switch (coach only), as tall as the chips card
    /// so the list starts level with Game | Zone (2026-12-08).
    let topLeft: AnyView?
    let left: AnyView?
    let rightWidth: CGFloat
    let chips: AnyView
    let zone: AnyView
    let panel: AnyView
    /// The Cards tab: the panel takes the full width.
    let panelFullWidth: Bool
    /// The phone's width - the Cards panel runs edge to edge, like the old
    /// bottom section, without widening (and shifting) the layout.
    let screenWidth: CGFloat
    /// "Saved · Undo · Edit" - see `toastTop`. Never on the toggle itself:
    /// there it swallowed taps meant for Zone.
    let toast: AnyView
    /// Under the zone card: the pitcher's recent pitches (ZoneFooter.swift).
    var recent: AnyView? = nil
    /// The bottom of the column: game clock + count line.
    var bottomBar: AnyView? = nil

    @State private var chipsHeight: CGFloat = 0

    private var columnsWidth: CGFloat {
        (left == nil ? 0 : TrackerLayout.leftColumnWidth + TrackerLayout.gap) + rightWidth
    }

    private var panelWidth: CGFloat {
        if panelFullWidth { return screenWidth }
        return rightWidth
    }

    private var panelX: CGFloat {
        if panelFullWidth { return -TrackerLayout.sideMargin }
        return left == nil ? 0 : TrackerLayout.leftColumnWidth + TrackerLayout.gap
    }

    @State private var zoneTop: CGFloat = 0
    @State private var zoneBottom: CGFloat = 0
    @State private var columnsHeight: CGFloat = 0

    /// Where "Saved · Undo · Edit" sits: over the top of the Game panel when
    /// it's in front, under the zone when the zone is - over the zone it hid
    /// the top row of spots (2026-12-08, user). Kept on screen on a short
    /// phone.
    private var toastTop: CGFloat {
        guard !showsPanel else { return zoneTop }
        let below = zoneBottom + 8
        return columnsHeight > 0 ? min(below, columnsHeight - 50) : below
    }

    private static let space = "trackerColumns"

    private var showsPanel: Bool {
        !ui.zoneInFront && clipReview.current?.kind.isPitch != true
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(alignment: .top, spacing: TrackerLayout.gap) {
                if let left {
                    VStack(spacing: 6) {
                        Group {
                            if let topLeft { topLeft } else { Color.clear }
                        }
                        .frame(height: chipsHeight)
                        left
                    }
                    .frame(width: TrackerLayout.leftColumnWidth)
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                VStack(spacing: 6) {
                    chips
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chipsHeight = $0 }
                    TrackerViewToggle(ui: ui)
                    zone
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .named(Self.space))
                        } action: { frame in
                            zoneTop = frame.minY
                            zoneBottom = frame.maxY
                        }
                    if let recent {
                        recent.padding(.top, 4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // The clock sits in the middle of whatever room is left.
                    if let bottomBar {
                        bottomBar.frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Spacer(minLength: 0)
                    }
                }
                .frame(width: rightWidth)
                .frame(maxHeight: .infinity, alignment: .top)
            }

            if showsPanel {
                panel
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(.systemBackground))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 6, x: 0, y: 3)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("tracker.gamePanel")
                    .frame(width: panelWidth)
                    // Padding, not .offset: with the sections' own shadows an
                    // offset panel drew in one place and took taps in
                    // another (2nd base opened 3rd, 2026-12-08).
                    .padding(.leading, panelX)
                    // Reports the columns' width whatever the panel's, so a
                    // wide panel never shifts the layout.
                    .frame(width: columnsWidth, alignment: .leading)
                    .padding(.top, zoneTop)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topLeading) {
            toast
                .frame(width: rightWidth, height: 48)
                .padding(.leading, left == nil ? 0 : TrackerLayout.leftColumnWidth + TrackerLayout.gap)
                .padding(.top, toastTop)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { columnsHeight = $0 }
        .coordinateSpace(.named(Self.space))
        .animation(.easeInOut(duration: 0.2), value: ui.zoneInFront)
        .animation(.easeInOut(duration: 0.2), value: panelFullWidth)
    }
}

/// "PITCHING / Reds" stacked to fit the at-bat column. `side`
/// ("home"/"away") rides as the accessibility value for UI tests.
struct ColumnPitchingHeader: View {
    let team: String
    let side: String

    var body: some View {
        VStack(spacing: 0) {
            Text("PITCHING")
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(.secondary)
            Text(team)
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pitching: \(team)")
        .accessibilityIdentifier("pitching.side")
        .accessibilityValue(side)
    }
}

/// The matchup on the left of the top row ("Lightning vs. Hawks").
struct TrackerMatchupTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("tracker.matchup")
    }
}

/// The at-bat column's Stats: this pitcher's stats and the game summary in
/// one sheet, Pitcher | Game (2026-12-08, user's call - two buttons for
/// them read as redundant).
struct GameStatsAndSummarySheet: View {
    enum Tab: Hashable { case pitcher, game }

    let pitcher: AnyView
    let game: AnyView
    @State private var tab: Tab = .pitcher

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $tab) {
                Text("Pitcher").tag(Tab.pitcher)
                Text("Game").tag(Tab.game)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .accessibilityIdentifier("stats.tab")

            if tab == .pitcher {
                pitcher
            } else {
                game
            }
        }
    }
}

/// The runners card's little field (2026-12-09): home, 1st, 2nd, 3rd and
/// each position's spot, in points. Outfielders sit just past the infield
/// to save room (user's call). Fielder numbers never take taps, so only
/// the bases' 44 pt squares must stay apart.
enum RunnersFieldLayout {
    static let size = CGSize(width: 220, height: 236)
    /// A true diamond (2026-12-09, user): the four bases sit `baseDistance`
    /// from its centre straight up, down, left and right, so the base paths
    /// meet at right angles.
    static let center = CGPoint(x: 110, y: 132)
    static let baseDistance: CGFloat = 62
    /// Home, 1st, 2nd, 3rd.
    static let bases: [CGPoint] = [
        CGPoint(x: center.x, y: center.y + baseDistance),
        CGPoint(x: center.x + baseDistance, y: center.y),
        CGPoint(x: center.x, y: center.y - baseDistance),
        CGPoint(x: center.x - baseDistance, y: center.y)
    ]
    static let order = ["P", "C", "1B", "2B", "SS", "3B", "LF", "CF", "RF"]
    static let fielders: [String: CGPoint] = [
        "P": CGPoint(x: 110, y: 140),
        "C": CGPoint(x: 110, y: 222),
        "1B": CGPoint(x: 198, y: 104),
        "2B": CGPoint(x: 158, y: 82),
        "SS": CGPoint(x: 62, y: 82),
        "3B": CGPoint(x: 22, y: 104),
        "LF": CGPoint(x: 34, y: 26),
        "CF": CGPoint(x: 110, y: 18),
        "RF": CGPoint(x: 186, y: 26)
    ]
}


/// The fielding team's positions sheet, opened from the runners card's
/// Fielders button - the same `FieldPositionsView` the lineup sheet opens,
/// writing the same map (2026-12-09).
struct FieldersPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let cells: [JerseyCell]
    let positions: [UUID: String]
    let nameById: [UUID: String]
    let onChange: (([UUID: String]) -> Void)?

    func body(content: Content) -> some View {
        content.appSheet(isPresented: $isPresented, chrome: .handle) {
            FieldPositionsView(title: title, cells: cells, positions: positions,
                               nameById: nameById, onChange: onChange)
                .presentationDetents([.large])
        }
    }
}

/// The inning circles' taps (2026-12-09, user): a new inning's circle goes
/// to its top (top half filled); tapping the current inning's circle again
/// goes to the bottom (bottom half filled), and again back to the top. Only
/// innings already played are filled all the way.
enum InningHalfTap {
    enum Fill: Equatable { case empty, top, bottom, full }

    static func tap(circle: Int, inning: Int, bottom: Bool) -> (inning: Int, bottom: Bool) {
        circle == inning ? (inning, !bottom) : (circle, false)
    }

    static func fill(circle: Int, inning: Int, bottom: Bool) -> Fill {
        if circle < inning { return .full }
        if circle > inning { return .empty }
        return bottom ? .bottom : .top
    }
}

/// The game screen fits one screen and never scrolls - unless the phone is
/// too short for it (an iPhone SE), where it scrolls instead of hiding
/// controls under the tab bar (2026-12-10, user). Taller phones lay out
/// exactly as before: the content gets the whole height.
struct FitOrScroll<Content: View>: View {
    let minHeight: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geo in
            Group {
                if geo.size.height >= minHeight {
                    content.frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        content.frame(width: geo.size.width, height: minHeight, alignment: .top)
                    }
                    .accessibilityIdentifier("tracker.scroll")
                }
            }
            // The height the layout gets, for UI tests.
            .overlay(alignment: .topLeading) {
                Color.clear.frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityIdentifier("tracker.fitHeight")
                    .accessibilityValue("\(Int(geo.size.height))")
            }
        }
    }
}
