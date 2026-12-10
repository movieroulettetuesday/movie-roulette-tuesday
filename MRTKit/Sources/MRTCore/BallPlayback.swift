import Foundation

/// Wheel A (1.3): what the wheel and the ball look like at each moment of one spin.
///
/// Normal spins interpolate the path's 60 Hz keyframes linearly, as the approved mockup and the
/// ports do. Two variants:
/// - **Stop early** (`SpinStopPlan`, 0.8 s): from the stop, the ball takes a compressed drop
///   (0.30 s) onto the fret of the new winner, one hop (0.20 s) into its pocket, then settles
///   while the wheel finishes decelerating.
/// - **Reduce Motion**: no orbit and no hops. The ball stays hidden, then fades in over
///   `BallPath.reduceMotionFadeIn`, already seated in the winning pocket, as the wheel stops.
///
/// Times are seconds from the spin's start, the same clock as `SpinMotion` and `SpinStopPlan`.
public struct BallPlayback: Sendable {
    public struct Frame: Equatable, Sendable {
        public let t: Double
        /// The wheel's rotation (degrees clockwise).
        public let wheelAngle: Double
        /// Ball distance from the centre, fraction of R.
        public let radius: Double
        /// Ball angle in the wheel's frame (degrees, unwrapped).
        public let localAngle: Double
        /// 0 hidden ... 1 fully drawn.
        public let opacity: Double
        public var worldAngle: Double { localAngle + wheelAngle }
    }

    /// One fret strike for the haptics (seconds from the spin start, intensity 0...1).
    public struct Strike: Equatable, Sendable {
        public let time: Double
        public let intensity: Double
        public init(time: Double, intensity: Double) {
            self.time = time
            self.intensity = intensity
        }
    }

    public static let launchFadeIn = 0.12
    public static let stopDropDuration = 0.30
    public static let stopHopDuration = 0.20
    public static let stopHopHeight = 0.03
    /// Strike strengths, strongest first (hop haptics decay with the hop heights).
    public static let strikeIntensities: [Double] = [1.0, 0.75, 0.5, 0.35]

    public let path: BallPath
    public let reduceMotion: Bool
    public let keyframes: [BallPath.Sample]

    public init(path: BallPath, reduceMotion: Bool) {
        self.path = path
        self.reduceMotion = reduceMotion
        self.keyframes = path.keyframes()
    }

    // MARK: Outcome

    /// The pocket the ball ends in: the path's winner, or the stop plan's new landing.
    public func landedIndex(stop: SpinStopPlan? = nil) -> Int {
        guard let stop else { return path.winnerIndex }
        return path.geometry.segmentIndex(forRotation: stop.newTarget)
    }

    /// When the wheel and the ball are at rest.
    public func endTime(stop: SpinStopPlan? = nil) -> Double {
        stop?.endTime ?? BallPath.duration
    }

    // MARK: Frames

    public func frame(at time: Double, stop: SpinStopPlan? = nil) -> Frame {
        let end = endTime(stop: stop)
        let t = min(max(time.isFinite ? time : end, 0), end)
        let wheel = wheelAngle(at: t, stop: stop)
        if reduceMotion {
            let fade = BallPath.reduceMotionFadeIn
            let opacity = min(max((t - (end - fade)) / fade, 0), 1)
            let seat = path.geometry.segments[landedIndex(stop: stop)].midAngle
            return Frame(t: t, wheelAngle: wheel, radius: BallPath.restRadius, localAngle: seat, opacity: opacity)
        }
        let opacity = min(1, t / Self.launchFadeIn)
        if let stop, t >= stop.startTime {
            let (r, local) = compressed(at: t, stop: stop)
            return Frame(t: t, wheelAngle: wheel, radius: r, localAngle: local, opacity: opacity)
        }
        let (r, local, _) = interpolated(at: t)
        return Frame(t: t, wheelAngle: wheel, radius: r, localAngle: local, opacity: opacity)
    }

    /// The wheel: the planned motion, or the stop plan's deceleration once it starts.
    public func wheelAngle(at t: Double, stop: SpinStopPlan? = nil) -> Double {
        if let stop, t >= stop.startTime { return stop.displayedAngle(at: t) }
        if reduceMotion { return path.wheelAngle(at: t) }
        return interpolated(at: t).wheel
    }

    /// Linear interpolation between the 60 Hz keyframes: (radius, local angle, wheel angle).
    public func interpolated(at time: Double) -> (radius: Double, local: Double, wheel: Double) {
        let k = keyframes
        guard k.count > 1 else { return (k.first?.radius ?? BallPath.trackRadius, k.first?.angle ?? 0, k.first?.wheelAngle ?? 0) }
        let t = min(max(time, 0), BallPath.duration)
        let i = min(Int(t * Double(BallPath.keyframeRate)), k.count - 2)
        let a = k[i], b = k[i + 1]
        let u = b.t == a.t ? 0 : min(max((t - a.t) / (b.t - a.t), 0), 1)
        return (a.radius + (b.radius - a.radius) * u,
                a.angle + (b.angle - a.angle) * u,
                a.wheelAngle + (b.wheelAngle - a.wheelAngle) * u)
    }

    // MARK: Haptics

    /// Fret strikes for this spin: the hops (`BallPath.hopLandings`, synced to the ball-drop clip),
    /// or the compressed drop and hop of a stop. None under Reduce Motion (the reveal has its own).
    public func strikes(stop: SpinStopPlan? = nil) -> [Strike] {
        if reduceMotion { return [] }
        if let stop {
            let times = [stop.startTime + Self.stopDropDuration, stop.startTime + Self.stopDropDuration + Self.stopHopDuration]
            return zip(times, Self.strikeIntensities.dropFirst()).map { Strike(time: $0, intensity: $1) }
        }
        return BallPath.hopLandings.enumerated().map { i, time in
            Strike(time: time, intensity: Self.strikeIntensities[min(i, Self.strikeIntensities.count - 1)])
        }
    }

    // MARK: Stop early

    private func compressed(at t: Double, stop: SpinStopPlan) -> (radius: Double, local: Double) {
        let s = stop.startTime
        let target = path.geometry.segments[landedIndex(stop: stop)]
        let (r0, l0, _) = interpolated(at: s)
        let fret = l0 - stopTravel(from: l0, toFret: target.endAngle, at: s)
        let seat = fret + BallPath.wrap180(target.midAngle - target.endAngle)
        let dropEnd = s + Self.stopDropDuration
        let hopEnd = dropEnd + Self.stopHopDuration
        if t < dropEnd {
            let u = (t - s) / Self.stopDropDuration
            let eased = 1 - (1 - u) * (1 - u)   // ease-out: starts at the ball's speed, ends still
            return (r0 + (BallPath.dropEndRadius - r0) * BallPath.smoothstep(u), l0 + (fret - l0) * eased)
        }
        if t < hopEnd {
            let u = (t - dropEnd) / Self.stopHopDuration
            let r = BallPath.dropEndRadius + (BallPath.restRadius - BallPath.dropEndRadius) * u + Self.stopHopHeight * sin(Double.pi * u)
            return (r, fret + (seat - fret) * u)
        }
        return (BallPath.restRadius, seat)
    }

    /// How far (degrees, ≥ 0) the ball runs counter-clockwise in the wheel's frame to reach the fret:
    /// the shortest such run plus whole turns, chosen so the ease-out starts near the ball's speed.
    func stopTravel(from l0: Double, toFret fret: Double, at s: Double) -> Double {
        var base = (l0 - fret).truncatingRemainder(dividingBy: 360)
        if base < 0 { base += 360 }
        let dt = 1.0 / 240
        let speed = abs(interpolated(at: min(s + dt, BallPath.duration)).local - interpolated(at: max(s - dt, 0)).local)
            / (min(s + dt, BallPath.duration) - max(s - dt, 0))
        // Ease-out over d degrees starts at 2d / duration.
        let ideal = speed * Self.stopDropDuration / 2
        let turns = min(max(((ideal - base) / 360).rounded(), 0), 3)
        return base + 360 * turns
    }
}
