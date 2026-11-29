//
//  PitchReplayMotion.swift
//  PitchMark
//
//  Pitch Replay geometry and motion - pure math, no drawing. Ported from
//  the approved browser prototype (batPose, poseAt, spline, ballState,
//  project, batAlpha, glow), which is the source of truth for both.
//
//  Two spaces:
//  - Image space: the grid image's 1024 x 1536 pixels. The canvas is
//    1324 x 1440 with the image at (150, -60) (`PitchReplayFrame`).
//  - Motion space: image space with x mirrored, so the batter is always on
//    the LEFT and "In" is on the left. Every pose and ball position is
//    worked out here and mirrored back by `screenX(_:batterOnRight:)` -
//    one swing for both batter hands.
//  3D: x across, y down, z toward the pitcher (the viewer).
//
//  Time is the prototype's timeline in "timeline ms". The prototype played
//  it at 1.75x; `PitchReplayTiming.speed` turns real time into timeline
//  time, so every number here (offsets, spin, trail sampling) stays the
//  prototype's own.
//

import Foundation

enum PitchReplayFrame {
    static let canvasWidth: Double = 1324
    static let canvasHeight: Double = 1440
    static let imageOffsetX: Double = 150
    static let imageOffsetY: Double = -60
}

enum PitchReplayTiming {
    /// Timeline ms per real ms. One speed only: fast.
    static let speed: Double = 1.75
    /// Ball reaches the location (timeline ms). ~171 ms real.
    static let contact: Double = 300
    /// Glow length after the ball arrives. ~686 ms real.
    static let glow: Double = 1200
    /// A whole pitch, long enough for the glow to fade. ~857 ms real.
    static let end: Double = contact + 1200
    /// Pause between replayed pitches. ~286 ms real.
    static let gap: Double = 500
    /// Real seconds the replay sheet waits for its slide-up before the
    /// first pitch (user, 2026-11-28).
    static let sheetSettle: Double = 0.55
    /// Real seconds a feed card waits for its row to finish expanding
    /// before the pitch starts (user, 2026-11-28: it was nearly over by
    /// the time the row had opened).
    static let inlineSettle: Double = 0.7
    /// Real seconds a feed card holds the pitch's ring before moving on.
    static let inlineHold: Double = 0.6

    static func realSeconds(_ timeline: Double) -> Double { timeline / speed / 1000 }
    static func timeline(realSeconds: Double) -> Double { realSeconds * 1000 * speed }

    /// The location glow, 0...1.
    static func glowStrength(at t: Double) -> Double {
        let u = (t - contact) / glow
        if u <= 0 || u >= 1 { return 0 }
        return ReplayMath.ease(ReplayMath.clamp(u / 0.25, 0, 1)) * ReplayMath.ease(ReplayMath.clamp((1 - u) / 0.45, 0, 1))
    }
}

enum ReplayMath {
    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { max(a, min(b, v)) }
    static func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
    static func rad(_ d: Double) -> Double { d * .pi / 180 }
}

enum ReplaySport: String, CaseIterable, Identifiable {
    case baseball, softball
    var id: String { rawValue }
    var label: String { self == .baseball ? "Baseball" : "Softball" }

    /// Ball radius in image pixels.
    var ballRadius: Double { (self == .baseball ? 1.45 : 1.91) * PitchReplayScale.pixelsPerInch }
    /// Barrel thickness multiplier - the softball barrel is slimmer.
    var barrel: Double { self == .baseball ? 1.31 : 1.125 }
}

enum PitchReplayScale {
    /// Strike circle span of 640 px = 17 in.
    static let pixelsPerInch: Double = 640.0 / 17.0
    /// Bat is 33 in, drawn 1.2x on purpose.
    static let batSize: Double = 1.2
    static let batLength: Double = 33 * pixelsPerInch * batSize
    /// Where the sweet spot is along the bat, knob 0 to end 1.
    static let sweetSpot: Double = 0.82
    static let camera: Double = 3600
}

/// Bat pose: hands position, yaw (0 = across the plate, -90 = barrel at
/// the catcher, 90 = at the pitcher) and droop (+ = barrel below hands).
struct BatPose: Equatable {
    var x: Double, y: Double, z: Double, a: Double, d: Double

    static let stance = BatPose(x: -250, y: 760, z: -60, a: -90, d: -40)

    subscript(_ k: Int) -> Double {
        switch k { case 0: return x; case 1: return y; case 2: return z; case 3: return a; default: return d }
    }
    init(x: Double, y: Double, z: Double, a: Double, d: Double) {
        self.x = x; self.y = y; self.z = z; self.a = a; self.d = d
    }
    init(_ v: [Double]) { self.init(x: v[0], y: v[1], z: v[2], a: v[3], d: v[4]) }

    func mixed(with q: BatPose, _ t: Double) -> BatPose {
        BatPose((0..<5).map { ReplayMath.lerp(self[$0], q[$0], t) })
    }

    var axis: (Double, Double, Double) {
        let d = ReplayMath.rad(self.d), a = ReplayMath.rad(self.a)
        return (cos(d) * cos(a), sin(d), cos(d) * sin(a))
    }
}

/// A projected point on screen (image space, already mirrored for the
/// batter's side) and its perspective scale.
struct ReplayPoint: Equatable {
    var x: Double, y: Double, k: Double
}

struct BallState: Equatable {
    /// Motion space x; mirror with `PitchReplayMotion.screenX`.
    var x: Double
    var y: Double
    var radius: Double
    var alpha: Double
    /// Seam rotation, radians.
    var spin: Double
}

enum PitchReplayMotion {
    static let T = PitchReplayTiming.contact

    static func screenX(_ motionX: Double, batterOnRight: Bool) -> Double {
        batterOnRight ? ReplayLocation.imageWidth - motionX : motionX
    }

    /// Hands placed so the sweet spot sits exactly on (tx, ty) at depth 0.
    static func poseAt(_ tx: Double, _ ty: Double, yaw: Double, droop: Double) -> BatPose {
        let p = BatPose(x: 0, y: 0, z: 0, a: yaw, d: droop)
        let v = p.axis, k = PitchReplayScale.batLength * PitchReplayScale.sweetSpot
        return BatPose(x: tx - v.0 * k, y: ty - v.1 * k, z: -v.2 * k, a: yaw, d: droop)
    }

    /// A smooth path through timed poses (cubic Hermite, flat at the ends).
    static func spline(_ keys: [(Double, BatPose)], _ t: Double) -> BatPose {
        if t <= keys[0].0 { return keys[0].1 }
        let n = keys.count - 1
        if t >= keys[n].0 { return keys[n].1 }
        var i = 0
        while t > keys[i + 1].0 { i += 1 }
        let (t0, p0) = keys[i], (t1, p1) = keys[i + 1]
        let h = t1 - t0, u = (t - t0) / h
        func slope(_ j: Int, _ k: Int) -> Double {
            if j <= 0 || j >= n { return 0 }
            return (keys[j + 1].1[k] - keys[j - 1].1[k]) / (keys[j + 1].0 - keys[j - 1].0)
        }
        let h00 = 2 * u * u * u - 3 * u * u + 1
        let h10 = u * u * u - 2 * u * u + u
        let h01 = -2 * u * u * u + 3 * u * u
        let h11 = u * u * u - u * u
        return BatPose((0..<5).map { k in
            h00 * p0[k] + h10 * h * slope(i, k) + h01 * p1[k] + h11 * h * slope(i + 1, k)
        })
    }

    /// Where the bat is at time t, for a pitch to `location` with `result`.
    static func batPose(_ result: ReplayResult, _ location: ReplayLocation, _ t: Double) -> BatPose {
        let stance = BatPose.stance
        guard result.showsBat else { return stance }
        let x = location.motionX, y = location.imageY
        if result.isBunt {
            let hold = poseAt(x, y, yaw: 12, droop: -4)
            if t < T * 0.65 {
                return stance.mixed(with: hold, ReplayMath.ease(ReplayMath.clamp(t / (T * 0.65), 0, 1)))
            }
            let give = (t > T && t < T + 220) ? sin((t - T) / 220 * .pi) * 22 : 0
            var p = hold
            p.x -= give
            p.z -= give
            return p
        }
        // A miss passes over a middle or low pitch, under a high one.
        let aimY = result == .swingMiss ? y + (y < 600 ? 135 : -135) : y
        let yaw = ReplayMath.clamp((600 - x) * 0.07, -18, 24) // inside is met out front, outside deeper
        let droop = ReplayMath.clamp((aimY - 560) * 0.055, -8, 40)
        let hit = poseAt(x, aimY, yaw: yaw, droop: droop)
        return spline([
            (T - 270, stance),
            (T - 130, BatPose(x: ReplayMath.lerp(stance.x, hit.x, 0.35),
                              y: ReplayMath.lerp(stance.y, hit.y, 0.7),
                              z: ReplayMath.lerp(stance.z, hit.z, 0.35) - 220,
                              a: -128, d: droop * 0.4 - 8)),
            (T, hit),
            (T + 130, BatPose(x: hit.x + 260, y: hit.y - 40, z: hit.z + 60, a: 70, d: -24)),
            (T + 360, BatPose(x: -120, y: ReplayMath.clamp(hit.y - 220, 420, 620), z: 60, a: 190, d: -22)),
        ], t)
    }

    /// The bat's opacity: 0 = not in view. It only appears for a swing or
    /// bunt - no resting stance.
    static func batAlpha(_ result: ReplayResult, _ t: Double) -> Double {
        guard result.showsBat else { return 0 }
        let into = result.isBunt ? (t - T * 0.2) / (T * 0.3) : (t - (T - 130)) / 45
        let out = result.isBunt ? (T + 520 - t) / 180 : (T + 130 - t) / 60
        return ReplayMath.clamp(min(into, out), 0, 1)
    }

    /// A point `s` of the way along the bat (0 knob, 1 end), projected.
    static func project(_ p: BatPose, _ s: Double, batterOnRight: Bool) -> ReplayPoint {
        let v = p.axis, len = PitchReplayScale.batLength
        let X = p.x + v.0 * len * s, Y = p.y + v.1 * len * s, Z = p.z + v.2 * len * s
        let k = PitchReplayScale.camera / (PitchReplayScale.camera - Z) // toward the pitcher is toward the viewer
        return ReplayPoint(x: screenX(512 + (X - 512) * k, batterOnRight: batterOnRight), y: 760 + (Y - 760) * k, k: k)
    }

    /// Bat radius (half thickness) at `s`, in image pixels before perspective.
    static let shape: [(Double, Double)] = [(0, 0.95), (0.025, 0.95), (0.04, 0.5), (0.38, 0.54), (0.62, 0.76), (0.74, 0.98), (0.988, 1), (1, 0.93)]
    static func widthAt(_ s: Double, sport: ReplaySport) -> Double {
        var i = 1
        while i < shape.count - 1 && s > shape[i].0 { i += 1 }
        let a = shape[i - 1], b = shape[i]
        let r = ReplayMath.lerp(a.1, b.1, (s - a.0) / (b.0 - a.0))
        let shaped = s < 0.4 ? r : ReplayMath.lerp(r, r * sport.barrel, ReplayMath.clamp((s - 0.4) / 0.34, 0, 1))
        return shaped * PitchReplayScale.pixelsPerInch * PitchReplayScale.batSize
    }

    /// The ball at time t. A straight line in (no arc), with perspective:
    /// big at release, true size at the location. After that, the result
    /// decides (directions after contact are illustrative).
    static func ballState(_ result: ReplayResult, _ location: ReplayLocation, _ t: Double, sport: ReplaySport) -> BallState {
        let x = location.motionX, y = location.imageY, R = sport.ballRadius
        if t <= T {
            let u = ReplayMath.clamp(t / T, 0, 1)
            let k = 1 / ReplayMath.lerp(1 / 3.6, 1, u)
            let wx = ReplayMath.lerp(512, x, u), wy = ReplayMath.lerp(690, y, u)
            return BallState(x: 512 + (wx - 512) * k, y: 760 + (wy - 760) * k, radius: R * k,
                             alpha: ReplayMath.clamp(u / 0.1, 0, 1), spin: max(t, 0) * 0.022)
        }
        let u = ReplayMath.clamp((t - T) / 800, 0, 1)
        let spin = result.ballStays ? T * 0.022 : t * 0.018
        switch result {
        case .ball, .calledStrike, .swingMiss:
            return BallState(x: x, y: y, radius: R, alpha: 1, spin: spin)
        case .foul: // back, away from the viewer
            return BallState(x: x + 520 * u, y: y - 900 * u + 300 * u * u, radius: R * (1 - 0.65 * u), alpha: 1 - u * u, spin: spin)
        case .foulBunt: // down and to the side
            return BallState(x: x + 430 * u, y: y + 120 * u + 480 * u * u, radius: R * (1 - 0.45 * u), alpha: 1 - u * u, spin: spin)
        case .inPlay: // back toward the viewer, growing
            let dx = (x - 512) * 1.25 - 90
            return BallState(x: x + dx * u * 1.4,
                             y: y - (y - 80) * u - sin(u * .pi) * 150,
                             radius: R * (1 + 2.2 * u),
                             alpha: u > 0.65 ? (1 - u) / 0.35 : 1, spin: spin)
        case .bunt: // drops, then rolls toward the viewer
            let drop = ReplayMath.clamp(u / 0.45, 0, 1), roll = ReplayMath.clamp((u - 0.45) / 0.55, 0, 1)
            let gy = min(1330, y + 300)
            let bx = ReplayMath.lerp(x, ReplayMath.lerp(x, 560, 0.5), drop)
            let by = u < 0.45
                ? ReplayMath.lerp(y, gy, drop * drop)
                : gy + 120 * ReplayMath.ease(roll) - abs(sin(roll * .pi * 3)) * 45 * (1 - roll)
            return BallState(x: bx + 90 * roll, y: by, radius: R * (1 + 0.55 * u), alpha: 1, spin: spin)
        }
    }

    /// Where the ball is drawn: image space, mirrored for the batter.
    static func ballScreen(_ b: BallState, batterOnRight: Bool) -> (x: Double, y: Double) {
        (screenX(b.x, batterOnRight: batterOnRight), b.y)
    }

    /// The swing blur behind the barrel, for full swings around contact.
    static func showsTrail(_ result: ReplayResult, _ t: Double) -> Bool {
        [.swingMiss, .foul, .inPlay].contains(result) && t >= T - 100 && t <= T + 70
    }
}

// MARK: - Ball seam

enum ReplaySeam {
    /// The classic two-piece-cover seam as a closed curve on a unit sphere.
    static let points: [(Double, Double, Double)] = (0...240).map { i in
        let t = Double(i) / 240 * .pi * 2, a = 0.68, b = 0.32, c = 2 * (a * b).squareRoot()
        return (a * cos(t) + b * cos(3 * t), a * sin(t) - b * sin(3 * t), c * sin(2 * t))
    }

    /// Backspin about a slightly tilted axis.
    static func turn(_ p: (Double, Double, Double), _ spin: Double) -> (Double, Double, Double) {
        var (x, y, z) = p
        var c = cos(spin), q = sin(spin)
        (y, z) = (y * c - z * q, y * q + z * c)
        c = cos(0.45); q = sin(0.45)
        (x, y) = (x * c - y * q, x * q + y * c)
        c = cos(0.35); q = sin(0.35)
        (x, z) = (x * c - z * q, x * q + z * c)
        return (x, y, z)
    }
}
