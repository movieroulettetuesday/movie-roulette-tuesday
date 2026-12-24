import XCTest
import MRTCore
import MRTShared
@testable import MovieRouletteTuesdayTV

/// Holiday skin on Apple TV. Mirrors iOS HolidayTests.testResumeClearsStaleLowPowerAndRestartsAnimations
/// (tvOS has no Low Power Mode, so only the restart half applies).
final class TVHolidayTests: XCTestCase {
    /// 1.1.1 freeze: the pausable snow and wheel-light timelines could stay paused after the app came
    /// back from the background. Every resume must change the token the views use as their identity.
    func testResumeRestartsAnimations() {
        var motion = HolidayMotion()
        let first = motion.resumeCount
        motion.resume()
        XCTAssertNotEqual(motion.resumeCount, first, "timelines must be rebuilt on every resume")
        let second = motion.resumeCount
        motion.resume()
        XCTAssertNotEqual(motion.resumeCount, second, "and on every later resume too")
        XCTAssertTrue(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: false).animate)
        XCTAssertFalse(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: true).animate)
    }

    func testWheelStyleCutoff() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
        }
        XCTAssertEqual(WheelStyle.resolve(date: day(2026, 12, 17), calendar: cal), .classic)
        XCTAssertEqual(WheelStyle.resolve(date: day(2027, 1, 1), calendar: cal), .classic)
        XCTAssertEqual(WheelStyle.resolve(date: day(2027, 1, 2), calendar: cal), .wheelA)
        XCTAssertEqual(WheelStyle.resolve(date: day(2027, 6, 15), calendar: cal), .wheelA)
    }

    func testBallDropSoundBundledInTVApp() throws {
        let url = try XCTUnwrap(
            Bundle.main.url(forResource: "ball-drop", withExtension: "m4a"),
            "ball-drop.m4a must be bundled in MovieRouletteTuesdayTV.app"
        )
        let data = try Data(contentsOf: url)
        XCTAssertGreaterThan(data.count, 0, "ball-drop.m4a must not be empty")
    }

    @MainActor
    func testWheelASpinScriptsBallToWinningPocket() async {
        let suite = "TVWheelATest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: AppSettings.tickSound)
        defer { defaults.removePersistentDomain(forName: suite) }

        let history = SpinHistoryStore(fileStore: nil)
        let model = RouletteViewModel(
            catalogSource: BundleCatalogSource(resourceName: "movies"),
            history: history,
            settings: defaults
        )
        model.wheelA = true
        await model.load()
        if case .loaded = model.loadState {} else { XCTFail("Expected .loaded state") }

        model.spin()
        guard let ball = model.ballSpin, let categories = model.catalog?.categories else {
            return XCTFail("Wheel A spin must produce a BallSpin")
        }
        let end = ball.playback.frame(at: .infinity, stop: nil)
        let idx = model.geometry.segmentIndex(forRotation: -end.localAngle)
        XCTAssertTrue(categories.indices.contains(idx))
        XCTAssertTrue(end.radius > 0 && end.radius < 1, "ball settles inside a pocket")
        model.cancelSpin()
    }
}
