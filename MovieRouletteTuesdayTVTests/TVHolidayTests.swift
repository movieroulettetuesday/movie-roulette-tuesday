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

/// All eight 2027 holiday windows on Apple TV, including Christmas (Dec 1–30) and New Year.
final class TVSeasonalHolidayTests: XCTestCase {
    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12, minute: Int = 0,
                      tz: String = "America/New_York") -> (Date, Calendar) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tz)!
        return (cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour, minute: minute))!, cal)
    }

    private func holiday(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> SeasonalHoliday? {
        let (dt, cal) = date(y, m, d, hour: hour)
        return SeasonalCalendar.holiday(on: dt, calendar: cal)
    }

    func testInclusiveStartAndEndBoundaries() {
        let cases: [(SeasonalHoliday, Int, Int, Int, Int, Int, Int)] = [
            (.christmas, 2026, 12, 1, 2026, 12, 30),
            (.christmas, 2027, 12, 1, 2027, 12, 30),
            (.newYear, 2026, 12, 31, 2027, 1, 2),
            (.newYear, 2027, 12, 31, 2028, 1, 2),
            (.valentines, 2027, 2, 7, 2027, 2, 15),
            (.stPatricks, 2027, 3, 14, 2027, 3, 18),
            (.easter, 2027, 3, 21, 2027, 3, 29),
            (.independenceDay, 2027, 6, 28, 2027, 7, 5),
            (.halloween, 2027, 10, 17, 2027, 11, 1),
            (.thanksgiving, 2027, 11, 19, 2027, 11, 28),
        ]
        for (expected, y0, m0, d0, y1, m1, d1) in cases {
            XCTAssertEqual(holiday(y0, m0, d0), expected, "start \(expected)")
            XCTAssertEqual(holiday(y1, m1, d1), expected, "end \(expected)")
        }
    }

    func testDayBeforeAndDayAfterAreOff() {
        XCTAssertNil(holiday(2026, 11, 30))
        XCTAssertEqual(holiday(2026, 12, 1), .christmas)
        XCTAssertEqual(holiday(2026, 12, 30), .christmas)
        XCTAssertEqual(holiday(2026, 12, 31), .newYear)
        XCTAssertEqual(holiday(2027, 1, 2), .newYear)
        XCTAssertNil(holiday(2027, 1, 3))

        XCTAssertNil(holiday(2027, 2, 6))
        XCTAssertEqual(holiday(2027, 2, 7), .valentines)
        XCTAssertEqual(holiday(2027, 2, 15), .valentines)
        XCTAssertNil(holiday(2027, 2, 16))

        XCTAssertNil(holiday(2027, 3, 13))
        XCTAssertEqual(holiday(2027, 3, 14), .stPatricks)
        XCTAssertEqual(holiday(2027, 3, 18), .stPatricks)
        XCTAssertNil(holiday(2027, 3, 19))
        XCTAssertNil(holiday(2027, 3, 20))
        XCTAssertEqual(holiday(2027, 3, 21), .easter)
        XCTAssertEqual(holiday(2027, 3, 29), .easter)
        XCTAssertNil(holiday(2027, 3, 30))

        XCTAssertNil(holiday(2027, 6, 27))
        XCTAssertEqual(holiday(2027, 6, 28), .independenceDay)
        XCTAssertEqual(holiday(2027, 7, 5), .independenceDay)
        XCTAssertNil(holiday(2027, 7, 6))

        XCTAssertNil(holiday(2027, 10, 16))
        XCTAssertEqual(holiday(2027, 10, 17), .halloween)
        XCTAssertEqual(holiday(2027, 11, 1), .halloween)
        XCTAssertNil(holiday(2027, 11, 2))

        XCTAssertNil(holiday(2027, 11, 18))
        XCTAssertEqual(holiday(2027, 11, 19), .thanksgiving)
        XCTAssertEqual(holiday(2027, 11, 28), .thanksgiving)
        XCTAssertNil(holiday(2027, 11, 29))

        XCTAssertEqual(holiday(2027, 12, 30), .christmas)
        XCTAssertEqual(holiday(2027, 12, 31), .newYear)
        XCTAssertEqual(holiday(2028, 1, 2), .newYear)
        XCTAssertNil(holiday(2028, 1, 3))
    }

    func testNoOverlapAcrossAllEightHolidays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        var day = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
        let last = cal.date(from: DateComponents(year: 2028, month: 1, day: 10, hour: 12))!
        var seen: [SeasonalHoliday: Int] = [:]
        while day < last {
            if let holiday = SeasonalCalendar.holiday(on: day, calendar: cal) {
                seen[holiday, default: 0] += 1
                for other in SeasonalHoliday.allCases where other != holiday {
                    XCTAssertFalse(SeasonalCalendar.isActive(other, on: day, calendar: cal),
                                   "\(holiday) overlapped \(other) on \(day)")
                }
            }
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        XCTAssertEqual(seen[.christmas], 60, "Dec 1–30 in 2026 and 2027")
        XCTAssertEqual(seen[.newYear], 6, "two Dec 31–Jan 2 windows")
        XCTAssertEqual(seen[.valentines], 9)
        XCTAssertEqual(seen[.stPatricks], 5)
        XCTAssertEqual(seen[.easter], 9)
        XCTAssertEqual(seen[.independenceDay], 8)
        XCTAssertEqual(seen[.halloween], 16)
        XCTAssertEqual(seen[.thanksgiving], 10)

        XCTAssertEqual(holiday(2026, 12, 30), .christmas)
        XCTAssertEqual(holiday(2026, 12, 31), .newYear)
        XCTAssertEqual(holiday(2027, 3, 18), .stPatricks)
        XCTAssertEqual(holiday(2027, 3, 21), .easter)
        XCTAssertNil(holiday(2027, 3, 19))
        XCTAssertNil(holiday(2027, 3, 20))
    }

    func testLocalMidnightTransitions() {
        assertMidnightWindow(.stPatricks, start: (2027, 3, 14), dayAfterEnd: (2027, 3, 19))
        assertMidnightWindow(.easter, start: (2027, 3, 21), dayAfterEnd: (2027, 3, 30))
        assertMidnightWindow(.independenceDay, start: (2027, 6, 28), dayAfterEnd: (2027, 7, 6))
        assertMidnightWindow(.halloween, start: (2027, 10, 17), dayAfterEnd: (2027, 11, 2))
        assertMidnightWindow(.thanksgiving, start: (2027, 11, 19), dayAfterEnd: (2027, 11, 29))
        assertMidnightWindow(.newYear, start: (2026, 12, 31), dayAfterEnd: (2027, 1, 3))
        assertMidnightWindow(.newYear, start: (2027, 12, 31), dayAfterEnd: (2028, 1, 3))
        assertMidnightWindow(.valentines, start: (2027, 2, 7), dayAfterEnd: (2027, 2, 16))
        assertMidnightWindow(.christmas, start: (2026, 12, 1), dayAfterEnd: (2026, 12, 31),
                             dayAfterHoliday: .newYear)

        // Same instant, different zones: Tokyo is already Mar 14 while New York is still Mar 13.
        let (tokyo, tcal) = date(2027, 3, 14, hour: 0, tz: "Asia/Tokyo")
        let (_, ny) = date(2027, 3, 14, hour: 0, tz: "America/New_York")
        XCTAssertEqual(SeasonalCalendar.holiday(on: tokyo, calendar: tcal), .stPatricks)
        XCTAssertNil(SeasonalCalendar.holiday(on: tokyo, calendar: ny))
    }

    func testApprovedDarkAndLightTokens() {
        assertPalette(.stPatricks, SeasonalTheme.stPatricks,
                      bgL: ["#F5F9F5", "#DCEBDD"], bgD: ["#0C1410", "#0E2A1C"],
                      accentL: "#1E6A43", accentD: "#237A4C", rim: "#1E5A3A",
                      metalL: "#C6A15B", metalD: "#D4B06A",
                      pointerL: "#D8B56A", pointerD: "#E2C27C",
                      badgeFillL: "#E7F3EA", badgeTextL: "#1B5A38",
                      badgeFillD: "#163024", badgeTextD: "#CDEBD6", outline: "#C6A15B",
                      chipFillL: "#E3F1E7", chipTextL: "#1B5A38",
                      chipFillD: "#163024", chipTextD: "#CDEBD6")
        assertPalette(.easter, SeasonalTheme.easter,
                      bgL: ["#FBF8FC", "#EDE4F3"], bgD: ["#120F16", "#2A1E36"],
                      accentL: "#6A4C8C", accentD: "#7A5A9C", rim: "#6B5688",
                      metalL: "#C9A86A", metalD: "#D8BA7C",
                      pointerL: "#DCC48A", pointerD: "#E6D09A",
                      badgeFillL: "#F3ECF7", badgeTextL: "#5C3F7A",
                      badgeFillD: "#2A2034", badgeTextD: "#E4D4F0", outline: "#C9A86A",
                      chipFillL: "#F0E7F5", chipTextL: "#5C3F7A",
                      chipFillD: "#2A2034", chipTextD: "#E4D4F0")
        assertPalette(.independenceDay, SeasonalTheme.independenceDay,
                      bgL: ["#F7F8FB", "#E4E8F1"], bgD: ["#0B0E14", "#121C30"],
                      accentL: "#A3333F", accentD: "#B23E4C", rim: "#1C3358",
                      metalL: "#C5CDD6", metalD: "#D5DCE3",
                      pointerL: "#D5DCE3", pointerD: "#E2E7EC",
                      badgeFillL: "#EEF1F7", badgeTextL: "#1E3A6E",
                      badgeFillD: "#1A2233", badgeTextD: "#D5DDF0", outline: "#B7C0CB",
                      chipFillL: "#E7EBF4", chipTextL: "#1E3A6E",
                      chipFillD: "#1A2233", chipTextD: "#D5DDF0")
        assertPalette(.halloween, SeasonalTheme.halloween,
                      bgL: ["#FBF7F2", "#F0E2D4"], bgD: ["#100C0A", "#2A140C"],
                      accentL: "#9A4516", accentD: "#B0561E", rim: "#D2651A",
                      metalL: "#C49A4A", metalD: "#D4AE5E",
                      pointerL: "#D8B56A", pointerD: "#E2C27C",
                      badgeFillL: "#F8EDE3", badgeTextL: "#8A3E12",
                      badgeFillD: "#2C1A12", badgeTextD: "#F3D2B4", outline: "#C49A4A",
                      chipFillL: "#F6E6D8", chipTextL: "#8A3E12",
                      chipFillD: "#2C1A12", chipTextD: "#F3D2B4")
        assertPalette(.thanksgiving, SeasonalTheme.thanksgiving,
                      bgL: ["#FBF7F1", "#F0E4D4"], bgD: ["#120E0B", "#2C1A10"],
                      accentL: "#8A3B2E", accentD: "#9C4A38", rim: "#7A2E32",
                      metalL: "#C4A05A", metalD: "#D4B26A",
                      pointerL: "#D8B56A", pointerD: "#E2C27C",
                      badgeFillL: "#F6EBDD", badgeTextL: "#7A3A28",
                      badgeFillD: "#2E1E16", badgeTextD: "#F0D2BC", outline: "#C4A05A",
                      chipFillL: "#F4E6D6", chipTextL: "#7A3A28",
                      chipFillD: "#2E1E16", chipTextD: "#F0D2BC")
        assertPalette(.newYear, SeasonalTheme.newYear,
                      bgL: ["#F8F7F4", "#E8E6DF"], bgD: ["#0A0C12", "#141A2A"],
                      accentL: "#24365F", accentD: "#314878", rim: "#1A2744",
                      metalL: "#D4B56A", metalD: "#E2C67E",
                      pointerL: "#E1C98A", pointerD: "#EBD6A0",
                      badgeFillL: "#F4F1E8", badgeTextL: "#24365F",
                      badgeFillD: "#1A2030", badgeTextD: "#F0E2B8", outline: "#CDB57A",
                      chipFillL: "#F1ECDD", chipTextL: "#24365F",
                      chipFillD: "#1A2030", chipTextD: "#F0E2B8")

        XCTAssertEqual(SeasonalTheme.palette(for: .valentines)?.rimHub, ValentinesPalette.velvet)
        XCTAssertEqual(ValentinesPalette.backgroundHexes(dark: true), ["#100C0F", "#2E0B0F"])
        XCTAssertNil(SeasonalTheme.palette(for: .christmas))
        XCTAssertNil(SeasonalTheme.wheelA(for: .christmas, dark: true))
    }

    func testWheelAKeepsSlicesTrackBallAndLabelsUnchanged() {
        let wheelAHolidays = SeasonalHoliday.allCases.filter(\.isWheelATheme)
        XCTAssertEqual(wheelAHolidays.count, 7)
        for holiday in wheelAHolidays {
            for dark in [false, true] {
                let base = WheelATheme.forDarkMode(dark)
                let theme = try! XCTUnwrap(SeasonalTheme.wheelA(for: holiday, dark: dark))
                XCTAssertEqual(theme.trackOuter, base.trackOuter, "\(holiday) track")
                XCTAssertEqual(theme.trackInner, base.trackInner, "\(holiday) track")
                XCTAssertEqual(theme.shadowOpacity, base.shadowOpacity, "\(holiday) shadow")
                XCTAssertNotEqual(theme.pointer, base.pointer, "\(holiday) pointer")
                XCTAssertTrue(theme.rimStops.isEmpty || holiday == .valentines, "\(holiday) rim stops")
            }
        }
        XCTAssertEqual(WheelATheme.label, "#14181A")
        XCTAssertEqual(WheelATheme.ball, "#F5F2EA")
        XCTAssertEqual(CategoryPalette.hex(forCategoryId: "cat-prestige"), "#9086A1")
        XCTAssertTrue(WheelATheme.light.rimStops.isEmpty)
        XCTAssertTrue(WheelATheme.dark.rimStops.isEmpty)
    }

    func testWheelAHolidayGoesOnWheelAAfterCutover() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let (jan2, _) = date(2027, 1, 2)
        XCTAssertEqual(SeasonalCalendar.wheelAHoliday(on: jan2, calendar: cal), .newYear)
        XCTAssertEqual(WheelStyle.resolve(date: jan2, calendar: cal), .wheelA)
        let (dec31, _) = date(2026, 12, 31)
        XCTAssertEqual(SeasonalCalendar.holiday(on: dec31, calendar: cal), .newYear)
        XCTAssertEqual(WheelStyle.resolve(date: dec31, calendar: cal), .classic)
        let (patrick, _) = date(2027, 3, 16)
        XCTAssertEqual(WheelStyle.resolve(date: patrick, calendar: cal), .wheelA)
    }

    func testDecemberWinterSkinRunsDecemberFirstThroughThirtieth() {
        let (dec1, cal1) = date(2026, 12, 1)
        XCTAssertTrue(HolidaySeason.isActive(dec1, calendar: cal1), "winter skin starts Dec 1")
        let (dec30, cal30) = date(2026, 12, 30)
        XCTAssertTrue(HolidaySeason.isActive(dec30, calendar: cal30), "winter skin stays on Dec 30")
        XCTAssertEqual(SeasonalCalendar.holiday(on: dec30, calendar: cal30), .christmas)

        for (y, m, d) in [(2026, 12, 31), (2027, 1, 1), (2027, 1, 2),
                          (2027, 12, 31), (2028, 1, 1), (2028, 1, 2)] {
            let (dt, cal) = date(y, m, d)
            XCTAssertFalse(HolidaySeason.isActive(dt, calendar: cal),
                           "winter skin is off on \(y)-\(m)-\(d)")
            XCTAssertEqual(SeasonalCalendar.holiday(on: dt, calendar: cal), .newYear,
                           "New Year owns \(y)-\(m)-\(d)")
            let skin = HolidaySkin.resolve(inSeason: HolidaySeason.isActive(dt, calendar: cal),
                                           themeOn: true, reduceMotion: false)
            XCTAssertFalse(skin.active, "snow, wheel lights, and holly stay off on \(y)-\(m)-\(d)")
            XCTAssertFalse(skin.animate)
        }

        let (jan2, calJan2) = date(2027, 1, 2)
        XCTAssertEqual(WheelStyle.resolve(date: jan2, calendar: calJan2), .wheelA)
        XCTAssertEqual(SeasonalCalendar.wheelAHoliday(on: jan2, calendar: calJan2), .newYear)

        XCTAssertTrue(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: true).active)
        XCTAssertFalse(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: true).animate,
                       "Reduce Motion keeps holiday accents static")
    }

    func testDecemberWinterSkinUsesLocalMidnight() {
        let (start, cal) = date(2026, 12, 1, hour: 0)
        XCTAssertTrue(HolidaySeason.isActive(start, calendar: cal))
        XCTAssertFalse(HolidaySeason.isActive(start.addingTimeInterval(-1), calendar: cal))
        let (end, cal2) = date(2026, 12, 31, hour: 0)
        XCTAssertFalse(HolidaySeason.isActive(end, calendar: cal2), "Dec 31 midnight ends the winter skin")
        XCTAssertTrue(HolidaySeason.isActive(end.addingTimeInterval(-1), calendar: cal2), "last second of Dec 30")
        XCTAssertEqual(SeasonalCalendar.holiday(on: end, calendar: cal2), .newYear)
    }

    private func assertMidnightWindow(_ holiday: SeasonalHoliday,
                                      start: (Int, Int, Int),
                                      dayAfterEnd: (Int, Int, Int),
                                      dayAfterHoliday: SeasonalHoliday? = nil) {
        let (startDate, cal) = date(start.0, start.1, start.2, hour: 0)
        XCTAssertEqual(SeasonalCalendar.holiday(on: startDate, calendar: cal), holiday, "\(holiday) start midnight")
        XCTAssertNotEqual(SeasonalCalendar.holiday(on: startDate.addingTimeInterval(-1), calendar: cal), holiday,
                          "\(holiday) second before start")
        let (endMidnight, cal2) = date(dayAfterEnd.0, dayAfterEnd.1, dayAfterEnd.2, hour: 0)
        if let dayAfterHoliday {
            XCTAssertEqual(SeasonalCalendar.holiday(on: endMidnight, calendar: cal2), dayAfterHoliday)
        } else {
            XCTAssertNotEqual(SeasonalCalendar.holiday(on: endMidnight, calendar: cal2), holiday,
                              "\(holiday) day after end")
        }
        XCTAssertEqual(SeasonalCalendar.holiday(on: endMidnight.addingTimeInterval(-1), calendar: cal2), holiday,
                       "\(holiday) last second")
    }

    private func assertPalette(_ holiday: SeasonalHoliday, _ palette: SeasonalPalette,
                               bgL: [String], bgD: [String],
                               accentL: String, accentD: String, rim: String,
                               metalL: String, metalD: String,
                               pointerL: String, pointerD: String,
                               badgeFillL: String, badgeTextL: String,
                               badgeFillD: String, badgeTextD: String, outline: String,
                               chipFillL: String, chipTextL: String,
                               chipFillD: String, chipTextD: String) {
        XCTAssertEqual(SeasonalTheme.palette(for: holiday), palette)
        XCTAssertEqual(palette.backgroundHexes(dark: false), bgL)
        XCTAssertEqual(palette.backgroundHexes(dark: true), bgD)
        XCTAssertEqual(palette.accentHex(dark: false), accentL)
        XCTAssertEqual(palette.accentHex(dark: true), accentD)
        XCTAssertEqual(palette.rimHub, rim)
        XCTAssertEqual(palette.metalHex(dark: false), metalL)
        XCTAssertEqual(palette.metalHex(dark: true), metalD)
        XCTAssertEqual(palette.pointerHex(dark: false), pointerL)
        XCTAssertEqual(palette.pointerHex(dark: true), pointerD)
        XCTAssertEqual(palette.badgeFillLight, badgeFillL)
        XCTAssertEqual(palette.badgeTextLight, badgeTextL)
        XCTAssertEqual(palette.badgeFillDark, badgeFillD)
        XCTAssertEqual(palette.badgeTextDark, badgeTextD)
        XCTAssertEqual(palette.badgeOutline, outline)
        XCTAssertEqual(palette.chipFillLight, chipFillL)
        XCTAssertEqual(palette.chipTextLight, chipTextL)
        XCTAssertEqual(palette.chipFillDark, chipFillD)
        XCTAssertEqual(palette.chipTextDark, chipTextD)

        let light = try! XCTUnwrap(SeasonalTheme.wheelA(for: holiday, dark: false))
        XCTAssertEqual(light.metal, metalL)
        XCTAssertEqual(light.pointer, pointerL)
        let dark = try! XCTUnwrap(SeasonalTheme.wheelA(for: holiday, dark: true))
        XCTAssertEqual(dark.metal, metalD)
        XCTAssertEqual(dark.pointer, pointerD)
        XCTAssertEqual(light.rimInner, SeasonalTheme.walnutShifted(to: rim).rimInner)
        XCTAssertEqual(dark.hubOuter, SeasonalTheme.walnutShifted(to: rim).hubOuter)
    }
}
