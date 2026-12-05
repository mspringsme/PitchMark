//
//  FieldedByView.swift
//  PitchMark
//
//  The result sheet's "Fielded by" rows (2026-11-03): for each out on the
//  play, tap the fielders in the order they handled the ball (SS then 1B
//  for a 6-3); for an error, tap who made it. Optional - a pitch saves the
//  same with nothing tapped, it just credits nobody. Rules and storage are
//  in FieldingPlay.swift.
//
//  Always on screen (2026-11-29, user's call): grayed out when the pitch
//  has nothing to credit, every position in view at once (a grid, not a
//  sideways scroll), and a tappable "Suggested" hint per row from where
//  the ball was tapped (FieldingSuggestion) - a hint is never applied by
//  itself.
//
//  Compiled into the Display target too (the result sheet is), so it is
//  listed in that target's membershipExceptions.
//

import SwiftUI

struct FieldedByView: View {
    let slots: [FieldingPlay.OutSlot]
    /// Fielders per slot, keyed by `OutSlot.runner`, in tap order.
    @Binding var answers: [String: [String]]
    let showsErrors: Bool
    @Binding var errors: [String]
    var descriptor: String? = nil
    /// Hints, keyed like `answers` (FieldingSuggestion.outs).
    var suggestedOuts: [String: [String]] = [:]
    var suggestedErrors: [String] = []
    /// Who is playing each position on this pitch ("SS" -> "#7").
    var playerByPosition: [String: String] = [:]

    private var isNeeded: Bool { !slots.isEmpty || showsErrors }

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fielded by")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)

            if isNeeded {
                ForEach(slots, id: \.self) { slot in
                    outRow(slot)
                }

                if showsErrors {
                    errorRow
                }
            } else {
                inactiveRow
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("result.fieldedBy")
    }

    /// Nothing to credit yet: the same row, grayed and untappable, so the
    /// section doesn't jump in and push the field down mid-play.
    private var inactiveRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Out")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("Not needed for this pitch")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            chipGrid { position in
                chip(position, isSelected: false, identifier: "fielding.inactive.\(position)") {}
            }
        }
        .opacity(0.4)
        .disabled(true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fielding.inactive")
    }

    private func outRow(_ slot: FieldingPlay.OutSlot) -> some View {
        let sequence = answers[slot.runner] ?? []
        let notation = sequence.isEmpty
            ? "Tap in order"
            : FieldingPlay.notation(FieldingOut(runner: slot.runner, positions: sequence), descriptor: descriptor)
        let hint = suggestedOuts[slot.runner] ?? []
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(slots.count > 1 ? "\(slot.label) out" : "Out")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(notation)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(sequence.isEmpty ? .secondary : .primary)
                    .accessibilityIdentifier("fielding.\(slot.runner).sequence")
                    .accessibilityValue(sequence.isEmpty ? "none" : notation)
                if !sequence.isEmpty {
                    Button("Clear") { answers[slot.runner] = nil }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("fielding.\(slot.runner).clear")
                }
            }
            if sequence.isEmpty, !hint.isEmpty {
                hintButton(
                    FieldingPlay.notation(FieldingOut(runner: slot.runner, positions: hint), descriptor: descriptor),
                    players: hint,
                    identifier: "fielding.\(slot.runner).suggestion"
                ) {
                    answers[slot.runner] = hint
                }
            }
            chipGrid { position in
                chip(position, isSelected: sequence.contains(position),
                     identifier: "fielding.\(slot.runner).\(position)") {
                    var updated = sequence
                    // A rundown can go back to a fielder, but not twice in a row.
                    guard updated.last != position else { return }
                    updated.append(position)
                    answers[slot.runner] = updated
                }
            }
        }
    }

    private var errorRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Error by")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(FieldingPlay.summary(outs: nil, errors: errors, descriptor: nil) ?? "Tap who")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(errors.isEmpty ? .secondary : .primary)
            }
            if errors.isEmpty, !suggestedErrors.isEmpty,
               let summary = FieldingPlay.summary(outs: nil, errors: suggestedErrors, descriptor: nil) {
                hintButton(summary, players: suggestedErrors, identifier: "fielding.error.suggestion") {
                    errors = suggestedErrors
                }
            }
            chipGrid { position in
                chip(position, isSelected: errors.contains(position),
                     identifier: "fielding.error.\(position)") {
                    if let index = errors.firstIndex(of: position) {
                        errors.remove(at: index)
                    } else {
                        errors.append(position)
                    }
                }
            }
        }
    }

    /// "Suggested 6-3 (#7, #22) - tap to use". Only ever a hint.
    private func hintButton(_ notation: String, players positions: [String], identifier: String,
                            action: @escaping () -> Void) -> some View {
        let names = positions.compactMap { playerByPosition[$0] }
        let who = names.count == positions.count && !names.isEmpty ? " (\(names.joined(separator: ", ")))" : ""
        return Button(action: action) {
            // Bigger (2026-12-04, user: the hint's text was too small).
            HStack(spacing: 8) {
                Image(systemName: "lightbulb")
                Text("Suggested \(notation)\(who)")
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Text("Tap to use")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .font(.body.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.pitchMarkActiveGray.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(notation)
    }

    private func chipGrid<Chip: View>(@ViewBuilder _ chip: @escaping (String) -> Chip) -> some View {
        LazyVGrid(columns: Self.columns, spacing: 6) {
            ForEach(FieldingPlay.positions, id: \.self) { position in
                chip(position)
            }
        }
    }

    private func chip(_ position: String, isSelected: Bool, identifier: String,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(position)
                    .font(.caption.weight(.bold))
                Text("\(FieldingPlay.number(position) ?? 0)" + (playerByPosition[position].map { " · \($0)" } ?? ""))
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .padding(.horizontal, 2)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.pitchMarkActiveGray : Color(.systemGray6))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}
