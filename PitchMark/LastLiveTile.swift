//
//  LastLiveTile.swift
//  PitchMark
//
//  Home's top-right tile (2026-11-30), the mirror of NEXT on the left:
//  LIVE (the game open in the tracker, with its score, inning and how long
//  it's been going), else LAST (the most recent game played, with the
//  result), else "No games yet". Which one is LastLiveCard's call
//  (LastLive.swift); this only draws it. Same size, corners, fill, border
//  and padding as NextUpTile.
//

import SwiftUI

struct LastLiveTile: View {
    let state: LastLiveCard.State
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            content
                .padding(9)
                .frame(width: NextUpTile.size, height: NextUpTile.size, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(.secondarySystemBackground)))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(state == .loading)
        .accessibilityIdentifier("home.lastLive")
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            VStack(alignment: .leading, spacing: 2) {
                header("LAST", icon: "clock.arrow.circlepath")
                Spacer(minLength: 0)
                ProgressView()
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Last game: loading")

        case .empty:
            VStack(alignment: .leading, spacing: 2) {
                header("LAST", icon: "clock.arrow.circlepath")
                Spacer(minLength: 0)
                Text("No games yet")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("No games yet")
            .accessibilityHint("Starts a new game")

        case .last(let last):
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    header("LAST", icon: nil)
                    Spacer(minLength: 0)
                    if let result = last.result {
                        Text(result.rawValue)
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(Color(.systemBackground))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.pitchMarkActiveGray))
                    }
                }
                score(us: last.us, them: last.them)
                Spacer(minLength: 0)
                Text("vs \(last.opponent)")
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(last.date.formatted(.dateTime.weekday(.abbreviated).month(.defaultDigits).day()))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(lastSpoken(last))
            .accessibilityHint("Opens the game")

        case .live(let live):
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        // The word carries it, not the colour; an
                        // unconfirmed list says so and goes gray.
                        Circle()
                            .fill(live.isConfirmed ? Color.red : Color.secondary)
                            .frame(width: 7, height: 7)
                        Text(live.isConfirmed ? "LIVE" : "LIVE?")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    score(us: live.us, them: live.them)
                    Spacer(minLength: 0)
                    Text("vs \(live.opponent)")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(liveLine(live, now: context.date))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .ignore)
                // To the minute, and not marked as updating, so VoiceOver
                // never reads the timer out on its own.
                .accessibilityLabel(liveSpoken(live, now: context.date))
                .accessibilityHint("Opens the game")
            }
        }
    }

    private func header(_ title: String, icon: String?) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption2.weight(.heavy))
                .foregroundStyle(.secondary)
            if let icon {
                Spacer(minLength: 0)
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The most prominent thing: our score first, labelled, so it's clear
    /// which is ours.
    private func score(us: Int, them: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(us)–\(them)")
                .font(.title2.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("US – THEM")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.secondary)
        }
    }

    private func liveLine(_ live: LastLiveCard.Live, now: Date) -> String {
        let inning = "Inn \(live.inning)"
        if !live.isConfirmed { return "\(inning) · offline" }
        guard let elapsed = LastLiveCard.elapsedText(since: live.startedAt, now: now) else { return inning }
        return "\(inning) · \(elapsed)"
    }

    private func liveSpoken(_ live: LastLiveCard.Live, now: Date) -> String {
        var parts = [live.isConfirmed ? "Live game" : "Live game, not confirmed - offline",
                     "versus \(live.opponent)",
                     "us \(live.us), them \(live.them)",
                     "inning \(live.inning)"]
        if live.isConfirmed, let spoken = LastLiveCard.elapsedSpoken(since: live.startedAt, now: now) {
            parts.append(spoken)
        }
        return parts.joined(separator: ", ")
    }

    private func lastSpoken(_ last: LastLiveCard.Last) -> String {
        let result: String = {
            switch last.result {
            case .win?: return "won"
            case .loss?: return "lost"
            case .tie?: return "tied"
            case nil: return "final"
            }
        }()
        return "Last game, \(last.date.formatted(date: .abbreviated, time: .omitted)), versus \(last.opponent), \(result), us \(last.us), them \(last.them)"
    }
}

#Preview("LIVE") {
    LastLiveTile(state: .live(.init(gameId: "g", opponent: "Hawks", us: 5, them: 3, inning: 4,
                                    startedAt: Date().addingTimeInterval(-65 * 60), isConfirmed: true)), onTap: {})
        .padding()
}

#Preview("LIVE - long name, offline") {
    LastLiveTile(state: .live(.init(gameId: "g", opponent: "Northern Colorado Thunderbirds 14U Gold", us: 12, them: 11,
                                    inning: 7, startedAt: nil, isConfirmed: false)), onTap: {})
        .padding()
}

#Preview("LAST") {
    LastLiveTile(state: .last(.init(gameId: "g", opponent: "Storm", us: 2, them: 6, date: Date(), result: .loss)), onTap: {})
        .padding()
}

#Preview("LAST - long name, large text") {
    LastLiveTile(state: .last(.init(gameId: "g", opponent: "Mountain View Lightning Fastpitch", us: 10, them: 10,
                                    date: Date(), result: .tie)), onTap: {})
        .padding()
        .dynamicTypeSize(.xxxLarge)
}

#Preview("EMPTY") {
    LastLiveTile(state: .empty, onTap: {})
        .padding()
}

#Preview("Loading") {
    LastLiveTile(state: .loading, onTap: {})
        .padding()
}
