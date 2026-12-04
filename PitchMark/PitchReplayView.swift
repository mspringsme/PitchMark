//
//  PitchReplayView.swift
//  PitchMark
//
//  Pitch Replay screen: the at-bat on the coach's location grid, pitcher's
//  view facing the catcher, with the recap controls (replay, step, show
//  all, filters, pitch list). Rules: PitchReplay.swift; motion:
//  PitchReplayMotion.swift. Opened from a play in a follower's game feed
//  (FollowerGameView); the coach's own entry point comes next.
//
//  Drawing is Core Graphics inside a SwiftUI Canvas: the prototype was a
//  2D canvas, and CG has its two-point radial gradients, transparency
//  layers and destination-in blending, which the ball shading and the
//  bat's fade toward the hands need.
//  PitchMark only.
//

import Combine
import SwiftUI
import UIKit

// MARK: - Playback

@MainActor
final class PitchReplayPlayer: ObservableObject {
    struct Flight: Equatable {
        let index: Int
        let start: Date
    }

    @Published private(set) var pitches: [ReplayPitch] = []
    @Published var filter: ReplayFilter = .all
    /// Pitches whose markers are drawn: 0..<shown.
    @Published private(set) var shown = 0
    @Published private(set) var selected: Int? = nil
    @Published private(set) var flight: Flight? = nil
    /// The location of the last pitch to finish - its gray ring stays until
    /// the next pitch or a reset.
    @Published private(set) var lastDone: ReplayLocation? = nil
    @Published private(set) var status = ""

    /// Reduce Motion: each pitch jumps to its end.
    var reduceMotion = false
    private var token = 0

    var filteredIndices: [Int] {
        pitches.indices.filter { filter.passes(pitches[$0]) }
    }

    func load(_ pitches: [ReplayPitch]) {
        stop()
        self.pitches = pitches
        shown = pitches.count
        selected = nil
        status = pitches.isEmpty ? "No pitches in this at-bat." : "Tap a numbered marker to replay it."
    }

    func stop() {
        token += 1
        flight = nil
        lastDone = nil
    }

    /// Timeline ms into the flying pitch.
    func timeline(at date: Date) -> Double? {
        guard let flight else { return nil }
        return PitchReplayTiming.timeline(realSeconds: max(0, date.timeIntervalSince(flight.start)))
    }

    func describe(_ i: Int) -> String {
        let p = pitches[i]
        return "Pitch \(i + 1): \(p.location.name). \(p.resultText). \(p.countBefore.displayText) → \(p.afterText)"
    }

    private func playPitch(_ i: Int, then done: (() -> Void)? = nil) {
        let mine = token
        selected = i
        shown = max(shown, i)
        lastDone = nil
        status = describe(i)
        let finish = { [weak self] in
            guard let self, mine == self.token else { return }
            self.flight = nil
            self.lastDone = self.pitches[i].location
            self.shown = max(self.shown, i + 1)
            done?()
        }
        if reduceMotion {
            flight = nil
            finish()
            return
        }
        flight = Flight(index: i, start: Date())
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(PitchReplayTiming.realSeconds(PitchReplayTiming.end) * 1_000_000_000))
            finish()
        }
    }

    func replayAll() {
        stop()
        let queue = filteredIndices
        shown = 0
        selected = nil
        guard !queue.isEmpty else {
            status = "No pitches match this filter."
            return
        }
        playQueue(queue[...])
    }

    private func playQueue(_ queue: ArraySlice<Int>) {
        guard let first = queue.first else { return }
        let mine = token
        playPitch(first) { [weak self] in
            let rest = queue.dropFirst()
            guard !rest.isEmpty else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(PitchReplayTiming.realSeconds(PitchReplayTiming.gap) * 1_000_000_000))
                guard let self, mine == self.token else { return }
                self.playQueue(rest)
            }
        }
    }

    func step(_ direction: Int) {
        stop()
        guard !pitches.isEmpty else { return }
        let ids = filteredIndices
        let current = selected ?? -1
        let to = direction > 0 ? ids.first { $0 > current } : ids.last { $0 < current }
        guard let to else { return }
        shown = to
        playPitch(to)
    }

    func showAll() {
        stop()
        shown = pitches.count
        selected = nil
        status = "Tap a numbered marker to replay it."
    }

    func replay(_ i: Int) {
        guard pitches.indices.contains(i) else { return }
        stop()
        shown = max(shown, i + 1)
        playPitch(i)
    }

    func setFilter(_ f: ReplayFilter) {
        filter = f
        showAll()
    }

    /// Indices whose markers are on screen now.
    func visibleMarkers() -> [Int] {
        let flying = flight?.index
        return (0..<min(shown, pitches.count)).filter { filter.passes(pitches[$0]) && $0 != flying }
    }

    /// A tap in image coordinates: replay the nearest marker within reach.
    func tap(imageX: Double, imageY: Double, batterOnRight: Bool) {
        var best: Int? = nil
        var bestDistance = ReplayMarkers.tapRadius
        for i in visibleMarkers() {
            let m = ReplayMarkers.position(of: i, in: pitches, batterOnRight: batterOnRight)
            let d = hypot(m.x - imageX, m.y - imageY)
            if d < bestDistance { bestDistance = d; best = i }
        }
        if let best {
            stop()
            playPitch(best)
        }
    }
}

// MARK: - Screen

struct PitchReplayView: View {
    let title: String
    let atBat: ReplayAtBat?
    /// The pitch to play first; nil replays the whole at-bat.
    var startPitchId: String? = nil
    /// Each pitch's field play (ball in play, runners), by pitch id - the
    /// coach's cards (2026-12-01, user: one Replay plays both). When a
    /// pitch with one finishes, its play runs under the pitch.
    var fieldPlays: [String: PlayAnimationPlan] = [:]
    @StateObject private var player = PitchReplayPlayer()
    @State private var fieldPitchId: String? = nil
    @State private var fieldToken = UUID()
    /// The feed doesn't say which sport; each viewer picks once and it's
    /// remembered on this phone. Softball first - the pitch types are
    /// fastpitch.
    @AppStorage("pitchReplaySport") private var sportRaw: String = ReplaySport.softball.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sport: ReplaySport { ReplaySport(rawValue: sportRaw) ?? .softball }

    /// The batter's side for the background: the pitch in view, else the
    /// at-bat's latest pitch.
    private var batterOnRight: Bool {
        let p = player.pitches
        if let i = player.flight?.index ?? player.selected, p.indices.contains(i) { return p[i].batterOnRight }
        return p.last?.batterOnRight ?? true
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                replayCanvas
                fieldPlaySection
                Text(player.status)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
                    .accessibilityAddTraits(.updatesFrequently)
                controls
                filterChips
                if let atBat {
                    Text(atBat.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                pitchList
                Picker("Sport", selection: $sportRaw) {
                    ForEach(ReplaySport.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("replay.sport")
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 24)
        }
        .background(Color(.systemBackground))
        .onAppear {
            player.reduceMotion = reduceMotion
            player.load(atBat?.pitches ?? [])
            // Let the sheet finish sliding up first (user, 2026-11-28: the
            // pitch was nearly over by the time the sheet was full size).
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(PitchReplayTiming.sheetSettle * 1_000_000_000))
                guard player.flight == nil, player.selected == nil else { return } // the viewer already tapped
                if let startPitchId, let i = player.pitches.firstIndex(where: { $0.id == startPitchId }) {
                    player.replay(i)
                } else if !player.pitches.isEmpty {
                    player.replayAll()
                }
            }
        }
        .onChange(of: reduceMotion) { _, v in player.reduceMotion = v }
        // A pitch finished (lastDone set): its field play, when it has one.
        .onChange(of: player.lastDone) { _, done in
            guard done != nil, let i = player.selected, player.pitches.indices.contains(i) else { return }
            let id = player.pitches[i].id
            if fieldPlays[id] != nil {
                fieldPitchId = id
                fieldToken = UUID()
            }
        }
        .onDisappear { player.stop() }
    }

    /// The play on the field after a pitch that had one, with its own
    /// replay.
    @ViewBuilder
    private var fieldPlaySection: some View {
        if let id = fieldPitchId, let plan = fieldPlays[id] {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("The play").font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        fieldToken = UUID()
                    } label: {
                        Label("Replay play", systemImage: "arrow.counterclockwise")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.pitchMarkActiveGray)
                    .accessibilityIdentifier("replay.fieldReplay")
                }
                PlayAnimationView(plan: plan)
                    .id(fieldToken)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityIdentifier("replay.fieldPlay")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Pitch Replay").font(.title3.bold())
            if !title.isEmpty {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.trailing, 48) // the sheet's ✕
    }

    private var replayCanvas: some View {
        TimelineView(.animation(paused: player.flight == nil)) { timeline in
            Canvas { context, size in
                PitchReplayRenderer.draw(
                    in: context, size: size,
                    snapshot: .init(
                        pitches: player.pitches,
                        markers: player.visibleMarkers(),
                        selected: player.selected,
                        flight: player.flight.flatMap { f in
                            player.timeline(at: timeline.date).map { (player.pitches[f.index], $0) }
                        },
                        lastDone: player.flight == nil ? player.lastDone : nil,
                        batterOnRight: batterOnRight,
                        sport: sport
                    )
                )
            }
        }
        .aspectRatio(PitchReplayFrame.canvasWidth / PitchReplayFrame.canvasHeight, contentMode: .fit)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.black.opacity(0.12), lineWidth: 1))
        .overlay {
            GeometryReader { geo in
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { value in
                        let scale = geo.size.width / PitchReplayFrame.canvasWidth
                        player.tap(imageX: value.location.x / scale - PitchReplayFrame.imageOffsetX,
                                   imageY: value.location.y / scale - PitchReplayFrame.imageOffsetY,
                                   batterOnRight: batterOnRight)
                    })
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Pitch location replay")
        .accessibilityValue(player.status)
        .accessibilityIdentifier("replay.canvas")
    }

    private var controls: some View {
        HStack(spacing: 6) {
            controlButton("Replay", systemImage: "play.fill", id: "replay.play") { player.replayAll() }
            controlButton("Step", systemImage: "backward.frame.fill", id: "replay.prev", label: "Previous pitch") { player.step(-1) }
            controlButton("Step", systemImage: "forward.frame.fill", id: "replay.next", label: "Next pitch", trailingIcon: true) { player.step(1) }
            controlButton("Show All", systemImage: nil, id: "replay.all") { player.showAll() }
        }
        .disabled(player.pitches.isEmpty)
    }

    private func controlButton(_ title: String, systemImage: String?, id: String, label: String? = nil,
                               trailingIcon: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage, !trailingIcon { Image(systemName: systemImage).font(.caption) }
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
                if let systemImage, trailingIcon { Image(systemName: systemImage).font(.caption) }
            }
            .font(.callout.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(.secondarySystemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.black.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title)
        .accessibilityIdentifier(id)
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ReplayFilter.allCases) { f in
                    chip(f.label, selected: player.filter == f) { player.setFilter(f) }
                        .accessibilityIdentifier("replay.filter.\(f.rawValue)")
                }
            }
        }
    }

    private func chip(_ title: String, detail: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).fontWeight(.semibold)
                if let detail { Text("· \(detail)").foregroundStyle(selected ? .white.opacity(0.85) : .secondary) }
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(Capsule().fill(selected ? Color.pitchMarkActiveGray : Color(.secondarySystemBackground)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var pitchList: some View {
        VStack(spacing: 6) {
            ForEach(Array(player.pitches.enumerated()), id: \.element.id) { i, p in
                let passes = player.filter.passes(p)
                Button { player.replay(i) } label: {
                    HStack(spacing: 10) {
                        Text("\(i + 1)")
                            .font(.subheadline.bold())
                            .foregroundStyle(.black)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.white))
                            .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.resultText).font(.subheadline.weight(.semibold))
                            Text(p.location.name)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(p.countBefore.displayText).font(.subheadline.monospacedDigit())
                            Text("before").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(.secondarySystemBackground)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(player.selected == i ? Color.pitchMarkActiveGray : Color.clear, lineWidth: 2)
                    )
                    .opacity(passes ? 1 : 0.35)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pitch \(i + 1), \(p.resultText), \(p.location.name), count before \(p.countBefore.displayText)")
                .accessibilityIdentifier("replay.row.\(i + 1)")
            }
        }
    }
}

// MARK: - One pitch inline (feed card)

/// One pitch played once inside a feed card, the way the play animation
/// plays a batted ball (user, 2026-11-28). Holds on the location's ring
/// for a moment, then `onDone`. Reduce Motion skips it.
struct FeedPitchAnimationView: View {
    let pitch: ReplayPitch
    let onDone: () -> Void

    @AppStorage("pitchReplaySport") private var sportRaw: String = ReplaySport.softball.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date? = nil

    private var sport: ReplaySport { ReplaySport(rawValue: sportRaw) ?? .softball }

    var body: some View {
        TimelineView(.animation(paused: start == nil)) { timeline in
            Canvas { context, size in
                let t = start.map { PitchReplayTiming.timeline(realSeconds: max(0, timeline.date.timeIntervalSince($0))) } ?? 0
                let done = t >= PitchReplayTiming.end
                PitchReplayRenderer.draw(in: context, size: size, snapshot: .init(
                    pitches: [pitch], markers: [], selected: nil,
                    flight: done ? nil : (pitch, t),
                    lastDone: done ? pitch.location : nil,
                    batterOnRight: pitch.batterOnRight, sport: sport))
            }
        }
        .aspectRatio(PitchReplayFrame.canvasWidth / PitchReplayFrame.canvasHeight, contentMode: .fit)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel("Pitch: \(pitch.location.name), \(pitch.resultText)")
        .accessibilityIdentifier("feed.pitchAnimation")
        .onAppear {
            guard start == nil else { return }
            if reduceMotion { onDone(); return }
            // The grid shows at once; the pitch leaves the hand once the
            // row has finished opening (before that t stays 0 - nothing moves).
            start = Date().addingTimeInterval(PitchReplayTiming.inlineSettle)
            Task { @MainActor in
                let seconds = PitchReplayTiming.inlineSettle
                    + PitchReplayTiming.realSeconds(PitchReplayTiming.end) + PitchReplayTiming.inlineHold
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                onDone()
            }
        }
    }
}

// MARK: - Drawing

enum PitchReplayRenderer {
    struct Snapshot {
        var pitches: [ReplayPitch]
        var markers: [Int]
        var selected: Int?
        /// The pitch in the air and the timeline ms into it.
        var flight: (ReplayPitch, Double)?
        var lastDone: ReplayLocation?
        var batterOnRight: Bool
        var sport: ReplaySport
    }

    static let gridImage = Image("PitchReplayGrid")

    static func draw(in context: GraphicsContext, size: CGSize, snapshot s: Snapshot) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
        var c = context
        let scale = size.width / PitchReplayFrame.canvasWidth
        c.scaleBy(x: scale, y: scale)
        c.translateBy(x: PitchReplayFrame.imageOffsetX, y: PitchReplayFrame.imageOffsetY)

        drawField(c, batterOnRight: s.batterOnRight)
        if let loc = s.lastDone {
            c.withCGContext { cg in ring(cg, loc, batterOnRight: s.batterOnRight) }
        }
        for i in s.markers { drawMarker(c, i, s) }

        guard let (pitch, t) = s.flight else { return }
        // The pitch in the air is drawn on its own batter's side.
        let right = pitch.batterOnRight
        c.withCGContext { cg in
            glow(cg, pitch.location, PitchReplayTiming.glowStrength(at: t), batterOnRight: right)
            drawTrail(cg, pitch, t, batterOnRight: right)
            let pose = PitchReplayMotion.batPose(pitch.result, pitch.location, t)
            let alpha = PitchReplayMotion.batAlpha(pitch.result, t)
            let ball = PitchReplayMotion.ballState(pitch.result, pitch.location, t, sport: s.sport)
            if t > PitchReplayMotion.T && (pitch.result == .foul || pitch.result == .foulBunt) {
                drawBall(cg, ball, s.sport, batterOnRight: right)
                drawBat(cg, pose, alpha, s.sport, batterOnRight: right)
            } else {
                drawBat(cg, pose, alpha, s.sport, batterOnRight: right)
                drawBall(cg, ball, s.sport, batterOnRight: right)
            }
        }
    }

    // MARK: Field

    static func drawField(_ c: GraphicsContext, batterOnRight: Bool) {
        let image = c.resolve(gridImage)
        let rect = CGRect(x: 0, y: 0, width: ReplayLocation.imageWidth, height: ReplayLocation.imageHeight)
        if batterOnRight {
            c.draw(image, in: rect) // exactly as supplied
            return
        }
        // Left-handed batter: the image mirrored, then every circle drawn
        // again from the original at its mirrored spot, so no lettering is
        // ever reversed.
        var mirrored = c
        mirrored.translateBy(x: ReplayLocation.imageWidth, y: 0)
        mirrored.scaleBy(x: -1, y: 1)
        mirrored.draw(image, in: rect)
        for loc in ReplayLocation.all {
            let x = loc.screenX(batterOnRight: false), r = loc.radius + 1
            var crop = c
            crop.clip(to: Path(ellipseIn: CGRect(x: x - r, y: loc.imageY - r, width: r * 2, height: r * 2)))
            crop.draw(image, in: rect.offsetBy(dx: x - loc.imageX, dy: 0))
        }
    }

    static func drawMarker(_ c: GraphicsContext, _ i: Int, _ s: Snapshot) {
        let m = ReplayMarkers.position(of: i, in: s.pitches, batterOnRight: s.batterOnRight)
        let r = ReplayMarkers.radius
        let circle = Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2))
        c.fill(circle, with: .color(.white))
        let isSelected = i == s.selected
        c.stroke(circle, with: .color(isSelected ? Color(hex: 0x0A6CFF) : Color(hex: 0x07121B)), lineWidth: isSelected ? 11 : 5)
        c.draw(Text("\(i + 1)").font(.system(size: 38, weight: .bold)).foregroundColor(.black),
               at: CGPoint(x: m.x, y: m.y + 2), anchor: .center)
    }

    static func ring(_ cg: CGContext, _ loc: ReplayLocation, batterOnRight: Bool) {
        let x = loc.screenX(batterOnRight: batterOnRight), r = loc.radius + 13
        cg.setStrokeColor(rgba(0xC3, 0xC7, 0xCD, 1))
        cg.setLineWidth(14)
        cg.strokeEllipse(in: CGRect(x: x - r, y: loc.imageY - r, width: r * 2, height: r * 2))
    }

    static func glow(_ cg: CGContext, _ loc: ReplayLocation, _ strength: Double, batterOnRight: Bool) {
        guard strength > 0 else { return }
        let x = loc.screenX(batterOnRight: batterOnRight), y = loc.imageY, r = loc.radius
        let center = CGPoint(x: x, y: y)
        cg.saveGState()
        cg.setAlpha(strength)
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: x - r * 1.75, y: y - r * 1.75, width: r * 3.5, height: r * 3.5))
        path.addEllipse(in: CGRect(x: x - r * 0.8, y: y - r * 0.8, width: r * 1.6, height: r * 1.6))
        cg.addPath(path)
        cg.clip(using: .evenOdd)
        let g = gradient([(0, rgba(175, 180, 188, 0)), (0.16, rgba(175, 180, 188, 0.95)),
                          (0.38, rgba(188, 193, 200, 0.7)), (1, rgba(205, 209, 215, 0))])
        cg.drawRadialGradient(g, startCenter: center, startRadius: r * 0.8, endCenter: center, endRadius: r * 1.75, options: [])
        cg.restoreGState()
    }

    // MARK: Ball

    struct BallColors { let base: CGColor, shade: CGColor, stitch: CGColor, seam: CGColor }
    static func colors(_ sport: ReplaySport) -> BallColors {
        switch sport {
        case .baseball:
            return .init(base: hex(0xFBF8EF), shade: hex(0xB9B2A2), stitch: hex(0xC4262E), seam: rgba(120, 105, 85, 0.55))
        case .softball:
            return .init(base: hex(0xE4F53A), shade: hex(0x93A50C), stitch: hex(0xD3202A), seam: rgba(95, 105, 10, 0.55))
        }
    }

    static func drawBall(_ cg: CGContext, _ b: BallState, _ sport: ReplaySport, batterOnRight: Bool) {
        guard b.alpha > 0 else { return }
        let K = colors(sport)
        let pos = PitchReplayMotion.ballScreen(b, batterOnRight: batterOnRight)
        let X = pos.x, Y = pos.y, R = b.radius
        let disc = CGRect(x: X - R, y: Y - R, width: R * 2, height: R * 2)
        cg.saveGState()
        cg.setAlpha(b.alpha)
        cg.beginTransparencyLayer(auxiliaryInfo: nil)

        cg.saveGState()
        cg.addEllipse(in: disc)
        cg.clip()
        let body = gradient([(0, hex(0xFFFEF9)), (0.22, K.base), (0.72, K.base), (1, K.shade)])
        cg.drawRadialGradient(body, startCenter: CGPoint(x: X - R * 0.35, y: Y - R * 0.4), startRadius: R * 0.08,
                              endCenter: CGPoint(x: X, y: Y), endRadius: R * 1.08,
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        cg.setLineCap(.round)
        let pts = ReplaySeam.points.map { ReplaySeam.turn($0, b.spin) }
        cg.setStrokeColor(K.seam)
        cg.setLineWidth(max(1, R * 0.035))
        for i in 1..<pts.count where pts[i].2 >= 0 {
            cg.move(to: CGPoint(x: X + pts[i - 1].0 * R, y: Y + pts[i - 1].1 * R))
            cg.addLine(to: CGPoint(x: X + pts[i].0 * R, y: Y + pts[i].1 * R))
        }
        cg.strokePath()
        cg.setStrokeColor(K.stitch)
        cg.setLineWidth(max(1.2, R * 0.058))
        var i = 2
        while i < pts.count - 1 {
            let p = pts[i]
            if p.2 >= 0.05 {
                let dx = pts[i + 1].0 - pts[i - 1].0, dy = pts[i + 1].1 - pts[i - 1].1
                let n = hypot(dx, dy) == 0 ? 1 : hypot(dx, dy)
                let tx = dx / n, ty = dy / n
                for side in [-1.0, 1.0] { // each stitch is half of a V straddling the seam
                    cg.move(to: CGPoint(x: X + (p.0 + tx * 0.035) * R, y: Y + (p.1 + ty * 0.035) * R))
                    cg.addLine(to: CGPoint(x: X + (p.0 - ty * side * 0.13 - tx * 0.045) * R,
                                           y: Y + (p.1 + tx * side * 0.13 - ty * 0.045) * R))
                }
            }
            i += 4
        }
        cg.strokePath()
        cg.restoreGState()

        cg.setStrokeColor(rgba(40, 40, 30, 0.75))
        cg.setLineWidth(max(1.5, R * 0.035))
        cg.strokeEllipse(in: disc)
        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    // MARK: Bat

    static func drawBat(_ cg: CGContext, _ p: BatPose, _ alpha: Double, _ sport: ReplaySport, batterOnRight: Bool) {
        guard alpha > 0 else { return }
        let proj = { (s: Double) in PitchReplayMotion.project(p, s, batterOnRight: batterOnRight) }
        let width = { (s: Double) in PitchReplayMotion.widthAt(s, sport: sport) }
        // Only the swinging part reads; the handle end is never drawn.
        let line: [(x: Double, y: Double, r: Double)] = (0...220).compactMap { i in
            let s = Double(i) / 220
            guard s >= 0.34 else { return nil }
            let q = proj(s)
            return (q.x, q.y, width(s) * q.k)
        }
        guard let from = line.first, let tip = line.last else { return }
        let dir = atan2(tip.y - from.y, tip.x - from.x)
        var nx = -sin(dir), ny = cos(dir)
        if ny > 0 { nx = -nx; ny = -ny } // normal pointing to the lit side

        let outline = CGMutablePath()
        for (i, q) in line.enumerated() {
            let pt = CGPoint(x: q.x + nx * q.r, y: q.y + ny * q.r)
            if i == 0 { outline.move(to: pt) } else { outline.addLine(to: pt) }
        }
        // Nearly flat end with softened corners.
        let bx = cos(dir) * tip.r * 0.2, by = sin(dir) * tip.r * 0.2
        outline.addCurve(to: CGPoint(x: tip.x - nx * tip.r, y: tip.y - ny * tip.r),
                         control1: CGPoint(x: tip.x + nx * tip.r + bx, y: tip.y + ny * tip.r + by),
                         control2: CGPoint(x: tip.x - nx * tip.r + bx, y: tip.y - ny * tip.r + by))
        for q in line.reversed() { outline.addLine(to: CGPoint(x: q.x - nx * q.r, y: q.y - ny * q.r)) }
        outline.closeSubpath()

        cg.saveGState()
        cg.setAlpha(alpha)
        cg.beginTransparencyLayer(auxiliaryInfo: nil)

        // One graphite finish; all the form comes from light and shadow.
        let m = proj(PitchReplayScale.sweetSpot), w = width(PitchReplayScale.sweetSpot) * m.k
        let metal = gradient([(0, hex(0x15171A)), (0.07, hex(0x34383E)), (0.19, hex(0x5B616A)), (0.27, hex(0xA9B0BA)),
                              (0.31, hex(0x69707A)), (0.46, hex(0x3A3F46)), (0.7, hex(0x23262B)), (0.88, hex(0x0F1114)),
                              (0.96, hex(0x2B2F35)), (1, hex(0x1B1E22))])
        cg.saveGState()
        cg.addPath(outline)
        cg.clip()
        cg.drawLinearGradient(metal, start: CGPoint(x: m.x + nx * w, y: m.y + ny * w), end: CGPoint(x: m.x - nx * w, y: m.y - ny * w),
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        // End cap: one fine seam, same colour.
        let cap = proj(0.978), h = width(0.978) * cap.k * 1.15, bow = h * 0.16
        cg.move(to: CGPoint(x: cap.x + nx * h, y: cap.y + ny * h))
        cg.addQuadCurve(to: CGPoint(x: cap.x - nx * h, y: cap.y - ny * h),
                        control: CGPoint(x: cap.x + cos(dir) * bow, y: cap.y + sin(dir) * bow))
        cg.setLineWidth(3)
        cg.setStrokeColor(rgba(0, 0, 0, 0.55))
        cg.strokePath()
        // Thin soft glint along the barrel.
        let g0 = proj(0.62), g1 = proj(0.955), off = w * 0.5
        cg.saveGState()
        cg.move(to: CGPoint(x: g0.x + nx * off * 0.8, y: g0.y + ny * off * 0.8))
        cg.addLine(to: CGPoint(x: g1.x + nx * off, y: g1.y + ny * off))
        cg.setLineCap(.round)
        cg.setLineWidth(max(2, off * 0.13))
        cg.replacePathWithStrokedPath()
        cg.clip()
        cg.drawLinearGradient(gradient([(0, rgba(255, 255, 255, 0)), (0.45, rgba(255, 255, 255, 0.65)), (1, rgba(255, 255, 255, 0))]),
                              start: CGPoint(x: g0.x, y: g0.y), end: CGPoint(x: g1.x, y: g1.y), options: [])
        cg.restoreGState()
        cg.restoreGState()

        cg.addPath(outline)
        cg.setStrokeColor(hex(0x0B0C0E))
        cg.setLineWidth(2)
        cg.setLineJoin(.round)
        cg.strokePath()

        // Fade toward the hands.
        let a = proj(0.38), b = proj(0.62)
        cg.setBlendMode(.destinationIn)
        cg.drawLinearGradient(gradient([(0, rgba(0, 0, 0, 0)), (1, rgba(0, 0, 0, 1))]),
                              start: CGPoint(x: a.x, y: a.y), end: CGPoint(x: b.x, y: b.y),
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        cg.setBlendMode(.normal)

        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    /// Soft blur behind the barrel shows the path of the swing.
    static func drawTrail(_ cg: CGContext, _ pitch: ReplayPitch, _ t: Double, batterOnRight: Bool) {
        guard PitchReplayMotion.showsTrail(pitch.result, t) else { return }
        for i in stride(from: 14, through: 1, by: -1) {
            let t0 = t - Double(i) * 8
            let a = PitchReplayMotion.batPose(pitch.result, pitch.location, t0)
            let b = PitchReplayMotion.batPose(pitch.result, pitch.location, t0 + 8)
            let q = [PitchReplayMotion.project(a, 0.55, batterOnRight: batterOnRight),
                     PitchReplayMotion.project(a, 1, batterOnRight: batterOnRight),
                     PitchReplayMotion.project(b, 1, batterOnRight: batterOnRight),
                     PitchReplayMotion.project(b, 0.55, batterOnRight: batterOnRight)]
            cg.move(to: CGPoint(x: q[0].x, y: q[0].y))
            for v in q.dropFirst() { cg.addLine(to: CGPoint(x: v.x, y: v.y)) }
            cg.closePath()
            cg.setFillColor(rgba(55, 60, 68, 0.34 * (1 - Double(i) / 15)))
            cg.fillPath()
        }
    }

    // MARK: Colour helpers

    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static func rgba(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> CGColor {
        CGColor(colorSpace: space, components: [r / 255, g / 255, b / 255, a])!
    }
    static func hex(_ v: UInt32) -> CGColor {
        rgba(Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF), 1)
    }
    static func gradient(_ stops: [(Double, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })!
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

// MARK: - UI test harness

/// `-UITestPitchReplay`: a follower's feed with sample at-bats, in memory.
/// Add `-UITestPitchReplayLefty` for a left-handed batter, or
/// `-UITestPitchReplayFrames` for still frames of every result at
/// contact and after (screenshots; the live motion is too quick to catch).
struct PitchReplayUITestHarness: View {
    private static let args = ProcessInfo.processInfo.arguments
    private static let hand = args.contains("-UITestPitchReplayLefty") ? "L" : "R"

    private static func e(_ id: String, _ ab: String, _ seconds: Double, _ zone: String, _ result: ReplayResult,
                          kind: String, text: String, balls: Int, strikes: Int) -> GameFeedEvent {
        GameFeedEvent(id: id, at: Date(timeIntervalSince1970: 1_800_000_000 + seconds), inning: 2, half: "top",
                      batter: "Juju", jersey: "12", kind: kind, text: text, runs: 0,
                      batting: "Hawks", ourScore: 1, theirScore: 0, outs: 1,
                      zone: zone, hand: hand, replayResult: result.rawValue,
                      balls: balls, strikes: strikes, atBat: ab)
    }

    static let events: [GameFeedEvent] = [
        e("p1", "ab1", 1, "bdo", .ball, kind: "ball", text: "Ball 1-0", balls: 0, strikes: 0),
        e("p2", "ab1", 2, "suo", .calledStrike, kind: "strike", text: "Strike – Looking 1-1", balls: 1, strikes: 0),
        e("p3", "ab1", 3, "si", .foul, kind: "foul", text: "Foul 1-2", balls: 1, strikes: 1),
        e("p4", "ab1", 4, "bu", .ball, kind: "ball", text: "Ball 2-2", balls: 1, strikes: 2),
        e("p5", "ab1", 5, "sd", .foul, kind: "foul", text: "Foul 2-2", balls: 2, strikes: 2),
        e("p6", "ab1", 6, "bdo", .swingMiss, kind: "strikeout", text: "Strikeout – Swinging", balls: 2, strikes: 2),
        e("q1", "ab2", 20, "sm", .foulBunt, kind: "foul", text: "Foul 0-1", balls: 0, strikes: 0),
        e("q2", "ab2", 21, "sdi", .bunt, kind: "out", text: "Out", balls: 0, strikes: 1),
        e("r1", "ab3", 40, "sui", .swingMiss, kind: "strike", text: "Strike – Swinging 0-1", balls: 0, strikes: 0),
        e("r2", "ab3", 41, "so", .inPlay, kind: "hit", text: "1B", balls: 0, strikes: 1),
    ]

    @State private var request: PitchReplayRequest? = nil

    var body: some View {
        if Self.args.contains("-UITestPitchReplayFrames") {
            PitchReplayFramesView(batterOnRight: Self.hand == "R")
        } else {
            NavigationStack {
                List(Self.events.reversed()) { event in
                    FeedPlayRow(event: event, autoPlay: event.id == "r2" || event.id == "p6", onPitchReplay: {
                        if let ab = PitchReplayRules.atBat(containing: event.id, in: Self.events) {
                            request = PitchReplayRequest(title: "\(event.batterLabel) · Inn. 2", atBat: ab, pitchId: event.id)
                        }
                    }, feedTitle: nil, ourName: "Reds", theirName: "Hawks")
                }
                .navigationTitle("Pitch Replay")
            }
            .onAppear {
                // -UITestPitchReplayOpen: straight into the first at-bat.
                if Self.args.contains("-UITestPitchReplayOpen"), request == nil,
                   let ab = PitchReplayRules.atBat(containing: "p1", in: Self.events) {
                    request = PitchReplayRequest(title: "Juju #12 · Inn. 2", atBat: ab, pitchId: nil)
                }
            }
            .appSheet(item: $request) { r in
                PitchReplayView(title: r.title, atBat: r.atBat, startPitchId: r.pitchId)
            }
        }
    }
}

/// Still frames: each result at a location, just before contact, at
/// contact and after.
private struct PitchReplayFramesView: View {
    let batterOnRight: Bool
    private let cases: [(ReplayResult, String)] = [
        (.swingMiss, "su"), (.swingMiss, "sd"), (.foul, "si"), (.inPlay, "so"),
        (.bunt, "sm"), (.foulBunt, "sdi"), (.calledStrike, "sui"), (.ball, "bdo"),
    ]
    private let times: [Double] = [PitchReplayTiming.contact - 60, PitchReplayTiming.contact, PitchReplayTiming.contact + 250]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(cases.enumerated()), id: \.offset) { _, c in
                    Text("\(c.0.label) · \(c.1)").font(.caption.bold())
                    HStack(spacing: 4) {
                        ForEach(times, id: \.self) { t in
                            Canvas { context, size in
                                let loc = ReplayLocation.with(id: c.1)!
                                let p = ReplayPitch(id: "x", location: loc, result: c.0, resultText: c.0.label, batterOnRight: batterOnRight)
                                PitchReplayRenderer.draw(in: context, size: size, snapshot: .init(
                                    pitches: [p], markers: [], selected: nil, flight: (p, t), lastDone: nil,
                                    batterOnRight: batterOnRight, sport: .softball))
                            }
                            .aspectRatio(PitchReplayFrame.canvasWidth / PitchReplayFrame.canvasHeight, contentMode: .fit)
                            .border(Color.gray.opacity(0.3))
                        }
                    }
                }
            }
            .padding(8)
        }
    }
}
