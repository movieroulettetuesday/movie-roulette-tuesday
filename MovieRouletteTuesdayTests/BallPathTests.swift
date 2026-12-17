import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore

/// Wheel A ball (1.3): the scripted path follows the design's phase table,
/// is deterministic for a seed, ends seated in the winning pocket, and
/// never jumps (ports interpolate the 60 Hz keyframes, so it must be smooth).
final class BallPathTests: XCTestCase {
    private let ten = WheelGeometry(segmentCount: 10)

    /// A spin as the app plans it, landing on `winner` after `turns` turns from `start`.
    private func path(seed: UInt64, winner: Int, start: Double = 0, turns: Int = 6,
                      geometry: WheelGeometry? = nil) -> BallPath {
        let g = geometry ?? ten
        let end = g.targetRotation(landingOn: winner, from: start, fullTurns: turns)!
        let p = BallPath(seed: seed, geometry: g, wheelStart: start, wheelEnd: end)!
        XCTAssertEqual(p.winnerIndex, winner)
        return p
    }

    private func mod360(_ x: Double) -> Double { let y = x.truncatingRemainder(dividingBy: 360); return y < 0 ? y + 360 : y }
    private func angleDiff(_ a: Double, _ b: Double) -> Double { abs(BallPath.wrap180(a - b)) }

    func testPhaseTableMatchesDesign() {
        XCTAssertEqual(BallPath.duration, SpinSoundTrack.spinDuration, accuracy: 1e-12)
        XCTAssertEqual(BallPath.phase(at: 0), .launch)
        XCTAssertEqual(BallPath.phase(at: 0.45), .orbit)
        XCTAssertEqual(BallPath.phase(at: 4.20), .drop)
        XCTAssertEqual(BallPath.phase(at: 4.90), .hops)
        XCTAssertEqual(BallPath.phase(at: 5.90), .settle)
        XCTAssertEqual(BallPath.phase(at: BallPath.duration), .settle)
        // The strikes are the ball-drop clip's wood impacts (A stretched: 700, 1264, 1700 ms after 4.20 s).
        XCTAssertEqual(BallPath.hopLandings, [4.900, 5.464, 5.900])
        XCTAssertEqual(BallPath.hopLandings.last, BallPath.hopsEnd)
        XCTAssertEqual(BallPath.hopLandings, BallPath.hopLandings.sorted())
        XCTAssertEqual(BallPath.soundStart, 4.20)
        // The first strike is the drop landing on the fret; two arcs follow, ballistic (∝ √height).
        let arcs = BallPath.hopArcs
        XCTAssertEqual(arcs.count, 2)
        XCTAssertEqual(arcs[0].start, BallPath.dropEnd)
        XCTAssertEqual(arcs.last?.end, BallPath.hopsEnd)
        let d = arcs.map { $0.end - $0.start }
        XCTAssertEqual(d[0] / d[1], (0.05 / 0.03).squareRoot(), accuracy: 0.01)
        XCTAssertEqual(BallPath.hopPocketOffsets(s1: 1, s2: -1), [1, 0])
    }

    func testSpeedProfile() {
        // Launch peaks at 3.2 turns/s; orbit decays to 0.55 turns/s at 4.20 s.
        func speed(_ t: Double) -> Double { (BallPath.freeTurns(at: t + 1e-5) - BallPath.freeTurns(at: t - 1e-5)) / 2e-5 }
        XCTAssertEqual(speed(0.45), 3.2, accuracy: 1e-3)
        XCTAssertEqual(speed(4.20), 0.55, accuracy: 1e-3)
        XCTAssertEqual(BallPath.freeTurns(at: 0), 0)
        var last = -1.0
        for t in stride(from: 0.0, through: BallPath.dropEnd, by: 0.01) {
            let x = BallPath.freeTurns(at: t)
            XCTAssertGreaterThanOrEqual(x, last); last = x
        }
    }

    func testStartsOnTrackOppositeThePointer() {
        let s = path(seed: 1, winner: 3).sample(at: 0)
        XCTAssertEqual(s.phase, .launch)
        XCTAssertEqual(s.radius, BallPath.trackRadius)
        XCTAssertEqual(mod360(s.worldAngle), 180, accuracy: 1e-9)
    }

    func testEndsSeatedInTheWinningPocketUnderThePointer() {
        for seed: UInt64 in [1, 2, 3, 42, 99, 20_261_210] {
            for winner in [0, 4, 9] {
                let p = path(seed: seed, winner: winner, start: Double(seed % 360))
                for t in [BallPath.hopsEnd, 6.0, BallPath.duration] {
                    let s = p.sample(at: t)
                    XCTAssertEqual(s.radius, BallPath.restRadius)
                    XCTAssertEqual(ten.segmentIndex(forRotation: -s.angle), winner, "seed \(seed) t \(t)")
                    XCTAssertEqual(angleDiff(s.angle, ten.segments[winner].midAngle), 0, accuracy: 1e-9)
                }
                // The wheel stops with the winner under the pointer, so the ball ends at 12 o'clock.
                XCTAssertEqual(angleDiff(p.sample(at: BallPath.duration).worldAngle, 0), 0, accuracy: 1e-6)
            }
        }
    }

    func testDropEndsOnTheFretOfPocketS1AndHopsLandInPockets() {
        for seed: UInt64 in 0..<16 {
            let p = path(seed: seed, winner: 2)
            XCTAssertTrue([-1, 1].contains(p.s1)); XCTAssertTrue([-1, 1].contains(p.s2))
            XCTAssertLessThanOrEqual(abs(p.correction), 180)
            let fret = ten.segments[(2 + p.s1 + 10) % 10].endAngle
            let atDrop = p.sample(at: BallPath.dropEnd - 1e-9)
            XCTAssertEqual(angleDiff(atDrop.angle, fret), 0, accuracy: 1e-4)
            XCTAssertEqual(atDrop.radius, BallPath.dropEndRadius, accuracy: 1e-6)
            let arcs = BallPath.hopArcs
            XCTAssertEqual(p.hopAngles.count, arcs.count + 1)
            XCTAssertEqual(angleDiff(p.sample(at: arcs[0].end).angle, ten.segments[(2 + p.s1 + 10) % 10].midAngle), 0, accuracy: 1e-6)
            XCTAssertEqual(angleDiff(p.sample(at: arcs[1].end).angle, ten.segments[2].midAngle), 0, accuracy: 1e-6)
        }
    }

    func testSeedsGiveBothHopDirections() {
        let pairs = Set((UInt64(0)..<32).map { s -> [Int] in let p = path(seed: s, winner: 5); return [p.s1, p.s2] })
        XCTAssertEqual(pairs.count, 4, "all four (s1, s2) pairs occur")
    }

    func testDeterministic() {
        let a = path(seed: 77, winner: 6, start: 12.5).keyframes()
        let b = path(seed: 77, winner: 6, start: 12.5).keyframes()
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, path(seed: 77, winner: 7, start: 12.5).keyframes())
    }

    func testKeyframesAt60HzCoverTheSpin() {
        let k = path(seed: 5, winner: 1).keyframes()
        XCTAssertEqual(k.first?.t, 0)
        XCTAssertEqual(k.last?.t, BallPath.duration)
        XCTAssertEqual(k.count, Int((BallPath.duration * 60).rounded(.down)) + 2)
        XCTAssertEqual(k[1].t, 1.0 / 60, accuracy: 1e-12)
    }

    func testRadiusStaysInTheBowlAndHopsPeak() {
        let p = path(seed: 9, winner: 8)
        var maxHop = [0.0, 0.0]
        for i in 0...6294 {
            let t = Double(i) / 1000
            let s = p.sample(at: t)
            XCTAssertGreaterThanOrEqual(s.radius, BallPath.restRadius - 1e-9)
            XCTAssertLessThanOrEqual(s.radius, BallPath.trackRadius + BallPath.deflectorKick + 1e-9)
            if s.phase == .hops {
                let k = BallPath.hopArcs.firstIndex { t < $0.end }!
                maxHop[k] = max(maxHop[k], s.radius - BallPath.restRadius)
            }
        }
        XCTAssertEqual(maxHop[0], 0.05, accuracy: 0.02)
        XCTAssertEqual(maxHop[1], 0.03, accuracy: 0.003)
    }

    func testOneDeflectorKickInDrop() {
        for seed: UInt64 in 0..<12 {
            let p = path(seed: seed, winner: Int(seed % 10))
            guard let tk = p.deflectorTime else { XCTFail("no deflector kick, seed \(seed)"); continue }
            XCTAssertGreaterThanOrEqual(tk, BallPath.deflectorNotBefore)
            XCTAssertLessThanOrEqual(tk + BallPath.deflectorKickDuration, BallPath.dropEnd + 1e-9)
            // At the kick the ball is at a deflector (world frame).
            let w = p.sample(at: tk).worldAngle
            let nearest = BallPath.deflectorAngles.map { angleDiff(w, $0) }.min()!
            XCTAssertLessThan(nearest, 1e-3)
            // Mid-kick the ball is lifted by the full kick above the spiral.
            let mid = p.sample(at: tk + BallPath.deflectorKickDuration / 2).radius
            XCTAssertGreaterThan(mid, BallPath.dropEndRadius + 0.005)
        }
    }

    func testPathIsContinuous() {
        for seed: UInt64 in [3, 31, 314] {
            let p = path(seed: seed, winner: Int(seed % 10), start: 200)
            var prev = p.sample(at: 0)
            for i in 1...25_176 {   // 4 kHz
                let s = p.sample(at: Double(i) / 4000)
                // Fastest relative motion is ~3.2 turns/s ball plus the wheel's peak (~3 turns/s): < 3° per 0.25 ms.
                XCTAssertLessThan(abs(s.angle - prev.angle), 3, "seed \(seed) t \(s.t)")
                XCTAssertLessThan(abs(s.radius - prev.radius), 0.002, "seed \(seed) t \(s.t)")
                prev = s
            }
        }
    }

    func testWeightedWheelAndBadInput() {
        let g = WheelGeometry(weights: [1, 2, 1, 1, 3])
        let p = path(seed: 11, winner: 4, geometry: g)
        let s = p.sample(at: BallPath.duration)
        XCTAssertEqual(g.segmentIndex(forRotation: -s.angle), 4)
        XCTAssertNil(BallPath(seed: 1, winnerIndex: 10, geometry: ten, motion: p.motion, wheelStart: 0, wheelEnd: 360))
        XCTAssertNil(BallPath(seed: 1, winnerIndex: -1, geometry: ten, motion: p.motion, wheelStart: 0, wheelEnd: 360))
        XCTAssertNil(BallPath(seed: 1, geometry: ten, wheelStart: .nan, wheelEnd: 360))
        // Out-of-range times clamp.
        XCTAssertEqual(p.sample(at: -1), p.sample(at: 0))
        XCTAssertEqual(p.sample(at: 99), p.sample(at: BallPath.duration))
        XCTAssertEqual(p.sample(at: .nan), p.sample(at: 0))
    }
}
