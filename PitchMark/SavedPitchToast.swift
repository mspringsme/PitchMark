//
//  SavedPitchToast.swift
//  PitchMark
//
//  Save Result saves at once (2026-12-04, user's call A + C): a toast at the
//  bottom, "Saved · Undo · Edit", for about 6 seconds. Undo is the tracker's
//  Undo Last Pitch. Edit takes the pitch back and opens the review screen
//  on it - Save puts the corrected pitch in, Back puts the original back -
//  so there's always exactly one. The review still opens on its own when a
//  play probably needs a look (PitchSaveReview).
//

import SwiftUI

struct SavedPitchNotice: Identifiable, Equatable {
    let id = UUID()
    let event: PitchEvent

    static func == (a: SavedPitchNotice, b: SavedPitchNotice) -> Bool { a.id == b.id }

    /// How long the toast stays.
    static let seconds: Double = 6

    /// "Ball · #12" / "Hit · #7"
    var text: String {
        let what = (event.outcome?.isEmpty == false ? event.outcome : nil)
            ?? (event.isBall == true ? "Ball" : (event.isStrike ? "Strike" : "Pitch"))
        let jersey = (event.opponentJersey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return jersey.isEmpty ? "Saved · \(what ?? "Pitch")" : "Saved · \(what ?? "Pitch") · #\(jersey)"
    }
}

/// The edit screen after "Edit" (at the tracker's root).
struct SavedPitchToastPresenter: ViewModifier {
    @ObservedObject var ui: TrackerUIState
    /// Puts a pitch (the corrected one, or the original on Back) in.
    let onPutBack: (PitchEvent) -> Void

    func body(content: Content) -> some View {
        content
            .appSheet(item: $ui.pitchToEditAfterSave, chrome: .none) { notice in
                SavedPlayReviewSheetView(
                    title: "Edit Pitch",
                    summaryLines: [],
                    initialEvent: notice.event,
                    onBack: {
                        onPutBack(notice.event)
                        ui.pitchToEditAfterSave = nil
                    },
                    onSave: { edited in
                        onPutBack(edited)
                        ui.pitchToEditAfterSave = nil
                    }
                )
                .interactiveDismissDisabled(true)
                .fixedAppDynamicType()
            }
    }
}

/// "Saved · Undo · Edit", laid exactly over the count / Cards / score bar
/// (2026-12-04, user: right where the eye goes after a play, and as
/// prominent as possible). Fills whatever frame it's overlaid on.
struct SavedPitchToastBar: View {
    @ObservedObject var ui: TrackerUIState
    let onUndo: () -> Void

    var body: some View {
        ZStack {
            if let notice = ui.savedPitchNotice {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                    Text(notice.text)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Button {
                        ui.savedPitchNotice = nil
                        onUndo()
                    } label: {
                        Text("Undo").foregroundStyle(.white)
                    }
                    .font(.headline)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.pitchMarkActiveGray)
                    .accessibilityIdentifier("savedToast.undo")
                    Button("Edit") {
                        ui.savedPitchNotice = nil
                        onUndo()
                        ui.pitchToEditAfterSave = notice
                    }
                    .font(.headline)
                    .buttonStyle(.bordered)
                    .tint(.primary)
                    .accessibilityIdentifier("savedToast.edit")
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(.systemBackground))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.green.opacity(0.8), lineWidth: 2)
                )
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .transition(.scale(scale: 0.96).combined(with: .opacity))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("savedToast")
                .task(id: notice.id) {
                    try? await Task.sleep(nanoseconds: UInt64(SavedPitchNotice.seconds * 1_000_000_000))
                    if ui.savedPitchNotice?.id == notice.id {
                        withAnimation { ui.savedPitchNotice = nil }
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: ui.savedPitchNotice)
    }
}
