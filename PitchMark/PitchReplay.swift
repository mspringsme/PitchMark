//
//  PitchReplay.swift
//  PitchMark
//
//  Pitch Replay (2026-11-27): an at-bat replayed on the coach's location
//  grid, pitcher's view. This file is the plain rules - which of the 17
//  circles a saved pitch went to, what its recorded result means for the
//  bat and ball, how a batter's pitches split into at-bats, the count
//  before each pitch, the filters and the summary. Geometry and motion
//  are PitchReplayMotion.swift; the screen is PitchReplayView.swift.
//
//  It's for game feed followers (2026-11-27, user's call): the scorer's
//  phone works out each pitch's replay facts (`FeedReplayFacts`) from the
//  game's pitches and writes them on the feed event; the follower's phone
//  rebuilds the at-bat from those events alone. Where the pitch WENT is
//  shared (user approved 2026-11-27) - never the call, codes, key or the
//  catcher's estimate.
//
//  PitchMark only.
//

import Foundation

// MARK: - Locations

/// One circle on the grid image (`PitchReplayGrid`, 1024 x 1536). The image
/// as drawn is a right-handed batter: "In" is on the right.
///
/// Centers and radii are measured on that image. `imageX` is the image's
/// own x - not the prototype's mirrored `LOC.x`.
struct ReplayLocation: Equatable, Hashable, Identifiable {
    enum Zone: String { case strike, ball }
    enum Vertical: Int { case up = 0, middle = 1, down = 2 }
    /// Across the plate from the batter's point of view. `outside` is away
    /// from the batter - never "out", which reads as a strikeout.
    enum Horizontal: Int { case inside = 0, middle = 1, outside = 2 }

    let id: String
    let zone: Zone
    let vertical: Vertical
    let horizontal: Horizontal
    let name: String
    let imageX: Double
    let imageY: Double
    let radius: Double

    static let imageWidth: Double = 1024
    static let imageHeight: Double = 1536

    /// Where the circle is on screen for this batter, in image coordinates.
    /// A left-handed batter stands on the other side, so the circle moves
    /// to its mirror spot (its lettering is never mirrored).
    func screenX(batterOnRight: Bool) -> Double {
        batterOnRight ? imageX : Self.imageWidth - imageX
    }

    /// x in the motion's own space, where the batter is on the left and
    /// "In" is on the left (PitchReplayMotion).
    var motionX: Double { Self.imageWidth - imageX }

    static let all: [ReplayLocation] = [
        .init(id: "buo", zone: .ball, vertical: .up, horizontal: .outside, name: "Ball up & outside", imageX: 208, imageY: 220, radius: 101),
        .init(id: "bu", zone: .ball, vertical: .up, horizontal: .middle, name: "Ball up", imageX: 511, imageY: 219, radius: 101),
        .init(id: "bui", zone: .ball, vertical: .up, horizontal: .inside, name: "Ball up & in", imageX: 815, imageY: 220, radius: 101),
        .init(id: "suo", zone: .strike, vertical: .up, horizontal: .outside, name: "Strike up & outside", imageX: 292, imageY: 500, radius: 101),
        .init(id: "su", zone: .strike, vertical: .up, horizontal: .middle, name: "Strike up", imageX: 512, imageY: 500, radius: 101),
        .init(id: "sui", zone: .strike, vertical: .up, horizontal: .inside, name: "Strike up & in", imageX: 731, imageY: 500, radius: 101),
        .init(id: "bo", zone: .ball, vertical: .middle, horizontal: .outside, name: "Ball outside", imageX: 99, imageY: 778, radius: 91),
        .init(id: "so", zone: .strike, vertical: .middle, horizontal: .outside, name: "Strike outside", imageX: 291, imageY: 785, radius: 98),
        .init(id: "sm", zone: .strike, vertical: .middle, horizontal: .middle, name: "Strike middle", imageX: 512, imageY: 784, radius: 98),
        .init(id: "si", zone: .strike, vertical: .middle, horizontal: .inside, name: "Strike in", imageX: 733, imageY: 782, radius: 98),
        .init(id: "bi", zone: .ball, vertical: .middle, horizontal: .inside, name: "Ball in", imageX: 925, imageY: 778, radius: 91),
        .init(id: "sdo", zone: .strike, vertical: .down, horizontal: .outside, name: "Strike down & outside", imageX: 290, imageY: 1066, radius: 101),
        .init(id: "sd", zone: .strike, vertical: .down, horizontal: .middle, name: "Strike down", imageX: 512, imageY: 1068, radius: 101),
        .init(id: "sdi", zone: .strike, vertical: .down, horizontal: .inside, name: "Strike down & in", imageX: 733, imageY: 1066, radius: 101),
        .init(id: "bdo", zone: .ball, vertical: .down, horizontal: .outside, name: "Ball down & outside", imageX: 208, imageY: 1352, radius: 101),
        .init(id: "bd", zone: .ball, vertical: .down, horizontal: .middle, name: "Ball down", imageX: 511, imageY: 1351, radius: 101),
        .init(id: "bdi", zone: .ball, vertical: .down, horizontal: .inside, name: "Ball down & in", imageX: 816, imageY: 1352, radius: 101),
    ]

    static func with(id: String) -> ReplayLocation? { all.first { $0.id == id } }

    static func at(_ zone: Zone, _ vertical: Vertical, _ horizontal: Horizontal) -> ReplayLocation? {
        all.first { $0.zone == zone && $0.vertical == vertical && $0.horizontal == horizontal }
    }

    /// The circle a saved pitch's `location` names. Saved labels are the
    /// batter-relative zone labels ("Strike Up & In", "Ball ↓ & Out");
    /// older pitches may carry "High"/"Low" or no Strike/Ball word, which
    /// the app has always read as the strike zone
    /// (`resultIsInsideStrikeZone`). Every label lands on a circle -
    /// `exact` is false when part of it had to be assumed.
    static func parse(_ label: String) -> (location: ReplayLocation, exact: Bool) {
        var text = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var zone: Zone = .strike
        var exact = true
        if text.hasPrefix("strike") {
            text = String(text.dropFirst("strike".count))
        } else if text.hasPrefix("ball") {
            zone = .ball
            text = String(text.dropFirst("ball".count))
        }
        let words = text
            .replacingOccurrences(of: "↓", with: " down ")
            .replacingOccurrences(of: "&", with: " ")
            .split(whereSeparator: { !$0.isLetter })
            .map(String.init)

        var vertical: Vertical = .middle
        var horizontal: Horizontal = .middle
        var known = 0
        for word in words {
            switch word {
            case "up", "high": vertical = .up; known += 1
            case "down", "low": vertical = .down; known += 1
            case "in", "inside": horizontal = .inside; known += 1
            case "out", "outside", "away": horizontal = .outside; known += 1
            case "middle", "pipe": known += 1
            default: exact = false
            }
        }
        // No direction at all ("", "Strike", "Catcher") is a guess too.
        if known == 0 { exact = false }

        if zone == .ball, vertical == .middle, horizontal == .middle {
            // There is no "ball middle" circle. A bare "Ball" carries no
            // direction; put it low, where most balls are.
            exact = false
            vertical = .down
        }
        if let found = at(zone, vertical, horizontal) { return (found, exact) }
        // Unreachable for the 17-circle grid, kept total on purpose.
        return (with(id: zone == .ball ? "bd" : "sm")!, false)
    }
}

// MARK: - Results

/// What the recorded result means for the replay. Decided by the result,
/// never by where the pitch was.
enum ReplayResult: String, CaseIterable {
    case ball
    case calledStrike
    case swingMiss
    case foul
    case inPlay
    case bunt
    case foulBunt

    /// The bat comes out for these.
    var showsBat: Bool { self != .ball && self != .calledStrike }
    /// The bat meets the ball for these.
    var makesContact: Bool { [.foul, .inPlay, .bunt, .foulBunt].contains(self) }
    var isBunt: Bool { self == .bunt || self == .foulBunt }
    /// The ball stays at the location after it gets there.
    var ballStays: Bool { self == .ball || self == .calledStrike || self == .swingMiss }
    /// A swing for the summary's "misses on swings" (bunts excluded).
    var isSwing: Bool { self == .swingMiss || self == .foul || self == .inPlay }

    var label: String {
        switch self {
        case .ball: return "Ball"
        case .calledStrike: return "Called strike"
        case .swingMiss: return "Swing & miss"
        case .foul: return "Foul"
        case .inPlay: return "In play"
        case .bunt: return "Bunt, fair"
        case .foulBunt: return "Foul bunt"
        }
    }
}

// MARK: - A pitch in the replay

struct ReplayPitch: Identifiable, Equatable {
    let id: String
    let location: ReplayLocation
    let result: ReplayResult
    /// How the result reads in the list - usually `result.label`, more
    /// specific where the record says more (hit by pitch, plain strike).
    let resultText: String
    let batterOnRight: Bool
    var countBefore: AtBatCount = .start
    /// The count after the pitch, or how the at-bat ended on it.
    var afterText: String = ""
    var endsAtBat: Bool = false

    var twoStrikesBefore: Bool { countBefore.strikes == 2 }

    init(id: String, location: ReplayLocation, result: ReplayResult, resultText: String, batterOnRight: Bool,
         countBefore: AtBatCount = .start, afterText: String = "", endsAtBat: Bool = false) {
        self.id = id
        self.location = location
        self.result = result
        self.resultText = resultText
        self.batterOnRight = batterOnRight
        self.countBefore = countBefore
        self.afterText = afterText
        self.endsAtBat = endsAtBat
    }

    private static func trimmed(_ s: String?) -> String {
        (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func tags(_ descriptor: String?) -> [String] {
        trimmed(descriptor).split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
    }

    /// The recorded result, read in the order the result sheet makes them
    /// exclusive. Every pitch gets one, so every pitch animates.
    static func result(for event: PitchEvent) -> ReplayResult {
        let outcome = trimmed(event.outcome).lowercased()
        let tags = tags(event.descriptor)
        let isBunt = tags.contains("bunt")
        let battedType = trimmed(event.battedBallType).lowercased()

        // Hit by pitch never meets the bat; it's a ball here, as in stats.
        if outcome == "hbp" { return .ball }
        if event.strikeSwinging { return .swingMiss }
        if event.strikeLooking { return .calledStrike }

        // A foul, including a foul caught for an out (Foul + Out).
        let isFoul = outcome == "foul" || battedType == "foul" || tags.contains("foul")
        if isFoul { return isBunt ? .foulBunt : .foul }

        if isBunt { return .bunt }

        let inPlayOutcomes: Set<String> = ["1b", "2b", "3b", "hr", "hit", "out", "e", "roe", "fc"]
        let put = inPlayOutcomes.contains(outcome)
            || event.play != nil
            || AtBatCountRules.hasHitTag(event.descriptor)
            || battedType == "field" || battedType == "hr"
            || !trimmed(event.battedBallRegion).isEmpty
            || tags.contains { ["grounder", "line", "line drive", "pop", "fly"].contains($0) }
        if put { return .inPlay }

        if outcome == "walk" || outcome == "bb" || event.isBall == true { return .ball }
        if outcome == "k" { return .swingMiss }
        if outcome == "ꓘ" { return .calledStrike }
        // A strike with no swing or look recorded (older pitches): no bat.
        if event.isStrike { return .calledStrike }
        return .ball
    }

    /// True when the strike's kind wasn't recorded (shown as "Strike").
    static func isPlainStrike(_ event: PitchEvent) -> Bool {
        let outcome = trimmed(event.outcome)
        return result(for: event) == .calledStrike && !event.strikeLooking && outcome != "ꓘ"
    }

    /// A game pitch, for the scorer's side. Counts come from `counted`.
    init(event: PitchEvent) {
        let result = Self.result(for: event)
        let isHBP = Self.trimmed(event.outcome).caseInsensitiveCompare("HBP") == .orderedSame
        self.init(
            id: event.identity,
            location: ReplayLocation.parse(event.location).location,
            result: result,
            resultText: isHBP ? "Hit by pitch" : (Self.isPlainStrike(event) ? "Strike" : result.label),
            // The image as drawn is a right-handed batter, on screen right.
            batterOnRight: event.batterSide == .right
        )
    }

    /// The count rules' facts for a replay result - what the follower's
    /// phone has instead of a PitchEvent.
    var countFacts: AtBatCountRules.PitchFacts {
        switch result {
        case .ball: return .init(isBall: true)
        case .calledStrike: return .init(strikeLooking: true)
        case .swingMiss: return .init(strikeSwinging: true)
        case .foul, .foulBunt: return .init(isFoul: true)
        case .inPlay, .bunt: return .init()
        }
    }
}

// MARK: - At-bats

struct ReplayAtBat: Identifiable, Equatable {
    let id: String
    var pitches: [ReplayPitch]

    /// How it ended, or the count after the last pitch.
    var stateText: String {
        guard let last = pitches.last else { return "" }
        return last.endsAtBat ? last.afterText : "Count \(last.afterText)"
    }

    /// Raw counts only - never a label about the hitter.
    var summary: String {
        let misses = pitches.filter { $0.result == .swingMiss }.count
        let swings = pitches.filter { $0.result.isSwing }.count
        let n = pitches.count
        return "\(n) pitch\(n == 1 ? "" : "es") · \(misses) miss\(misses == 1 ? "" : "es") on \(swings) swing\(swings == 1 ? "" : "s") (bunts excluded) · \(stateText)"
    }
}

/// What a feed event carries for the replay - outcome facts only: where
/// the pitch went, the batter's hand, the recorded result, the count
/// before it and which at-bat it belongs to.
struct FeedReplayFacts: Equatable {
    /// `ReplayLocation.id`, one of 17.
    var zone: String
    /// "R" or "L".
    var hand: String
    /// `ReplayResult.rawValue`.
    var result: String
    var balls: Int
    var strikes: Int
    /// The at-bat's first pitch id.
    var atBat: String

    static let hands: Set<String> = ["R", "L"]
}

enum PitchReplayRules {
    /// Who a game pitch was thrown to, for grouping. Pitches with no batter
    /// recorded share one group.
    static func batterKey(_ event: PitchEvent) -> String {
        let id = (event.opponentBatterId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !id.isEmpty { return "id:\(id)" }
        let jersey = (event.opponentJersey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !jersey.isEmpty { return "j:\(jersey)" }
        return "none"
    }

    /// A batter's game pitches as at-bats, oldest first.
    ///
    /// `batterPitches` are this batter's pitches; `gamePitches` every pitch
    /// in the game (to see when someone else batted in between - a third
    /// out on the bases ends an at-bat with no pitch saying so). An at-bat
    /// also ends on a pitch that ended it (`atBatEnd`) or put the ball in
    /// play.
    static func atBats(batterPitches: [PitchEvent], gamePitches: [PitchEvent]) -> [ReplayAtBat] {
        let mine = batterPitches.sorted { $0.timestamp < $1.timestamp }
        let mineIds = Set(mine.map(\.identity))
        let others = gamePitches
            .filter { !mineIds.contains($0.identity) }
            .map(\.timestamp)
            .sorted()

        var groups: [[PitchEvent]] = []
        var current: [PitchEvent] = []
        var previousEnded = false
        for event in mine {
            if let last = current.last {
                let someoneElseBatted = others.contains { $0 > last.timestamp && $0 < event.timestamp }
                if previousEnded || someoneElseBatted {
                    groups.append(current)
                    current = []
                }
            }
            current.append(event)
            previousEnded = endsAtBat(event)
        }
        if !current.isEmpty { groups.append(current) }

        return groups.map { events in
            ReplayAtBat(id: events.first?.identity ?? "", pitches: counted(events))
        }
    }

    static func endsAtBat(_ event: PitchEvent) -> Bool {
        if event.atBatEnd != nil { return true }
        let result = ReplayPitch.result(for: event)
        return result == .inPlay || result == .bunt
    }

    /// The count before each pitch and after it. The count after a pitch is
    /// what the tracker stamped on it (`applyCount`, which includes the
    /// coach's own count fixes); a pitch saved before counts were stored is
    /// counted by `AtBatCountRules`. The first pitch of an at-bat is 0-0.
    /// A pitch that stored its own count-before (the coach may have changed
    /// the count by hand since the previous pitch) uses that instead.
    static func counted(_ events: [PitchEvent]) -> [ReplayPitch] {
        var before = AtBatCount.start
        return events.map { event in
            var p = ReplayPitch(event: event)
            if let stored = event.storedCountBefore { before = stored }
            p.countBefore = before
            let computed = AtBatCountRules.apply(AtBatCountRules.PitchFacts(event: event), to: before)
            if let terminal = event.atBatEnd ?? computed.terminal {
                p.endsAtBat = true
                p.afterText = endText(terminal, event: event)
                before = .start
            } else if p.result == .inPlay || p.result == .bunt {
                p.endsAtBat = true
                p.afterText = p.result == .bunt ? "Bunt put in play" : "Ball put in play"
                before = .start
            } else {
                let after: AtBatCount
                if let b = event.atBatBalls, let s = event.atBatStrikes {
                    after = AtBatCount(balls: b, strikes: s)
                } else {
                    after = computed.count
                }
                p.afterText = after.displayText
                before = after
            }
            return p
        }
    }

    static func endText(_ terminal: AtBatTerminal, event: PitchEvent) -> String {
        let outcome = (event.outcome ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch terminal {
        case .walk: return "Walk"
        case .hitByPitch: return "Hit by pitch"
        case .strikeout:
            if event.strikeSwinging || outcome == "K" { return "Strikeout swinging" }
            if event.strikeLooking || outcome == "ꓘ" { return "Strikeout looking" }
            return "Strikeout"
        case .out: return "Out"
        case .hit:
            switch outcome {
            case "1B": return "Single"
            case "2B": return "Double"
            case "3B": return "Triple"
            case "HR": return "Home run"
            default: return "Hit"
            }
        }
    }

    // MARK: Feed (scorer's phone)

    /// Every game pitch's replay facts, by pitch id. Worked out from the
    /// whole game so at-bats split correctly even when the feed only
    /// shares the scorer's own players.
    static func feedFacts(gamePitches: [PitchEvent]) -> [String: FeedReplayFacts] {
        var result: [String: FeedReplayFacts] = [:]
        let byBatter = Dictionary(grouping: gamePitches, by: batterKey)
        for (_, pitches) in byBatter {
            for atBat in atBats(batterPitches: pitches, gamePitches: gamePitches) {
                for p in atBat.pitches {
                    result[p.id] = FeedReplayFacts(
                        zone: p.location.id,
                        hand: p.batterOnRight ? "R" : "L",
                        result: p.result.rawValue,
                        balls: p.countBefore.balls,
                        strikes: p.countBefore.strikes,
                        atBat: String(atBat.id.prefix(64))
                    )
                }
            }
        }
        return result
    }

    // MARK: Feed (follower's phone)

    /// The at-bat a feed event belongs to, rebuilt from the feed's events
    /// alone. Nil for events without replay facts (written before them).
    static func atBat(containing eventId: String, in events: [GameFeedEvent]) -> ReplayAtBat? {
        guard let target = events.first(where: { $0.id == eventId }), let atBatId = target.atBat else { return nil }
        let pitches = events
            .filter { $0.atBat == atBatId }
            .sorted { $0.at == $1.at ? $0.id < $1.id : $0.at < $1.at }
            .compactMap(replayPitch(from:))
        return pitches.isEmpty ? nil : ReplayAtBat(id: atBatId, pitches: pitches)
    }

    static let endingKinds: Set<String> = ["walk", "strikeout", "hbp", "hit", "out", "inPlay"]

    static func replayPitch(from e: GameFeedEvent) -> ReplayPitch? {
        guard let zone = e.zone, let location = ReplayLocation.with(id: zone),
              let raw = e.replayResult, let result = ReplayResult(rawValue: raw) else { return nil }
        let before = AtBatCount(balls: e.balls ?? 0, strikes: e.strikes ?? 0)
        let resultText: String = {
            if e.kind == "hbp" { return "Hit by pitch" }
            if result == .calledStrike && !e.text.localizedCaseInsensitiveContains("looking") { return "Strike" }
            return result.label
        }()
        var p = ReplayPitch(id: e.id, location: location, result: result, resultText: resultText,
                            batterOnRight: e.hand != "L", countBefore: before)
        if endingKinds.contains(e.kind) {
            p.endsAtBat = true
            p.afterText = e.text
        } else {
            let applied = AtBatCountRules.apply(p.countFacts, to: before)
            p.afterText = applied.count.displayText
        }
        return p
    }
}

// MARK: - Filters

enum ReplayFilter: String, CaseIterable, Identifiable {
    case all, swingsAndMisses, contact, twoStrikes
    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All"
        case .swingsAndMisses: return "Swings & misses"
        case .contact: return "Contact"
        case .twoStrikes: return "Two strikes"
        }
    }

    func passes(_ pitch: ReplayPitch) -> Bool {
        switch self {
        case .all: return true
        case .swingsAndMisses: return pitch.result == .swingMiss
        case .contact: return pitch.result.makesContact
        // Two strikes *before* the pitch.
        case .twoStrikes: return pitch.twoStrikesBefore
        }
    }
}

// MARK: - Markers

enum ReplayMarkers {
    static let radius: Double = 34
    static let tapRadius: Double = 55
    /// On the circle's edge so its lettering stays readable; repeats at a
    /// location take the next spot round.
    static let offsets: [(Double, Double)] = [(72, -72), (-72, -72), (72, 72), (-72, 72), (0, -100)]

    /// Marker center in image coordinates for pitch `index`.
    static func position(of index: Int, in pitches: [ReplayPitch], batterOnRight: Bool) -> (x: Double, y: Double) {
        let loc = pitches[index].location
        let repeats = pitches[..<index].filter { $0.location.id == loc.id }.count
        let off = offsets[repeats % offsets.count]
        return (loc.screenX(batterOnRight: batterOnRight) + off.0, loc.imageY + off.1)
    }
}

/// What the follower's feed hands Pitch Replay.
struct PitchReplayRequest: Identifiable {
    let id = UUID()
    let title: String
    let atBat: ReplayAtBat
    /// The pitch tapped, played first.
    let pitchId: String?
}
