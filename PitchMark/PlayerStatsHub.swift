//
//  PlayerStatsHub.swift
//  PitchMark
//
//  Home's Players list, a row tapped (2026-11-30, user's call): the
//  player's stats screen, with what the row's gear button held (Image,
//  Edit, Share, Archive, Open Roster...) along its top, plus Moments.
//  The rows lost their Stats and gear buttons. A two-way player gets a
//  Pitching / Hitting & Fielding switch; the stats screens themselves are
//  the same ones the Stats button opened.
//
//  Its own struct so Home's (SettingsView's) type doesn't grow - the
//  actions are built there and handed in.
//

import SwiftUI

/// Which stats a hub opens on, and whether it can switch.
enum PlayerStatsHubRules {
    enum Side: String, CaseIterable, Identifiable {
        case pitching = "Pitching"
        case hitting = "Hitting & Fielding"
        var id: String { rawValue }
    }

    /// The sides this player has, pitching first.
    static func sides(canPitch: Bool, canHit: Bool) -> [Side] {
        (canPitch ? [.pitching] : []) + (canHit ? [.hitting] : [])
    }
}

struct PlayerHubTarget: Identifiable {
    let row: PlayerDirectoryRow
    var id: String { row.id }
}

struct PlayerStatsHub: View {
    let name: String
    let pitcher: Pitcher?
    let hitter: Hitter?
    let pitcherIds: [String]
    let hitterIds: [String]
    let games: [Game]
    let teams: [Team]
    /// The old gear menu's buttons, laid out in a row by this view.
    let actions: AnyView
    /// "Open Reds Roster", right-justified on the photo circle's row.
    let roster: AnyView
    /// Whose photo the circle shows and edits (every player has a Pitcher
    /// record, pitching or not). Nil = no circle.
    let portraitPitcher: Pitcher?
    let onSavePortrait: (UIImage, Pitcher) -> Void
    let moments: AnyView
    /// A player on a team you joined: stats from the coach's games for it
    /// (JoinedTeam.swift).
    var gamesSource: TeamGamesSource? = nil

    @State private var side: PlayerStatsHubRules.Side
    @Environment(\.dismiss) private var dismiss

    init(name: String, pitcher: Pitcher?, hitter: Hitter?, pitcherIds: [String], hitterIds: [String],
         games: [Game], teams: [Team], actions: AnyView, roster: AnyView, portraitPitcher: Pitcher?,
         onSavePortrait: @escaping (UIImage, Pitcher) -> Void, moments: AnyView,
         gamesSource: TeamGamesSource? = nil) {
        self.gamesSource = gamesSource
        self.name = name
        self.pitcher = pitcher
        self.hitter = hitter
        self.pitcherIds = pitcherIds
        self.hitterIds = hitterIds
        self.games = games
        self.teams = teams
        self.actions = actions
        self.roster = roster
        self.portraitPitcher = portraitPitcher
        self.onSavePortrait = onSavePortrait
        self.moments = moments
        _side = State(initialValue: PlayerStatsHubRules.sides(canPitch: pitcher != nil, canHit: hitter != nil).first ?? .pitching)
    }

    /// The photo circle on the left, Open Roster on the right.
    private var portraitRow: AnyView {
        AnyView(HStack(alignment: .center) {
            if let pitcher = portraitPitcher {
                PlayerPortraitButton(pitcher: pitcher) { onSavePortrait($0, pitcher) }
            }
            Spacer(minLength: 8)
            roster
                .buttonStyle(.bordered)
                .tint(Color.pitchMarkActiveGray)
                .font(.subheadline.weight(.semibold))
        })
    }

    private var sides: [PlayerStatsHubRules.Side] {
        PlayerStatsHubRules.sides(canPitch: pitcher != nil, canHit: hitter != nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Done sits above the actions; the stats screens below hide
            // their own title bar here (2026-11-30, user's call).
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .font(.headline)
                    .foregroundStyle(Color.pitchMarkActiveGray)
                    .accessibilityIdentifier("playerHub.done")
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)

            // Stacked, not scrolled (user, 2026-11-30): every action in
            // view, the same size, evenly spaced, gray - not link blue.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                moments
                actions
            }
            .buttonStyle(HubChipButtonStyle())
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("playerHub.actions")

            if sides.count > 1 {
                Picker("Stats", selection: $side) {
                    ForEach(sides) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .accessibilityIdentifier("playerHub.side")
            }

            switch (side, pitcher, hitter) {
            case (.pitching, let pitcher?, _):
                PitcherStatsSheetView(pitcher: pitcher, combinedPitcherIds: pitcherIds, games: games,
                                      ownerUserId: gamesSource?.ownerUid, teams: teams,
                                      portrait: portraitRow, showsTopBar: false, gamesSource: gamesSource)
            case (_, _, let hitter?):
                HitterStatsView(hitter: hitter, combinedHitterIds: hitterIds, games: games, teams: teams,
                                portrait: portraitRow, showsTopBar: false, gamesSource: gamesSource)
            case (_, let pitcher?, nil):
                PitcherStatsSheetView(pitcher: pitcher, combinedPitcherIds: pitcherIds, games: games,
                                      ownerUserId: gamesSource?.ownerUid, teams: teams,
                                      portrait: portraitRow, showsTopBar: false, gamesSource: gamesSource)
            default:
                VStack(spacing: 8) {
                    portraitRow
                    Text(name).font(.title2.weight(.semibold))
                    Text("No stats yet - they start with this player's first tracked pitch or at-bat.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("playerHub.noStats")
            }
        }
    }
}

/// The player sheet's action chips: equal size, icon over a short title,
/// gray on a light fill.
struct HubChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HubChip(configuration: configuration)
    }

    private struct HubChip: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .labelStyle(HubChipLabelStyle())
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.pitchMarkActiveGray)
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.secondarySystemBackground)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.secondary.opacity(0.2), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
        }
    }
}

struct HubChipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 4) {
            configuration.icon
                .font(.body.weight(.semibold))
                .frame(height: 22)
            configuration.title
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
    }
}

/// The player's photo circle in the player sheet (2026-11-30, user's call:
/// tap the circle to change it - was an Image button). Picks and crops in
/// sheets of its own, so the player sheet stays open; the circle refreshes
/// when the saved portrait posts `pitcherPortraitDidChange`.
struct PlayerPortraitButton: View {
    let pitcher: Pitcher
    let onSave: (UIImage) -> Void

    static let size: CGFloat = 72

    @State private var showPicker = false
    @State private var source: UIImage? = nil
    @State private var showCrop = false

    var body: some View {
        Button {
            showPicker = true
        } label: {
            PitcherAvatarView(pitcher: pitcher, size: Self.size)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(Circle().fill(Color.pitchMarkActiveGray))
                        .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Change \(pitcher.name)'s photo")
        .accessibilityIdentifier("playerHub.portrait")
        .appSheet(isPresented: $showPicker, chrome: .none) {
            PitcherImagePicker { image in
                showPicker = false
                guard let image else { return }
                source = image
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showCrop = true }
            }
            .fixedAppDynamicType()
        }
        .appSheet(isPresented: $showCrop) {
            if let source {
                PitcherPortraitCropEditor(
                    sourceImage: source,
                    pitcherName: pitcher.name,
                    onCancel: {
                        showCrop = false
                        self.source = nil
                    },
                    onSave: { cropped in
                        onSave(cropped)
                        showCrop = false
                        self.source = nil
                    }
                )
                .fixedAppDynamicType()
            }
        }
    }
}
