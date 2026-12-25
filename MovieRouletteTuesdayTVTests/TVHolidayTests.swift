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

/// Valentine's Day 2027 theme on Apple TV (Feb 7-15, 2027, inclusive).
final class TVValentinesThemeTests: XCTestCase {
    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12, tz: String = "America/New_York") -> (Date, Calendar) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tz)!
        return (cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!, cal)
    }

    func testWindowIsFebruarySeventhThroughFifteenth2027() {
        let cases: [(Int, Int, Int, Bool)] = [
            (2027, 2, 1, false), (2027, 2, 6, false), (2027, 2, 7, true), (2027, 2, 10, true),
            (2027, 2, 14, true), (2027, 2, 15, true), (2027, 2, 16, false), (2027, 2, 28, false),
            (2026, 2, 7, false), (2026, 2, 14, false), (2028, 2, 14, false), (2028, 2, 7, false),
            (2027, 1, 7, false), (2027, 3, 7, false),
        ]
        for (y, m, d, expected) in cases {
            let (dt, cal) = date(y, m, d)
            XCTAssertEqual(ValentinesSeason.isActive(dt, calendar: cal), expected, "\(y)-\(m)-\(d)")
        }
    }

    func testWindowUsesLocalMidnight() {
        let (start, cal) = date(2027, 2, 7, hour: 0)
        XCTAssertTrue(ValentinesSeason.isActive(start, calendar: cal))
        XCTAssertFalse(ValentinesSeason.isActive(start.addingTimeInterval(-1), calendar: cal))
        let (end, cal2) = date(2027, 2, 16, hour: 0)
        XCTAssertFalse(ValentinesSeason.isActive(end, calendar: cal2))
        XCTAssertTrue(ValentinesSeason.isActive(end.addingTimeInterval(-1), calendar: cal2))
    }

    func testNoOverlapWithDecemberHolidaySeason() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        var day = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
        let last = cal.date(from: DateComponents(year: 2028, month: 3, day: 1, hour: 12))!
        while day < last {
            if ValentinesSeason.isActive(day, calendar: cal) {
                XCTAssertFalse(HolidaySeason.isActive(day, calendar: cal), "\(day)")
                XCTAssertEqual(WheelStyle.resolve(date: day, calendar: cal), .wheelA, "Valentine's goes on Wheel A")
            }
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
    }

    func testApprovedTokens() {
        XCTAssertEqual(ValentinesPalette.backgroundHexes(dark: false), ["#FEF9F7", "#F1E0DE"])
        XCTAssertEqual(ValentinesPalette.backgroundHexes(dark: true), ["#100C0F", "#2E0B0F"])
        XCTAssertEqual(ValentinesPalette.accentHex(dark: false), "#9B3A50")
        XCTAssertEqual(ValentinesPalette.accentHex(dark: true), "#A7425A")
        XCTAssertEqual(ValentinesPalette.velvet, "#6E2A3A")
        XCTAssertEqual(ValentinesPalette.rimStops, ["#441A24", "#551F2C", "#662735", "#732B3C"])
        XCTAssertEqual(ValentinesPalette.badgeOutline, "#C9A46A")
        XCTAssertEqual(ValentinesPalette.chipFillLight, "#F7E3E6")
        XCTAssertEqual(ValentinesPalette.chipTextLight, "#69273A")

        let light = WheelATheme.valentines(dark: false)
        XCTAssertEqual(light.metal, "#BB8F45")
        XCTAssertEqual(light.pointer, "#E1C18B")
        XCTAssertEqual(light.rimStops, ValentinesPalette.rimStops)
        let dark = WheelATheme.valentines(dark: true)
        XCTAssertEqual(dark.metal, "#CDA155")
        XCTAssertEqual(dark.pointer, "#E7CB96")
        XCTAssertEqual(dark.metalHighlight, "#F6E6C4")
        XCTAssertEqual(dark.rimStops, ValentinesPalette.rimStops)
    }

    func testWheelAKeepsSlicesTrackAndBallUnchanged() {
        for dark in [false, true] {
            let base = WheelATheme.forDarkMode(dark)
            let theme = WheelATheme.valentines(dark: dark)
            XCTAssertEqual(theme.trackOuter, base.trackOuter)
            XCTAssertEqual(theme.trackInner, base.trackInner)
            XCTAssertEqual(theme.shadowOpacity, base.shadowOpacity)
            XCTAssertNotEqual(theme.pointer, base.pointer)
        }
        XCTAssertTrue(WheelATheme.light.rimStops.isEmpty)
        XCTAssertTrue(WheelATheme.dark.rimStops.isEmpty)
        XCTAssertEqual(WheelATheme.label, "#14181A")
        XCTAssertEqual(WheelATheme.ball, "#F5F2EA")
    }
}
