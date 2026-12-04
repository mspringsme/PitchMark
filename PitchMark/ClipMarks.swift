//
//  ClipMarks.swift
//  PitchMark
//
//  Tap marks while recording a game clip (2026-12-01, user's calls).
//  Filming and scoring at once doesn't work one-handed, so while the game
//  clip camera records, big buttons drop a mark per play (Ball, Called /
//  Swinging Strike, Foul, Hit, Out, HBP, Error, a run for Us / Them).
//  Nothing is saved while filming. When recording stops, the marks ride
//  the Moment (chapters) and the game screen walks through them: tap the
//  zone where each pitch went, the normal result sheet opens with that
//  mark's result already on, Save - the same save path as any pitch, so
//  the count, next batter, stats and feeds are unchanged. Every mark is
//  reviewed before anything is saved.
//
//  Plain rules here so they can be tested.
//

import Foundation
import Combine

enum ClipMarkKind: String, Codable, CaseIterable, Identifiable {
    case ball, calledStrike, swingingStrike, foul, hit, out, hbp, error, runUs, runThem

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ball: return "Ball"
        case .calledStrike: return "Called Strike"
        case .swingingStrike: return "Swinging Strike"
        case .foul: return "Foul"
        case .hit: return "Hit"
        case .out: return "Out"
        case .hbp: return "Hit by Pitch"
        case .error: return "Error"
        case .runUs: return "Run · Us"
        case .runThem: return "Run · Them"
        }
    }

    /// What the button says (short, for the camera).
    var buttonTitle: String {
        switch self {
        case .ball: return "Ball"
        case .calledStrike: return "Called K"
        case .swingingStrike: return "Swing K"
        case .foul: return "Foul"
        case .hit: return "Hit"
        case .out: return "Out"
        case .hbp: return "HBP"
        case .error: return "Error"
        case .runUs: return "+1 Us"
        case .runThem: return "+1 Them"
        }
    }

    /// A pitch (reviewed through the zone and result sheet), or a run
    /// (added to the score, never a pitch).
    var isPitch: Bool { !isRun }
    var isRun: Bool { self == .runUs || self == .runThem }
}

struct ClipMark: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var kind: ClipMarkKind
    /// Seconds into the clip.
    var seconds: Double
    /// The pitch this mark was reviewed into (2026-12-04): the game
    /// summary's key play finds its clip by it. Nil before review, and on
    /// marks reviewed before this existed.
    var pitchId: String? = nil
}

/// Collects marks while the camera records. Marks only count while
/// recording, each at its time into the clip; Discard & Restart clears them.
@MainActor
final class ClipMarkRecorder: ObservableObject {
    @Published private(set) var marks: [ClipMark] = []
    @Published private(set) var isRecording = false
    private var startedAt: Date? = nil
    /// The count the batter was at when recording began.
    private(set) var baseCount = AtBatCount(balls: 0, strikes: 0)

    func setBaseCount(_ count: AtBatCount) { baseCount = count }

    func start(at date: Date = Date()) {
        marks = []
        startedAt = date
        isRecording = true
    }

    func stop() {
        isRecording = false
    }

    /// A tap on a mark button. Ignored when not recording.
    @discardableResult
    func mark(_ kind: ClipMarkKind, at date: Date = Date()) -> ClipMark? {
        guard isRecording, let startedAt else { return nil }
        let mark = ClipMark(kind: kind, seconds: max(0, date.timeIntervalSince(startedAt)))
        marks.append(mark)
        return mark
    }

    func undo() {
        guard !marks.isEmpty else { return }
        marks.removeLast()
    }

    /// Discard & Restart, or a cancelled take.
    func reset() {
        marks = []
        startedAt = nil
        isRecording = false
    }

    /// The count to show on the camera right now.
    var liveCount: AtBatCount { ClipMarkRules.count(after: marks, from: baseCount) }
}

enum ClipMarkRules {
    /// The count after these marks, starting from `base`: a ball adds a
    /// ball (ball four ends the at-bat), a strike adds a strike (strike
    /// three ends it), a foul adds one only under two strikes, and a hit,
    /// out, HBP or error ends the at-bat. Runs don't touch the count.
    static func count(after marks: [ClipMark], from base: AtBatCount) -> AtBatCount {
        var balls = base.balls, strikes = base.strikes
        for mark in marks {
            switch mark.kind {
            case .ball:
                balls += 1
                if balls >= 4 { balls = 0; strikes = 0 }
            case .calledStrike, .swingingStrike:
                strikes += 1
                if strikes >= 3 { balls = 0; strikes = 0 }
            case .foul:
                if strikes < 2 { strikes += 1 }
            case .hit, .out, .hbp, .error:
                balls = 0
                strikes = 0
            case .runUs, .runThem:
                break
            }
        }
        return AtBatCount(balls: balls, strikes: strikes)
    }

    /// What the result sheet starts with for a mark. Nil for a run.
    struct Preset: Equatable {
        var isBall = false
        var isStrikeLooking = false
        var isStrikeSwinging = false
        var isFoul = false
        var isHit = false
        var isHitBatter = false
        var isError = false
        /// `selectedOutcome` - "Out" for an out.
        var outcome: String? = nil
    }

    static func preset(for kind: ClipMarkKind) -> Preset? {
        switch kind {
        case .ball: return Preset(isBall: true)
        case .calledStrike: return Preset(isStrikeLooking: true)
        case .swingingStrike: return Preset(isStrikeSwinging: true)
        case .foul: return Preset(isFoul: true)
        case .hit: return Preset(isHit: true)
        case .out: return Preset(outcome: "Out")
        case .hbp: return Preset(isHitBatter: true)
        case .error: return Preset(isError: true)
        case .runUs, .runThem: return nil
        }
    }

    /// "0:14".
    static func timeLabel(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}

/// The marks of one clip, walked in order on the game screen.
struct ClipMarkReviewQueue: Equatable {
    var momentId: String
    var marks: [ClipMark]
    var index = 0
    var saved = 0
    var skipped = 0
    var stopped = false

    init(momentId: String, marks: [ClipMark]) {
        self.momentId = momentId
        self.marks = marks.sorted { $0.seconds < $1.seconds }
    }

    var current: ClipMark? {
        guard !stopped, marks.indices.contains(index) else { return nil }
        return marks[index]
    }

    var isDone: Bool { current == nil }
    /// "2 of 6".
    var positionLabel: String { "\(min(index + 1, marks.count)) of \(marks.count)" }

    /// The current mark was saved (a pitch) or applied (a run).
    mutating func done() {
        guard current != nil else { return }
        saved += 1
        index += 1
    }

    mutating func skip() {
        guard current != nil else { return }
        skipped += 1
        index += 1
    }

    mutating func stop() { stopped = true }
}

/// The review in progress, shared by the clip bar (which starts it) and the
/// game screen (which walks it).
@MainActor
final class ClipMarkReviewCenter: ObservableObject {
    static let shared = ClipMarkReviewCenter()
    @Published private(set) var queue: ClipMarkReviewQueue? = nil
    /// The clip's saved video, for each mark's frame.
    private(set) var videoURL: URL? = nil

    var current: ClipMark? { queue?.current }
    /// The clip being reviewed.
    var momentId: String? { queue?.momentId }

    /// The current mark was saved as this pitch: every mark, with that one
    /// linked - what the clip stores (2026-12-04, ClipRecap).
    func marksLinkingCurrent(to pitchId: String) -> [ClipMark]? {
        guard let queue, let mark = queue.current else { return nil }
        return ClipMarkLinks.link(queue.marks, markId: mark.id, pitchId: pitchId)
    }
    var isReviewing: Bool { current != nil }

    func begin(momentId: String, marks: [ClipMark], videoURL: URL?) {
        guard !marks.isEmpty else { return }
        self.videoURL = videoURL
        queue = ClipMarkReviewQueue(momentId: momentId, marks: marks)
    }

    func done() {
        queue?.done()
        finishIfDone()
    }

    func skip() {
        queue?.skip()
        finishIfDone()
    }

    func stop() {
        queue = nil
        videoURL = nil
    }

    private func finishIfDone() {
        if queue?.isDone == true { stop() }
    }
}
