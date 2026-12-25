import XCTest
import UIKit
@testable import MovieRouletteTuesday
@testable import MRTCore

/// Wheel A (1.3): the ball as the app plays it (`BallPlayback`): it ends in the winning pocket for
/// every shared vector case, the stop-early path lands in the new winner, Reduce Motion only fades
/// the seated ball in, the strikes follow the ball-drop clip, and the date switch and static art.
final class WheelATests: XCTestCase {
    private let tenWeights: [Double?] = Array(repeating: 1, count: 10)

    private func mod360(_ x: Double) -> Double { let y = x.truncatingRemainder(dividingBy: 360); return y < 0 ? y + 360 : y }
    private func angleDiff(_ a: Double, _ b: Double) -> Double { abs(BallPath.wrap180(a - b)) }

    private func randomEnd(_ seed: UInt64, _ w: [Double?], from start: Double) -> Double {
        var r = SeededRandomNumberGenerator(seed: seed)
        return WheelGeometry(weights: w).randomTargetRotation(from: start, using: &r)
    }

    /// The four cases of `ball-path.json` (tools/vector-gen), built the same way, with the winner
    /// and wheel end the shared file records.
    private func vectorCases() -> [(name: String, path: BallPath, winner: Int, wheelEnd: Double)] {
        let ten = WheelGeometry(weights: tenWeights)
        let weighted: [Double?] = [1, 2, 1, 1, 3]
        let inputs: [(String, UInt64, [Double?], Double, Double, Int, Double)] = [
            ("landing-on-3-six-turns", 1, tenWeights, 0, ten.targetRotation(landingOn: 3, from: 0, fullTurns: 6)!, 3, 2394),
            ("random-seed-42", 42, tenWeights, 0, randomEnd(42, tenWeights, from: 0), 5, 2697),
            ("random-from-123.4", 20_261_210, tenWeights, 123.4, randomEnd(20_261_210, tenWeights, from: 123.4), 3, 3105.995155924415),
            ("weighted-wheel", 7, weighted, 0, randomEnd(7, weighted, from: 0), 3, 2298),
        ]
        return inputs.map { name, seed, w, start, end, winner, recordedEnd in
            let p = BallPath(seed: seed, geometry: WheelGeometry(weights: w), wheelStart: start, wheelEnd: end)!
            return (name, p, winner, recordedEnd)
        }
    }

    // MARK: Landed pocket

    func testLandedPocketIsTheWinningCategoryForEveryVectorCase() {
        for c in vectorCases() {
            let g = c.path.geometry
            XCTAssertEqual(c.path.wheelEnd, c.wheelEnd, accuracy: 1e-6, c.name)
            // The app's winner comes from the final wheel angle alone (RouletteViewModel.finishSpin).
            let appWinner = g.segmentIndex(forRotation: c.path.wheelEnd)
            XCTAssertEqual(c.path.winnerIndex, c.winner, c.name)
            XCTAssertEqual(appWinner, c.winner, c.name)
            for reduceMotion in [false, true] {
                let playback = BallPlayback(path: c.path, reduceMotion: reduceMotion)
                XCTAssertEqual(playback.landedIndex(), appWinner, c.name)
                let end = playback.frame(at: .infinity)
                XCTAssertEqual(end.t, BallPath.duration, c.name)
                XCTAssertEqual(end.wheelAngle, c.path.wheelEnd, accuracy: 1e-9, c.name)
                XCTAssertEqual(end.radius, BallPath.restRadius, accuracy: 1e-9, c.name)
                XCTAssertEqual(end.opacity, 1, c.name)
                // Drawn in the winner's pocket, and that pocket is under the pointer.
                XCTAssertEqual(g.segmentIndex(forRotation: -end.localAngle), appWinner, "\(c.name) rm \(reduceMotion)")
                XCTAssertEqual(angleDiff(end.localAngle, g.segments[appWinner].midAngle), 0, accuracy: 1e-6, c.name)
                XCTAssertLessThanOrEqual(angleDiff(end.worldAngle, 0), g.segments[appWinner].sweep / 2 + 1e-6, c.name)
            }
        }
    }

    /// The app interpolates the 60 Hz keyframes like the mockup and the ports: within the shared
    /// tolerance (0.5°, 0.002R) of the exact path everywhere except inside the deflector kick.
    func testSixtyHertzInterpolationMatchesThePath() {
        for c in vectorCases() {
            let playback = BallPlayback(path: c.path, reduceMotion: false)
            XCTAssertEqual(playback.keyframes.count, Int((BallPath.duration * 60).rounded(.down)) + 2)
            for i in 0...1259 {
                let t = Double(i) / 200 + 0.0021
                let f = playback.frame(at: t)
                let s = c.path.sample(at: t)
                XCTAssertLessThan(abs(f.wheelAngle - s.wheelAngle), 0.5, "\(c.name) t \(t)")
                XCTAssertLessThan(angleDiff(f.worldAngle, s.worldAngle), 1.0, "\(c.name) t \(t)")
                if let k = c.path.deflectorTime, t > k - 0.02, t < k + BallPath.deflectorKickDuration + 0.02 { continue }
                XCTAssertLessThan(abs(f.radius - s.radius), 0.004, "\(c.name) t \(t)")
            }
            XCTAssertEqual(playback.frame(at: 0.06).opacity, 0.5, accuracy: 1e-9)
        }
    }

    // MARK: Stop early

    func testStopEarlyLandsTheBallInTheNewWinner() {
        let ten = WheelGeometry(segmentCount: 10)
        for (n, stopAt) in [0.3, 1.5, 3.0, 4.3, 4.95, 5.4].enumerated() {
            let end = ten.targetRotation(landingOn: n % 10, from: 10, fullTurns: 6)!
            let path = BallPath(seed: UInt64(100 + n), geometry: ten, wheelStart: 10, wheelEnd: end)!
            let playback = BallPlayback(path: path, reduceMotion: false)
            var rng = SeededRandomNumberGenerator(seed: UInt64(n))
            let plan = SpinStopPlan.make(motion: path.motion, start: 10, oldTarget: end, elapsed: stopAt,
                                         geometry: ten, using: &rng)!
            let newWinner = ten.segmentIndex(forRotation: plan.newTarget)
            XCTAssertEqual(playback.landedIndex(stop: plan), newWinner)
            XCTAssertEqual(playback.endTime(stop: plan), stopAt + SpinStopPlan.duration, accuracy: 1e-9)

            // Continuous at the stop: no jump in the wheel or the ball.
            let before = playback.frame(at: stopAt - 1e-4, stop: plan)
            let at = playback.frame(at: stopAt, stop: plan)
            XCTAssertLessThan(abs(before.wheelAngle - at.wheelAngle), 0.5, "stop \(stopAt)")
            XCTAssertLessThan(abs(before.radius - at.radius), 0.01, "stop \(stopAt)")
            XCTAssertLessThan(angleDiff(before.worldAngle, at.worldAngle), 2, "stop \(stopAt)")

            // Compressed drop onto the new winner's fret, one hop into its pocket by +0.5 s, then settled.
            let drop = playback.frame(at: stopAt + BallPlayback.stopDropDuration - 1e-6, stop: plan)
            XCTAssertEqual(drop.radius, BallPath.dropEndRadius, accuracy: 1e-3)
            XCTAssertEqual(angleDiff(drop.localAngle, ten.segments[newWinner].endAngle), 0, accuracy: 0.05)
            let hop = playback.frame(at: stopAt + 0.4, stop: plan)
            XCTAssertGreaterThan(hop.radius, BallPath.restRadius + 0.02)
            for t in [stopAt + 0.5, stopAt + 0.65, stopAt + 0.8, 99] {
                let f = playback.frame(at: t, stop: plan)
                XCTAssertEqual(f.radius, BallPath.restRadius, accuracy: 1e-9)
                XCTAssertEqual(ten.segmentIndex(forRotation: -f.localAngle), newWinner, "stop \(stopAt) t \(t)")
            }
            let final = playback.frame(at: .infinity, stop: plan)
            XCTAssertEqual(final.wheelAngle, plan.newTarget, accuracy: 1e-9)
            XCTAssertEqual(ten.segmentIndex(forRotation: final.wheelAngle), newWinner)
            let stopStrikes = playback.strikes(stop: plan).map { $0.time }
            XCTAssertEqual(stopStrikes.count, 2)
            XCTAssertEqual(stopStrikes[0], stopAt + 0.3, accuracy: 1e-9)
            XCTAssertEqual(stopStrikes[1], stopAt + 0.5, accuracy: 1e-9)
            XCTAssertTrue(playback.strikes(stop: plan).allSatisfy { $0.time <= plan.endTime })
        }
    }

    // MARK: Reduce Motion

    func testReduceMotionOnlyFadesTheSeatedBallInAsTheWheelStops() {
        let ten = WheelGeometry(segmentCount: 10)
        let end = ten.targetRotation(landingOn: 7, from: 0, fullTurns: 1)!
        let path = BallPath(seed: 3, geometry: ten, wheelStart: 0, wheelEnd: end)!
        let playback = BallPlayback(path: path, reduceMotion: true)
        let fadeStart = BallPath.duration - BallPath.reduceMotionFadeIn
        XCTAssertEqual(BallPath.reduceMotionFadeIn, 0.25)
        for t in stride(from: 0.0, through: BallPath.duration, by: 0.01) {
            let f = playback.frame(at: t)
            // No orbit, no hops: always seated in the winner, hidden until the fade.
            XCTAssertEqual(f.radius, BallPath.restRadius)
            XCTAssertEqual(f.localAngle, ten.segments[7].midAngle)
            XCTAssertEqual(f.wheelAngle, path.wheelAngle(at: t), accuracy: 1e-9)
            if t <= fadeStart { XCTAssertEqual(f.opacity, 0, "t \(t)") }
        }
        XCTAssertEqual(playback.frame(at: fadeStart + 0.125).opacity, 0.5, accuracy: 1e-9)
        XCTAssertEqual(playback.frame(at: BallPath.duration).opacity, 1)
        XCTAssertTrue(playback.strikes().isEmpty)

        // Stopped early: the fade ends with the stop plan.
        var rng = SeededRandomNumberGenerator(seed: 9)
        let plan = SpinStopPlan.make(motion: path.motion, start: 0, oldTarget: end, elapsed: 2, geometry: ten, using: &rng)!
        XCTAssertEqual(playback.frame(at: plan.endTime - 0.3, stop: plan).opacity, 0)
        XCTAssertEqual(playback.frame(at: plan.endTime - 0.125, stop: plan).opacity, 0.5, accuracy: 1e-9)
        let f = playback.frame(at: plan.endTime, stop: plan)
        XCTAssertEqual(f.opacity, 1)
        XCTAssertEqual(ten.segmentIndex(forRotation: -f.localAngle), ten.segmentIndex(forRotation: plan.newTarget))
        XCTAssertTrue(playback.strikes(stop: plan).isEmpty)
    }

    // MARK: Haptics and sound

    func testStrikesFollowTheBallDropClip() {
        let ten = WheelGeometry(segmentCount: 10)
        let path = BallPath(seed: 1, geometry: ten, wheelStart: 0, wheelEnd: ten.targetRotation(landingOn: 2, from: 0, fullTurns: 6)!)!
        let strikes = BallPlayback(path: path, reduceMotion: false).strikes()
        XCTAssertEqual(strikes.map { $0.time }, BallPath.hopLandings)
        XCTAssertEqual(strikes.map { $0.time }, [4.900, 5.464, 5.900])
        XCTAssertEqual(strikes.map { $0.intensity }, strikes.map { $0.intensity }.sorted(by: >))
        // Each strike is a ground contact of the drawn ball (arc ends, or the drop landing on the fret).
        let playback = BallPlayback(path: path, reduceMotion: false)
        for s in strikes {
            let r = playback.interpolated(at: s.time).radius
            XCTAssertLessThanOrEqual(r, BallPath.dropEndRadius + 0.002, "strike \(s.time)")
        }
        let events = RouletteViewModel.hapticEvents(ticks: [0.1, 4.0, 5.0], strikes: strikes)
        XCTAssertEqual(events.map { $0.time }, [0.1, 4.0, 4.9, 5.0, 5.464, 5.9])
        XCTAssertEqual(events[2].event, .strike(1.0))
        XCTAssertEqual(SpinAudio.ballDropResource, "ball-drop")
    }

    func testBallDropSoundBundledAndNonEmpty() throws {
        let url = try XCTUnwrap(
            Bundle.main.url(forResource: SpinAudio.ballDropResource, withExtension: "m4a"),
            "ball-drop.m4a must be bundled in MovieRouletteTuesday.app"
        )
        let data = try Data(contentsOf: url)
        XCTAssertGreaterThan(data.count, 0, "ball-drop.m4a must not be empty")
    }

    // MARK: Holiday switch, labels

    func testWheelATakesOverAfterTheHolidaySkin() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }
        XCTAssertEqual(WheelStyle.resolve(day(2026, 12, 10), calendar: cal), .classic)
        XCTAssertTrue(HolidaySeason.isActive(day(2026, 12, 30, 23, 59), calendar: cal))
        XCTAssertFalse(HolidaySeason.isActive(day(2026, 12, 31, 0, 0), calendar: cal))
        XCTAssertEqual(WheelStyle.resolve(day(2027, 1, 1, 23, 59), calendar: cal), .classic)
        XCTAssertFalse(HolidaySeason.isActive(day(2027, 1, 1, 23, 59), calendar: cal))
        XCTAssertEqual(WheelStyle.resolve(day(2027, 1, 2, 0, 0), calendar: cal), .wheelA)
        XCTAssertFalse(HolidaySeason.isActive(day(2027, 1, 2, 0, 0), calendar: cal))
        XCTAssertEqual(WheelStyle.resolve(day(2027, 6, 1), calendar: cal), .wheelA)
    }

    func testLabelsStayUpright() {
        XCTAssertFalse(WheelATheme.labelIsFlipped(screenAngle: 0))
        XCTAssertFalse(WheelATheme.labelIsFlipped(screenAngle: 90))
        XCTAssertTrue(WheelATheme.labelIsFlipped(screenAngle: 91))
        XCTAssertTrue(WheelATheme.labelIsFlipped(screenAngle: 269))
        XCTAssertFalse(WheelATheme.labelIsFlipped(screenAngle: 270))
        XCTAssertTrue(WheelATheme.labelIsFlipped(screenAngle: -180))
        XCTAssertTrue(WheelATheme.labelIsFlipped(screenAngle: 3 * 360 + 180))
        XCTAssertEqual(WheelATheme.labelText("Love Hurts"), "Love\nHurts")
        XCTAssertEqual(WheelATheme.labelText("Listeners"), "Listeners")
        XCTAssertEqual(WheelATheme.labelText("Sci-Fi"), "Sci-Fi")
    }

    // MARK: Static art

    /// Renders `wheel-static-A-{light,dark}-{512,1024}[-nolabels].png` from the app's Wheel A view.
    /// Set `TEST_RUNNER_MRT_WHEEL_ART_DIR` to keep the files.
    @MainActor
    func testStaticWheelArt() async throws {
        let url = Bundle.main.url(forResource: "movies", withExtension: "json")!
        let catalog = try await FileCatalogSource(fileURL: url).loadCatalog()
        let dir = ProcessInfo.processInfo.environment["MRT_WHEEL_ART_DIR"].map { URL(fileURLWithPath: $0) }
        for dark in [false, true] {
            for px in WheelAStaticArt.sizes {
                var data: [Bool: Data] = [:]
                for labels in [true, false] {
                    let image = try XCTUnwrap(WheelAStaticArt.image(categories: catalog.categories, dark: dark,
                                                                    pixels: px, labels: labels))
                    let cg = try XCTUnwrap(image.cgImage)
                    XCTAssertEqual(cg.width, px); XCTAssertEqual(cg.height, px)
                    // Opaque wheel, transparent corners.
                    XCTAssertEqual(alpha(cg, x: px / 2, y: px / 2), 255)
                    XCTAssertEqual(alpha(cg, x: 1, y: 1), 0)
                    data[labels] = try XCTUnwrap(image.pngData())
                    if let dir {
                        try data[labels]!.write(to: dir.appendingPathComponent(
                            WheelAStaticArt.fileName(dark: dark, pixels: px, labels: labels)))
                    }
                }
                // The label-free art really drops the labels.
                XCTAssertNotEqual(data[true], data[false])
            }
        }
        XCTAssertEqual(WheelAStaticArt.fileName(dark: false, pixels: 512), "wheel-static-A-light-512.png")
        XCTAssertEqual(WheelAStaticArt.fileName(dark: true, pixels: 1024, labels: false),
                       "wheel-static-A-dark-1024-nolabels.png")
    }

    private func alpha(_ cg: CGImage, x: Int, y: Int) -> UInt8 {
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        return px[3]
    }
}
