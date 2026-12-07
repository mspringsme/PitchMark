//
//  ClipMarkViews.swift
//  PitchMark
//
//  The tap-mark strip on the game clip camera, and the review panel on the
//  game screen (2026-12-01). Rules: ClipMarks.swift.
//

import SwiftUI
import AVFoundation

/// Two rows of big buttons above Record, the live count, and Undo. Taps
/// only while recording; nothing is saved here.
struct ClipMarkStrip: View {
    @ObservedObject var recorder: ClipMarkRecorder

    private let rows: [[ClipMarkKind]] = [
        [.ball, .calledStrike, .swingingStrike, .foul, .hit],
        [.out, .hbp, .error, .runUs, .runThem]
    ]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                let count = recorder.liveCount
                Text("\(count.balls)-\(count.strikes)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.white)
                    .accessibilityLabel("Count \(count.balls) and \(count.strikes)")
                    .accessibilityIdentifier("clipMarks.count")
                Text(recorder.marks.isEmpty
                     ? (recorder.isRecording ? "Tap a play as it happens" : "Record, then tap plays as they happen")
                     : "\(recorder.marks.count) marked · last: \(recorder.marks.last?.kind.buttonTitle ?? "")")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    recorder.undo()
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .foregroundStyle(.white)
                }
                .disabled(recorder.marks.isEmpty)
                .opacity(recorder.marks.isEmpty ? 0.4 : 1)
                .accessibilityIdentifier("clipMarks.undo")
            }
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row) { kind in
                        Button {
                            if recorder.mark(kind) != nil {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            }
                        } label: {
                            Text(kind.buttonTitle)
                                .font(.subheadline.weight(.bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .foregroundStyle(.white)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(kind.isRun ? Color.green.opacity(0.45) : Color.black.opacity(0.55)))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.white.opacity(0.35), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(!recorder.isRecording)
                        .opacity(recorder.isRecording ? 1 : 0.5)
                        .accessibilityLabel("Mark \(kind.title)")
                        .accessibilityIdentifier("clipMarks.\(kind.rawValue)")
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.25)))
    }
}

/// On the game screen while a clip's marks are reviewed: which mark, its
/// frame, what to do, Skip / Stop. A pitch mark waits for a zone tap; a
/// run mark offers to add the run.
struct ClipMarkReviewPanel: View {
    @ObservedObject var center: ClipMarkReviewCenter
    /// Adds a run (true = Us) through the tracker's own score change.
    let onRun: (Bool) -> Void

    @State private var frame: UIImage? = nil

    var body: some View {
        if let queue = center.queue, let mark = queue.current {
            HStack(alignment: .top, spacing: 10) {
                Group {
                    if let frame {
                        Image(uiImage: frame).resizable().scaledToFill()
                    } else {
                        Color.black.opacity(0.15)
                            .overlay(Image(systemName: "film").foregroundStyle(.secondary))
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text("Clip review · \(queue.positionLabel)")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        GuideLink(article: "tap-marks", compact: true)
                    }
                    Text("\(mark.kind.title) · \(ClipMarkRules.timeLabel(mark.seconds))")
                        .font(.headline)
                        .accessibilityIdentifier("clipReview.mark")
                    if mark.kind.isRun {
                        Button {
                            onRun(mark.kind == .runUs)
                            center.done()
                        } label: {
                            Label(mark.kind == .runUs ? "Add a run to Us" : "Add a run to Them", systemImage: "plus.circle.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.pitchMarkActiveGray)
                        .accessibilityIdentifier("clipReview.addRun")
                    } else {
                        Text("Tap where it went - the result opens with \(mark.kind.title) on.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Button("Skip") { center.skip() }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("clipReview.skip")
                        Button("Stop Review", role: .destructive) { center.stop() }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("clipReview.stop")
                    }
                    .font(.caption.weight(.semibold))
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.pitchMarkActiveGray.opacity(0.4), lineWidth: 1))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("clipReview.panel")
            .task(id: mark.id) { frame = await Self.frame(url: center.videoURL, at: mark.seconds) }
        }
    }

    /// The clip's frame at a mark (nil without the video).
    static func frame(url: URL?, at seconds: Double) async -> UIImage? {
        guard let url else { return nil }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        guard let image = try? await generator.image(at: time).image else { return nil }
        return UIImage(cgImage: image)
    }
}
