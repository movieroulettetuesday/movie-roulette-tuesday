import Foundation

/// Wheel A (1.3): the scripted roulette ball for one spin.
///
/// The winner is picked first (as today), then the ball is scripted, not
/// simulated, so every platform draws the same path from the same inputs.
/// Design: `design-review/2026-11-29-design-review.md`, Addendum B "Ball path".
///
/// Angles are degrees clockwise from 12 o'clock, like `WheelMath`. The wheel
/// rotates clockwise by `wheelAngle(at:)`; a point at wheel-local angle `a`
/// is drawn at world angle `a + wheelAngle`. The bowl (track and deflectors)
/// does not turn. Radii are fractions of the wheel's outer radius R.
///
/// Phases, on the spin sound's timeline (`SpinSoundTrack.spinDuration` 6.294 s):
/// - Launch 0.00–0.45: appears on the track (0.83R) opposite the pointer and
///   speeds up against the wheel's direction to 3.2 turns/s.
/// - Orbit 0.45–4.20: on the track; angular speed decays exponentially to 0.55 turns/s.
/// - Drop 4.20–4.90: spirals 0.83R → 0.72R; one deflector kick (+0.02R for 0.08 s)
///   at the first deflector the ball passes after 4.45 s. It ends on the fret at the
///   clockwise edge of the pocket `winner + s1`.
/// - Hops 4.90–5.90: the ball strikes the fret as the drop ends (4.900 s), then arcs in the
///   wheel's frame with decaying heights (0.05R, 0.03R) to land at 5.464 s in pocket `winner + s1`
///   and at 5.900 s in the winner. Strike times are `hopLandings` (the ball-drop clip's wood
///   impacts); `s1`, `s2` ∈ {−1, +1} come from the spin seed (`s2` is used when there are three arcs).
/// - Settle 5.90–end: seated in the winning pocket at 0.70R, riding the wheel to rest.
///
/// So the ball reaches its fret on time, a constant correction (at most ±180°) is
/// eased in over Orbit and Drop (smoothstep, 4.45 s), where the ball is fastest;
/// Launch is untouched. `ball-path.json` (tools/vector-gen) holds these constants
/// and 60 Hz keyframes for test seeds; ports interpolate linearly and must match to 0.5°.
public struct BallPath: Equatable, Sendable {
    public enum Phase: String, CaseIterable, Sendable {
        case launch, orbit, drop, hops, settle
    }

    /// One point on the path.
    public struct Sample: Equatable, Sendable {
        public let t: Double
        public let phase: Phase
        /// Distance from the centre, fraction of R.
        public let radius: Double
        /// Wheel-local angle (degrees, unwrapped: continuous over the spin; take it mod 360 to draw).
        public let angle: Double
        /// Screen angle = `angle + wheelAngle` (degrees, unwrapped).
        public let worldAngle: Double
        /// The wheel's rotation at `t` (degrees).
        public let wheelAngle: Double
    }

    // MARK: Constants (shared with the ports through ball-path.json)

    public static let launchEnd = 0.45
    public static let orbitEnd = 4.20
    public static let dropEnd = 4.90
    public static let hopsEnd = 5.90
    public static var duration: Double { SpinSoundTrack.spinDuration }

    public static let trackRadius = 0.83
    public static let dropEndRadius = 0.72
    public static let restRadius = 0.70
    public static let ballRadius = 0.038

    /// World angle where the ball appears (opposite the 12 o'clock pointer).
    public static let launchWorldAngle = 180.0
    /// Peak speed at the end of Launch and the Orbit's end speed (turns/s, counter-clockwise).
    public static let launchSpeed = 3.2
    public static let orbitEndSpeed = 0.55

    /// Bowl deflectors (world angles, they don't turn) and the one kick in Drop.
    public static let deflectorAngles: [Double] = (0..<8).map { 22.5 + Double($0) * 45 }
    public static let deflectorRadius = 0.83
    public static let deflectorNotBefore = 4.45
    public static let deflectorKick = 0.02
    public static let deflectorKickDuration = 0.08

    /// Hop heights (fraction of R), one per arc, in order.
    public static let hopHeights: [Double] = [0.05, 0.03, 0.015]
    /// The ball's strikes in Hops, on the spin timeline (s): the single place to change hop timing.
    /// They are the three wood impacts in ball-drop.m4a ("A, stretched to the design", clip at 4.20 s:
    /// 700, 1264 and 1700 ms in), so sound, motion and fret haptics land together. A strike at
    /// `dropEnd` is the ball hitting the fret as the drop ends; every later strike ends one arc.
    /// The last one is `hopsEnd`.
    public static let hopLandings: [Double] = [4.900, 5.464, 5.900]
    /// Airborne arcs between strikes: (start, end) times. With the clip's strikes that is two arcs,
    /// 4.900–5.464 and 5.464–5.900 (durations ∝ √height of 0.05R and 0.03R).
    public static let hopArcs: [(start: Double, end: Double)] = {
        var t0 = dropEnd
        var out: [(start: Double, end: Double)] = []
        for landing in hopLandings where landing > t0 + 1e-9 {
            out.append((t0, landing))
            t0 = landing
        }
        return out
    }()
    /// Ball-drop clip events after `soundStart` (s, spin timeline) that have no motion of their own.
    public static let deflectorSoundTime = 4.460
    public static let settleSoundTime = 5.935
    /// When the ball-drop clip starts on the spin timeline.
    public static let soundStart = orbitEnd
    /// Reduce Motion: no orbit or hops; the ball fades in, already seated, over this long as the wheel stops.
    public static let reduceMotionFadeIn = 0.25
    /// Keyframe rate of the shared vectors.
    public static let keyframeRate = 60

    // MARK: Inputs and derived values

    public let seed: UInt64
    public let winnerIndex: Int
    public let geometry: WheelGeometry
    public let motion: SpinMotion
    public let wheelStart: Double
    public let wheelEnd: Double
    /// Pocket offsets from the winner for the first two hops (−1 or +1).
    public let s1: Int
    public let s2: Int
    /// Correction eased in over Orbit and Drop (degrees, −180 < c ≤ 180).
    public let correction: Double
    /// When the deflector kick starts (nil only if no deflector is passed in Drop).
    public let deflectorTime: Double?
    /// Wheel-local angles where each arc starts and lands (unwrapped): the fret where the drop
    /// ends, then one landing pocket per arc (offsets from the winner `hopPocketOffsets`).
    public let hopAngles: [Double]

    /// Nil when `winnerIndex` isn't a segment of `geometry` or the wheel inputs aren't finite.
    public init?(seed: UInt64, winnerIndex: Int, geometry: WheelGeometry, motion: SpinMotion,
                 wheelStart: Double, wheelEnd: Double) {
        guard geometry.segments.indices.contains(winnerIndex), wheelStart.isFinite, wheelEnd.isFinite else { return nil }
        self.seed = seed
        self.winnerIndex = winnerIndex
        self.geometry = geometry
        self.motion = motion
        self.wheelStart = wheelStart
        self.wheelEnd = wheelEnd
        var rng = SeededRandomNumberGenerator(seed: seed)
        let bits = rng.next()
        s1 = bits & 1 == 0 ? -1 : 1
        s2 = bits & 2 == 0 ? -1 : 1

        let n = geometry.count
        func segment(_ offset: Int) -> WheelGeometry.Segment { geometry.segments[((winnerIndex + offset) % n + n) % n] }
        // The ball moves counter-clockwise relative to the wheel, so it meets pocket s1 at its clockwise edge.
        let fret = segment(s1).endAngle
        let wheelAtDropEnd = Self.wheelAngle(at: Self.dropEnd, motion: motion, start: wheelStart, end: wheelEnd)
        let freeLocal = Self.freeWorldAngle(at: Self.dropEnd) - wheelAtDropEnd
        correction = Self.wrap180(fret - freeLocal)
        let landed = freeLocal + correction   // ≡ fret (mod 360)
        hopAngles = [landed] + Self.hopPocketOffsets(s1: s1, s2: s2).map { landed + Self.wrap180(segment($0).midAngle - fret) }
        deflectorTime = Self.firstDeflectorCrossing(correction: correction)
    }

    /// A spin as the app plans it: `SpinMotion.plan(from:to:geometry:)` and the winner under the pointer at `wheelEnd`.
    public init?(seed: UInt64, geometry: WheelGeometry, wheelStart: Double, wheelEnd: Double) {
        let motion = SpinMotion.plan(from: wheelStart, to: wheelEnd, geometry: geometry)
        let winner = geometry.segmentIndex(forRotation: wheelEnd)
        self.init(seed: seed, winnerIndex: winner, geometry: geometry, motion: motion,
                  wheelStart: wheelStart, wheelEnd: wheelEnd)
    }

    // MARK: Sampling

    public func wheelAngle(at t: Double) -> Double {
        Self.wheelAngle(at: t, motion: motion, start: wheelStart, end: wheelEnd)
    }

    public static func phase(at t: Double) -> Phase {
        if t < launchEnd { return .launch }
        if t < orbitEnd { return .orbit }
        if t < dropEnd { return .drop }
        if t < hopsEnd { return .hops }
        return .settle
    }

    /// The ball at time `t` (clamped to 0...duration).
    public func sample(at time: Double) -> Sample {
        let t = min(max(time.isFinite ? time : 0, 0), Self.duration)
        let wheel = wheelAngle(at: t)
        let phase = Self.phase(at: t)
        let radius: Double
        let local: Double
        switch phase {
        case .launch, .orbit, .drop:
            local = Self.freeWorldAngle(at: t) + correction * Self.correctionWeight(at: t) - wheel
            radius = phase == .drop ? dropRadius(at: t) : Self.trackRadius
        case .hops:
            let arcs = Self.hopArcs
            var k = 0
            while k < arcs.count - 1, t >= arcs[k].end { k += 1 }
            let u = min(max((t - arcs[k].start) / (arcs[k].end - arcs[k].start), 0), 1)
            let r0 = k == 0 ? Self.dropEndRadius : Self.restRadius
            local = hopAngles[k] + (hopAngles[k + 1] - hopAngles[k]) * u
            radius = r0 + (Self.restRadius - r0) * u + Self.hopHeights[k] * sin(Double.pi * u)
        case .settle:
            local = hopAngles[hopAngles.count - 1]
            radius = Self.restRadius
        }
        return Sample(t: t, phase: phase, radius: radius, angle: local, worldAngle: local + wheel, wheelAngle: wheel)
    }

    /// Samples at `rate` Hz from 0 through `duration` (the last frame is exactly `duration`).
    public func keyframes(rate: Int = BallPath.keyframeRate) -> [Sample] {
        let r = Double(max(rate, 1))
        let count = Int((Self.duration * r).rounded(.down))
        var out = (0...count).map { sample(at: Double($0) / r) }
        if out.last?.t != Self.duration { out.append(sample(at: Self.duration)) }
        return out
    }

    /// Reduce Motion: the ball sits in the winning pocket, fading in as the wheel stops.
    public var restingAngle: Double { geometry.segments[winnerIndex].midAngle }

    // MARK: Pieces

    private func dropRadius(at t: Double) -> Double {
        let u = (t - Self.orbitEnd) / (Self.dropEnd - Self.orbitEnd)
        var r = Self.trackRadius + (Self.dropEndRadius - Self.trackRadius) * Self.smoothstep(u)
        if let tk = deflectorTime, t >= tk, t < tk + Self.deflectorKickDuration {
            r += Self.deflectorKick * sin(Double.pi * (t - tk) / Self.deflectorKickDuration)
        }
        return r
    }

    static func wheelAngle(at t: Double, motion: SpinMotion, start: Double, end: Double) -> Double {
        start + (end - start) * motion.progress(at: t)
    }

    /// Turns travelled (counter-clockwise) by time `t` before any correction. Closed form:
    /// Launch speed = launchSpeed · smoothstep(t / launchEnd); then launchSpeed · b^((t − launchEnd)/T),
    /// b = orbitEndSpeed / launchSpeed, T = orbitEnd − launchEnd.
    public static func freeTurns(at t: Double) -> Double {
        let launchTurns = launchSpeed * launchEnd * 0.5
        if t <= 0 { return 0 }
        if t < launchEnd {
            let x = t / launchEnd
            return launchSpeed * launchEnd * (x * x * x - x * x * x * x / 2)
        }
        let b = orbitEndSpeed / launchSpeed, T = orbitEnd - launchEnd
        return launchTurns + launchSpeed * T / log(b) * (pow(b, (t - launchEnd) / T) - 1)
    }

    /// World angle before the correction (decreasing: the ball runs counter-clockwise).
    public static func freeWorldAngle(at t: Double) -> Double {
        launchWorldAngle - 360 * freeTurns(at: t)
    }

    static func correctionWeight(at t: Double) -> Double {
        smoothstep((t - launchEnd) / (dropEnd - launchEnd))
    }

    /// First time ≥ `deflectorNotBefore` where the ball's world angle passes a deflector, early
    /// enough that the kick ends inside Drop.
    static func firstDeflectorCrossing(correction: Double) -> Double? {
        func world(_ t: Double) -> Double { freeWorldAngle(at: t) + correction * correctionWeight(at: t) }
        // Index of the deflector interval (deflectors every 45° from 22.5°) the ball is in.
        func cell(_ t: Double) -> Double { ((world(t) - 22.5) / 45).rounded(.down) }
        let step = 0.001
        var a = deflectorNotBefore
        let c0 = cell(a)
        let last = dropEnd - deflectorKickDuration
        while a < last {
            let b = min(a + step, last)
            if cell(b) != c0 {
                var lo = a, hi = b
                for _ in 0..<40 { let m = (lo + hi) / 2; if cell(m) == c0 { lo = m } else { hi = m } }
                return hi
            }
            a = b
        }
        return nil
    }

    /// Landing pockets per arc, as offsets from the winner: the last arc lands in the winner,
    /// earlier arcs in `s1`, then `s2`.
    public static func hopPocketOffsets(s1: Int, s2: Int) -> [Int] {
        Array([s1, s2].prefix(max(hopArcs.count - 1, 0))) + [0]
    }

    static func smoothstep(_ x: Double) -> Double {
        let u = min(max(x, 0), 1)
        return u * u * (3 - 2 * u)
    }

    /// `x` wrapped to (−180, 180].
    static func wrap180(_ x: Double) -> Double {
        var y = x.truncatingRemainder(dividingBy: 360)
        if y <= -180 { y += 360 }
        if y > 180 { y -= 360 }
        return y
    }
}
