//
//  ZoneFooter.swift
//  PitchMark
//
//  Under the zone card (2026-12-09, user): the current pitcher's last 10
//  pitches as strikes / balls, their last five as small zones with the time
//  each was thrown, and at the bottom a game clock that counts down plus a
//  tiny balls / strikes / outs line. Small top-level views - the tracker's
//  own type is at the stack limit (CLAUDE.md).
//

import SwiftUI

// MARK: - Recent pitches (rules)

enum RecentPitches {
    /// This pitcher's pitches in this game, oldest first.
    static func forPitcher(_ events: [PitchEvent], pitcherId: String?) -> [PitchEvent] {
        guard let pitcherId, !pitcherId.isEmpty else { return [] }
        return events.filter { $0.pitcherId == pitcherId }.sorted { $0.timestamp < $1.timestamp }
    }

    struct Tally: Equatable {
        var count: Int
        var strikes: Int
        var balls: Int
    }

    /// The last `last` pitches as strikes and balls - the app's own rule
    /// (`inferredPitchResultType`: a hit batter is a ball).
    static func tally(_ pitches: [PitchEvent], last: Int = 10) -> Tally {
        let recent = pitches.suffix(last)
        var tally = Tally(count: recent.count, strikes: 0, balls: 0)
        for event in recent {
            switch inferredPitchResultType(for: event) {
            case .strike?: tally.strikes += 1
            case .ball?: tally.balls += 1
            case nil: break
            }
        }
        return tally
    }

    /// The last five, oldest first (the newest is on the right).
    static func lastFive(_ pitches: [PitchEvent]) -> [PitchEvent] {
        Array(pitches.suffix(5))
    }

    /// Where a pitch sits on the small zone: a cell of a 5 x 5 grid, the
    /// strike box the middle 3 x 3. Drawn as the game screen draws a
    /// righty's zone ("Out" left); a lefty's In / Out are swapped onto it,
    /// so each pitch lands where it was tapped (the heat map's rule).
    struct Cell: Equatable {
        var col: Int
        var row: Int
        var isStrikeSpot: Bool { (1...3).contains(col) && (1...3).contains(row) }
    }

    static func cell(location: String, batterSide: BatterSide) -> Cell? {
        let shown = StrikeZoneHeatmapView.displayLocation(location, batterSide: batterSide)
        let trimmed = shown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let isBall = trimmed.hasPrefix("Ball")
        var rest = trimmed
        for prefix in ["Strike ", "Ball "] where rest.hasPrefix(prefix) { rest = String(rest.dropFirst(prefix.count)) }
        let tokens = Set(rest.lowercased()
            .replacingOccurrences(of: "&", with: " ")
            .split(separator: " ").map(String.init))
        let up = tokens.contains("up") || tokens.contains("high")
        let down = tokens.contains("↓") || tokens.contains("down") || tokens.contains("low")
        let out = tokens.contains("out")
        let inside = tokens.contains("in")
        if isBall {
            let col = out ? 0 : (inside ? 4 : 2)
            let row = up ? 0 : (down ? 4 : 2)
            return col == 2 && row == 2 ? nil : Cell(col: col, row: row)
        }
        let col = out ? 1 : (inside ? 3 : 2)
        let row = up ? 1 : (down ? 3 : 2)
        return Cell(col: col, row: row)
    }

    /// One short word for what the pitch was, under its time (2026-12-09):
    /// the replay's reading of the result (`ReplayPitch.result`), with
    /// the ball in play split into Hit / Out / Error and HBP / Walk / K
    /// named.
    static func resultText(_ event: PitchEvent) -> String {
        let outcome = (event.outcome ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if outcome == "hbp" { return "HBP" }
        if outcome == "walk" || outcome == "bb" { return "Walk" }
        if outcome == "k" { return "K" }
        if outcome == "ꓘ" { return "ꓘ" }
        switch ReplayPitch.result(for: event) {
        case .ball: return "Ball"
        case .calledStrike: return "Looking"
        case .swingMiss: return "Swinging"
        case .foul, .foulBunt: return "Foul"
        case .bunt, .inPlay:
            if ["1b", "2b", "3b", "hr", "hit"].contains(outcome) || AtBatCountRules.hasHitTag(event.descriptor) {
                return outcome == "hit" || outcome.isEmpty ? "Hit" : outcome.uppercased()
            }
            if outcome == "e" || outcome == "roe" || event.errorOnPlay { return "Error" }
            if outcome == "fc" { return "FC" }
            if outcome == "out" { return "Out" }
            return "In play"
        }
    }

    /// "3:06" - the clock time, no seconds, no a.m. / p.m.
    static func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "h:mm"
        return f.string(from: date)
    }
}

// MARK: - Recent pitches (view)

struct RecentPitchesStrip: View {
    /// This pitcher's pitches in this game, oldest first.
    let pitches: [PitchEvent]

    var body: some View {
        let tally = RecentPitches.tally(pitches)
        let five = RecentPitches.lastFive(pitches)
        VStack(spacing: 4) {
            Text(tally.count == 0
                 ? "No pitches yet"
                 : "Last \(tally.count): \(tally.strikes) strike\(tally.strikes == 1 ? "" : "s") · \(tally.balls) ball\(tally.balls == 1 ? "" : "s")")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityIdentifier("recent.tally")
            HStack(alignment: .top, spacing: 6) {
                ForEach(0..<5, id: \.self) { index in
                    let event = index < five.count ? five[index] : nil
                    VStack(spacing: 1) {
                        MiniZoneView(event: event, isNewest: event != nil && index == five.count - 1)
                            .accessibilityIdentifier("recent.zone.\(index)")
                            // A fixed size: sized to fit, they shrank when
                            // the clock took the room below.
                            .frame(width: 46, height: 62)
                        Text(event.map { RecentPitches.timeText($0.timestamp) } ?? " ")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(event.map(RecentPitches.resultText) ?? " ")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.primary.opacity(0.8))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .accessibilityIdentifier("recent.result.\(index)")
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("recent.pitch.\(index)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recent.strip")
    }
}

/// One pitch on a small zone: the strike box, the ball area around it, and
/// a dot in the pitch's color where it landed.
struct MiniZoneView: View {
    let event: PitchEvent?
    var isNewest = false

    var body: some View {
        let cell = event.flatMap { RecentPitches.cell(location: $0.location, batterSide: $0.batterSide) }
        Canvas { context, size in
            // Taller than wide, like the zone card (2026-12-09): the ball
            // area around faint red, the strike box faint green.
            let ux = size.width / 5, uy = size.height / 5
            let fade = event == nil ? 0.5 : 1.0
            context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4),
                         with: .color(Color.red.opacity(0.13 * fade)))
            let box = CGRect(x: ux, y: uy, width: ux * 3, height: uy * 3)
            context.fill(Path(box), with: .color(Color.green.opacity(0.2 * fade)))
            context.stroke(Path(box), with: .color(.primary.opacity(event == nil ? 0.15 : 0.55)), lineWidth: 1)
            for i in 1...2 {
                var lines = Path()
                lines.move(to: CGPoint(x: box.minX + ux * CGFloat(i), y: box.minY))
                lines.addLine(to: CGPoint(x: box.minX + ux * CGFloat(i), y: box.maxY))
                lines.move(to: CGPoint(x: box.minX, y: box.minY + uy * CGFloat(i)))
                lines.addLine(to: CGPoint(x: box.maxX, y: box.minY + uy * CGFloat(i)))
                context.stroke(lines, with: .color(.primary.opacity(0.12)), lineWidth: 0.5)
            }
            if let cell, let event {
                let center = CGPoint(x: (CGFloat(cell.col) + 0.5) * ux, y: (CGFloat(cell.row) + 0.5) * uy)
                let r = min(ux, uy) * 0.42
                let dot = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
                context.fill(dot, with: .color(colorForPitch(event.pitch)))
                context.stroke(dot, with: .color(.black.opacity(0.5)), lineWidth: 0.5)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(.systemBackground).opacity(event == nil ? 0.4 : 1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isNewest ? Color.primary.opacity(0.7) : Color.black.opacity(0.12), lineWidth: isNewest ? 1.5 : 0.5)
        )
        // Where the dot is, for UI tests: "ball zone 2,0" / "strike zone 2,2".
        .accessibilityElement()
        .accessibilityValue(cell.map { "\($0.isStrikeSpot ? "strike zone" : "ball zone") \($0.col),\($0.row)" } ?? "empty")
    }
}

// MARK: - Game clock (rules)

/// A game's time limit, counting down (2026-12-09, user). Teams often don't
/// know when the umpire started the clock and ask mid-game, so it's easy to
/// move: set when it started, nudge the time left, change the limit.
struct GameClock: Codable, Equatable {
    var limitSeconds: TimeInterval
    /// When time runs out, while running.
    var endsAt: Date? = nil
    /// The time left, while paused.
    var pausedRemaining: TimeInterval? = nil

    static let defaultLimitSeconds: TimeInterval = 90 * 60

    var isStarted: Bool { endsAt != nil || pausedRemaining != nil }
    var isRunning: Bool { endsAt != nil }

    func remaining(at now: Date) -> TimeInterval? {
        if let pausedRemaining { return pausedRemaining }
        if let endsAt { return endsAt.timeIntervalSince(now) }
        return nil
    }

    /// When it started, as the time left implies.
    func startedAt(now: Date) -> Date? {
        remaining(at: now).map { now.addingTimeInterval($0 - limitSeconds) }
    }

    mutating func start(now: Date) {
        endsAt = now.addingTimeInterval(pausedRemaining ?? limitSeconds)
        pausedRemaining = nil
    }

    mutating func pause(now: Date) {
        guard let left = remaining(at: now) else { return }
        pausedRemaining = left
        endsAt = nil
    }

    /// The umpire says it started at 7:12.
    mutating func setStarted(at start: Date, now: Date) {
        let left = start.addingTimeInterval(limitSeconds).timeIntervalSince(now)
        if isRunning || !isStarted {
            endsAt = now.addingTimeInterval(left)
            pausedRemaining = nil
        } else {
            pausedRemaining = left
        }
    }

    /// More or less time left (a negative number takes time away).
    mutating func adjust(by seconds: TimeInterval, now: Date) {
        if let pausedRemaining {
            self.pausedRemaining = pausedRemaining + seconds
        } else if let endsAt {
            self.endsAt = endsAt.addingTimeInterval(seconds)
        } else {
            limitSeconds = max(60, limitSeconds + seconds)
        }
    }

    /// A new limit keeps the start time.
    mutating func setLimit(_ seconds: TimeInterval, now: Date) {
        let change = seconds - limitSeconds
        limitSeconds = max(60, seconds)
        if isStarted { adjust(by: change, now: now) }
    }

    mutating func reset() {
        endsAt = nil
        pausedRemaining = nil
    }

    /// The editor's headline: "48:30 left", or "2:10 over" once time is up
    /// (2026-12-09, user).
    static func editorText(_ remaining: TimeInterval) -> String {
        remaining < 0 ? String(text(remaining).dropFirst()) + " over" : text(remaining) + " left"
    }

    /// A limit: "1:30", "45 min".
    static func limitText(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return minutes >= 60 ? String(format: "%d:%02d", minutes / 60, minutes % 60) : "\(minutes) min"
    }

    /// "1:12:05", "48:30", "0:09" - and "+2:10" once time is up.
    static func text(_ remaining: TimeInterval) -> String {
        let over = remaining < 0
        let total = Int(abs(remaining).rounded(over ? .up : .down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        let body = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
        return over ? "+" + body : body
    }
}

/// Each game's clock, on this phone only (user's call: no sync).
enum GameClockStore {
    private static func key(_ gameId: String) -> String { "gameClock.\(gameId)" }
    private static let limitKey = "gameClock.lastLimit"

    static func load(gameId: String) -> GameClock {
        if let data = UserDefaults.standard.data(forKey: key(gameId)),
           let clock = try? JSONDecoder().decode(GameClock.self, from: data) {
            return clock
        }
        let last = UserDefaults.standard.double(forKey: limitKey)
        return GameClock(limitSeconds: last > 0 ? last : GameClock.defaultLimitSeconds)
    }

    static func save(_ clock: GameClock, gameId: String) {
        if let data = try? JSONEncoder().encode(clock) {
            UserDefaults.standard.set(data, forKey: key(gameId))
        }
        UserDefaults.standard.set(clock.limitSeconds, forKey: limitKey)
    }
}

// MARK: - Clock + count line (view)

/// The count, in the empty space at the bottom of the zone card under the
/// lowest ball spots (2026-12-09, user). Takes no taps.
struct ZoneCountLine: View {
    let balls: Int
    let strikes: Int
    let outs: Int

    /// Each count as a big number with its full word in small text
    /// (2026-12-09, user).
    private func item(_ word: String, _ value: Int) -> Text {
        Text(word + " ").font(.caption.weight(.semibold))
            + Text("\(value)").font(.title3.weight(.heavy)).monospacedDigit()
    }

    var body: some View {
        (item("Balls", balls) + Text("   ") + item("Strikes", strikes) + Text("   ") + item("Outs", outs))
            .foregroundStyle(.primary.opacity(0.75))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color(.systemGray5)))
            .allowsHitTesting(false)
            .accessibilityIdentifier("zone.countLine")
    }
}

struct ZoneBottomBar: View {
    let gameId: String
    /// Batting and Spray on either side of the clock (BatterTools.swift).
    var onBatting: (() -> Void)? = nil
    var onSpray: (() -> Void)? = nil

    @State private var clock = GameClock(limitSeconds: GameClock.defaultLimitSeconds)
    @State private var showEditor = false

    var body: some View {
        HStack(spacing: 8) {
            if let onBatting {
                BatterToolButton(title: "Batting", systemImage: "figure.baseball",
                                 identifier: "batterTools.stats", action: onBatting)
            }
            Button { showEditor = true } label: {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let left = clock.remaining(at: timeline.date)
                    HStack(spacing: 4) {
                        Image(systemName: clock.isRunning ? "timer" : "pause.circle")
                        Text(left.map(GameClock.text) ?? "Clock")
                            .monospacedDigit()
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle((left ?? 1) < 5 * 60 && clock.isStarted ? Color.red : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(.systemBackground)))
                    .overlay(Capsule().stroke(Color.black.opacity(0.15), lineWidth: 0.5))
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("gameClock")
            .popover(isPresented: $showEditor) {
                GameClockEditor(clock: $clock)
                    .presentationCompactAdaptation(.popover)
            }
            if let onSpray {
                BatterToolButton(title: "Spray", systemImage: "circle.dotted.and.circle",
                                 identifier: "batterTools.spray", action: onSpray)
            }

        }
        .onAppear { clock = GameClockStore.load(gameId: gameId) }
        .onChange(of: gameId) { _, id in clock = GameClockStore.load(gameId: id) }
        .onChange(of: clock) { _, value in GameClockStore.save(value, gameId: gameId) }
    }
}

/// Tap the clock: start / pause, when it started, ± minutes, the limit.
struct GameClockEditor: View {
    @Binding var clock: GameClock
    @State private var startedAt = Date()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let now = timeline.date
            VStack(spacing: 12) {
                Text(clock.remaining(at: now).map(GameClock.editorText) ?? "Not started")
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .accessibilityIdentifier("gameClock.left")
                HStack(spacing: 6) {
                    ForEach([-5, -1, 1, 5], id: \.self) { minutes in
                        Button(minutes > 0 ? "+\(minutes)" : "\(minutes)") {
                            clock.adjust(by: TimeInterval(minutes * 60), now: Date())
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("gameClock.adjust.\(minutes)")
                    }
                }
                Text("minutes").font(.caption2).foregroundStyle(.secondary)
                DatePicker("Started at", selection: Binding(
                    get: { clock.startedAt(now: now) ?? startedAt },
                    set: { value in
                        startedAt = value
                        clock.setStarted(at: value, now: Date())
                    }
                ), displayedComponents: .hourAndMinute)
                .font(.subheadline)
                Stepper("Time limit \(GameClock.limitText(clock.limitSeconds))", onIncrement: {
                    clock.setLimit(clock.limitSeconds + 5 * 60, now: Date())
                }, onDecrement: {
                    clock.setLimit(clock.limitSeconds - 5 * 60, now: Date())
                })
                .font(.subheadline)
                HStack(spacing: 8) {
                    Button(clock.isRunning ? "Pause" : (clock.isStarted ? "Resume" : "Start Now")) {
                        if clock.isRunning { clock.pause(now: Date()) } else { clock.start(now: Date()) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.pitchMarkActiveGray)
                    .accessibilityIdentifier("gameClock.startPause")
                    Button("Reset", role: .destructive) { clock.reset() }
                        .buttonStyle(.bordered)
                        .disabled(!clock.isStarted)
                }
            }
            .padding(16)
            .frame(width: 290)
        }
    }
}
