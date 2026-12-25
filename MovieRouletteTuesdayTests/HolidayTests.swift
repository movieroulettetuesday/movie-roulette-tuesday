import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore

final class HolidayTests: XCTestCase {
    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12, tz: String = "America/New_York") -> (Date, Calendar) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tz)!
        return (cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!, cal)
    }

    func testSeasonRunsDecemberFirstThroughDecemberThirtieth() {
        let cases: [(Int, Int, Int, Bool)] = [
            (2026, 11, 30, false), (2026, 12, 1, true), (2026, 12, 25, true), (2026, 12, 30, true),
            (2026, 12, 31, false), (2027, 1, 1, false), (2027, 1, 2, false), (2028, 2, 29, false),
            (2026, 7, 4, false),
        ]
        for (y, m, d, expected) in cases {
            let (dt, cal) = date(y, m, d)
            XCTAssertEqual(HolidaySeason.isActive(dt, calendar: cal), expected, "\(y)-\(m)-\(d)")
        }
    }

    func testSeasonUsesLocalMidnight() {
        let (start, cal) = date(2026, 12, 1, hour: 0)
        XCTAssertTrue(HolidaySeason.isActive(start, calendar: cal))
        XCTAssertFalse(HolidaySeason.isActive(start.addingTimeInterval(-1), calendar: cal))
        let (end, cal2) = date(2026, 12, 31, hour: 0)
        XCTAssertFalse(HolidaySeason.isActive(end, calendar: cal2))
        XCTAssertTrue(HolidaySeason.isActive(end.addingTimeInterval(-1), calendar: cal2))
        XCTAssertTrue(SeasonalTheme.newYear.isActive(end, calendar: cal2), "New Year starts as the winter skin ends")
        // Same instant, different zones: Tokyo is already in December.
        let (tokyo, tcal) = date(2026, 12, 1, hour: 0, tz: "Asia/Tokyo")
        XCTAssertTrue(HolidaySeason.isActive(tokyo, calendar: tcal))
        XCTAssertFalse(HolidaySeason.isActive(tokyo, calendar: cal))
    }

    func testSeasonYearNamesDecember() {
        let (dec, cal) = date(2026, 12, 20)
        XCTAssertEqual(HolidaySeason.seasonYear(dec, calendar: cal), 2026)
        let (jan, cal2) = date(2027, 1, 1)
        XCTAssertEqual(HolidaySeason.seasonYear(jan, calendar: cal2), 2026)
        let (march, cal3) = date(2027, 3, 1)
        XCTAssertEqual(HolidaySeason.seasonYear(march, calendar: cal3), 2026)
    }

    func testIconPromptOffersOncePerSeasonAndAsksToRevertOnce() {
        func next(inSeason: Bool, holiday: Bool, theme: Bool = true, offered: Int = 0, asked: Int = 0, supports: Bool = true) -> HolidayIconPrompt? {
            HolidayIconPrompt.next(inSeason: inSeason, seasonYear: 2026, usingHolidayIcon: holiday, themeOn: theme,
                                   offeredYear: offered, revertAskedYear: asked, supportsIcons: supports)
        }
        XCTAssertEqual(next(inSeason: true, holiday: false), .offerHolidayIcon)
        XCTAssertNil(next(inSeason: true, holiday: false, offered: 2026))
        XCTAssertEqual(next(inSeason: true, holiday: false, offered: 2025), .offerHolidayIcon)
        XCTAssertNil(next(inSeason: true, holiday: true))
        XCTAssertNil(next(inSeason: true, holiday: false, theme: false))
        XCTAssertEqual(next(inSeason: false, holiday: true), .offerClassicIcon)
        XCTAssertNil(next(inSeason: false, holiday: true, asked: 2026))
        XCTAssertNil(next(inSeason: false, holiday: false))
        XCTAssertNil(next(inSeason: true, holiday: false, supports: false))
    }

    /// Release first launch in December: onboarding wins, the icon offer waits until it's finished or skipped.
    func testIconOfferWaitsForOnboarding() {
        func prompt(pending: Bool, inSeason: Bool = true, holiday: Bool = false) -> HolidayIconPrompt? {
            HolidayIconPrompt.next(inSeason: inSeason, seasonYear: 2026, usingHolidayIcon: holiday, themeOn: true,
                                   offeredYear: 0, revertAskedYear: 0, supportsIcons: true, onboardingPending: pending)
        }
        XCTAssertNil(prompt(pending: true))
        XCTAssertNil(prompt(pending: true, inSeason: false, holiday: true))
        XCTAssertEqual(prompt(pending: false), .offerHolidayIcon)
        XCTAssertEqual(prompt(pending: false, inSeason: false, holiday: true), .offerClassicIcon)

        var fresh = TasteLocalState()
        XCTAssertTrue(HolidayIconPrompt.onboardingPending(fresh, onboardingAllowed: true), "before existingUser is set")
        fresh.existingUser = false
        XCTAssertTrue(HolidayIconPrompt.onboardingPending(fresh, onboardingAllowed: true), "new install, onboarding showing")
        XCTAssertFalse(HolidayIconPrompt.onboardingPending(fresh, onboardingAllowed: false), "onboarding off (UI tests)")
        var skipped = fresh; skipped.onboardingDismissed = true
        XCTAssertFalse(HolidayIconPrompt.onboardingPending(skipped, onboardingAllowed: true))
        var done = fresh; done.onboarded = true
        XCTAssertFalse(HolidayIconPrompt.onboardingPending(done, onboardingAllowed: true))
        var existing = TasteLocalState(); existing.existingUser = true
        XCTAssertFalse(HolidayIconPrompt.onboardingPending(existing, onboardingAllowed: true), "existing users get a card, not the cover")
    }

    func testSkinIsStillUnderReduceMotionOrLowPower() {
        XCTAssertEqual(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: false, lowPower: false), HolidaySkin(active: true, animate: true))
        XCTAssertEqual(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: true, lowPower: false), HolidaySkin(active: true, animate: false))
        XCTAssertEqual(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: false, lowPower: true), HolidaySkin(active: true, animate: false))
        XCTAssertEqual(HolidaySkin.resolve(inSeason: true, themeOn: false, reduceMotion: false, lowPower: false), .off)
        XCTAssertEqual(HolidaySkin.resolve(inSeason: false, themeOn: true, reduceMotion: false, lowPower: false), .off)
    }

    func testLightsMatchAndroid() {
        XCTAssertEqual(HolidayLights.angles().count, 24)
        XCTAssertEqual(HolidayLights.angles()[6], 90, accuracy: 1e-9)
        XCTAssertEqual(HolidayLights.brightness(0, phase: 0), 0.35, accuracy: 1e-9)
        XCTAssertEqual(HolidayLights.brightness(0, phase: 0.5), 1.0, accuracy: 1e-9)
        XCTAssertEqual(HolidayLights.brightness(1, phase: 0), 1.0, accuracy: 1e-9)
        for i in 0..<24 { for k in 0..<20 {
            let b = HolidayLights.brightness(i, phase: Double(k) / 20)
            XCTAssert((0.35...1).contains(b))
        } }
    }

    func testSnowIsDeterministicCappedAndInBounds() {
        XCTAssertEqual(SnowField.flakes(), SnowField.flakes())
        XCTAssertEqual(SnowField.flakes().count, 36)
        XCTAssertEqual(SnowField.flakes(count: 500).count, 36)
        XCTAssertEqual(SnowField.flakes(count: -1).count, 0)
        // java.util.Random(1225).nextFloat() reference, so Android draws the same field.
        var rng = JavaRandom(seed: 0)
        XCTAssertEqual(rng.nextFloat(), 0.730967787, accuracy: 1e-6)
        for f in SnowField.flakes() {
            XCTAssert((1.2...3.4).contains(f.radius))
            for t in stride(from: 0.0, to: 1.0, by: 0.1) {
                let p = SnowField.position(f, t: t)
                XCTAssert((0..<1).contains(p.x) && (0..<1).contains(p.y))
            }
        }
    }

    /// 1.1.1 freeze: Low Power Mode flipped off while the app was suspended, the notification was missed,
    /// the stale flag kept the TimelineViews paused. Returning to the foreground must re-read it and restart.
    func testResumeClearsStaleLowPowerAndRestartsAnimations() {
        var motion = HolidayMotion(lowPower: true)
        XCTAssertFalse(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: false, lowPower: motion.lowPower).animate)
        let before = motion.resumeCount
        motion.resume(lowPowerNow: false)   // Low Power Mode went off while suspended
        XCTAssertFalse(motion.lowPower)
        XCTAssertNotEqual(motion.resumeCount, before, "timelines must be rebuilt on every resume")
        XCTAssertTrue(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: false, lowPower: motion.lowPower).animate)
        motion.resume(lowPowerNow: true)    // and it stays honest the other way
        XCTAssertFalse(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: false, lowPower: motion.lowPower).animate)
    }
}

/// Valentine's Day 2027 theme (Feb 7-15, 2027, inclusive).
final class ValentinesThemeTests: XCTestCase {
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
        // Same instant, different zones: Tokyo is already Feb 7 while New York is still Feb 6.
        let (tokyo, tcal) = date(2027, 2, 7, hour: 0, tz: "Asia/Tokyo")
        XCTAssertTrue(ValentinesSeason.isActive(tokyo, calendar: tcal))
        XCTAssertFalse(ValentinesSeason.isActive(tokyo, calendar: cal))
    }

    func testNoOverlapWithDecemberHolidaySeason() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        var day = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
        let last = cal.date(from: DateComponents(year: 2028, month: 3, day: 1, hour: 12))!
        while day < last {
            if ValentinesSeason.isActive(day, calendar: cal) {
                XCTAssertFalse(HolidaySeason.isActive(day, calendar: cal), "\(day)")
                XCTAssertEqual(WheelStyle.resolve(day, calendar: cal), .wheelA, "Valentine's goes on Wheel A")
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

/// The six remaining approved 2027 Wheel A holiday themes, plus shared plumbing with Valentine's.
final class SeasonalThemeTests: XCTestCase {
    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12, tz: String = "America/New_York") -> (Date, Calendar) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tz)!
        return (cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!, cal)
    }

    private struct Bound {
        let theme: SeasonalTheme
        let before: (Int, Int, Int)
        let start: (Int, Int, Int)
        let end: (Int, Int, Int)
        let after: (Int, Int, Int)
    }

    private let bounds: [Bound] = [
        Bound(theme: .stPatricks, before: (2027, 3, 13), start: (2027, 3, 14), end: (2027, 3, 18), after: (2027, 3, 19)),
        Bound(theme: .easter, before: (2027, 3, 20), start: (2027, 3, 21), end: (2027, 3, 29), after: (2027, 3, 30)),
        Bound(theme: .independenceDay, before: (2027, 6, 27), start: (2027, 6, 28), end: (2027, 7, 5), after: (2027, 7, 6)),
        Bound(theme: .halloween, before: (2027, 10, 16), start: (2027, 10, 17), end: (2027, 11, 1), after: (2027, 11, 2)),
        Bound(theme: .thanksgiving, before: (2027, 11, 18), start: (2027, 11, 19), end: (2027, 11, 28), after: (2027, 11, 29)),
        Bound(theme: .newYear, before: (2026, 12, 30), start: (2026, 12, 31), end: (2027, 1, 2), after: (2027, 1, 3)),
        Bound(theme: .newYear, before: (2027, 12, 30), start: (2027, 12, 31), end: (2028, 1, 2), after: (2028, 1, 3)),
        Bound(theme: .valentines, before: (2027, 2, 6), start: (2027, 2, 7), end: (2027, 2, 15), after: (2027, 2, 16)),
    ]

    func testInclusiveWindowsAndDayBeforeAfterOff() {
        for bound in bounds {
            for (ymd, expected) in [(bound.before, false), (bound.start, true), (bound.end, true), (bound.after, false)] {
                let (dt, cal) = date(ymd.0, ymd.1, ymd.2)
                XCTAssertEqual(bound.theme.isActive(dt, calendar: cal), expected,
                               "\(bound.theme) \(ymd.0)-\(ymd.1)-\(ymd.2)")
                XCTAssertEqual(SeasonalTheme.resolve(dt, calendar: cal) == bound.theme, expected,
                               "resolve \(bound.theme) \(ymd.0)-\(ymd.1)-\(ymd.2)")
            }
        }
        // Other years stay off.
        for theme in SeasonalTheme.allCases where theme != .newYear {
            let (dt, cal) = date(2026, theme.windows[0].start.month, theme.windows[0].start.day)
            XCTAssertFalse(theme.isActive(dt, calendar: cal), "\(theme) 2026")
            let (dt2, cal2) = date(2028, theme.windows[0].start.month, theme.windows[0].start.day)
            XCTAssertFalse(theme.isActive(dt2, calendar: cal2), "\(theme) 2028")
        }
    }

    func testWindowsUseLocalMidnight() {
        for bound in bounds {
            let (start, cal) = date(bound.start.0, bound.start.1, bound.start.2, hour: 0)
            XCTAssertTrue(bound.theme.isActive(start, calendar: cal), "\(bound.theme) start midnight")
            XCTAssertFalse(bound.theme.isActive(start.addingTimeInterval(-1), calendar: cal),
                           "\(bound.theme) second before start")
            let (after, cal2) = date(bound.after.0, bound.after.1, bound.after.2, hour: 0)
            XCTAssertFalse(bound.theme.isActive(after, calendar: cal2), "\(bound.theme) end+1 midnight")
            XCTAssertTrue(bound.theme.isActive(after.addingTimeInterval(-1), calendar: cal2),
                          "\(bound.theme) last second of window")
        }
        // Same instant, different zones: Tokyo is already St. Patrick's Day while New York is still Mar 13.
        let (tokyo, tcal) = date(2027, 3, 14, hour: 0, tz: "Asia/Tokyo")
        let (_, ny) = date(2027, 3, 14, hour: 0)
        XCTAssertTrue(SeasonalTheme.stPatricks.isActive(tokyo, calendar: tcal))
        XCTAssertFalse(SeasonalTheme.stPatricks.isActive(tokyo, calendar: ny))
    }

    func testNoOverlapAcrossAllEightHolidays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        var day = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12))!
        let last = cal.date(from: DateComponents(year: 2028, month: 1, day: 4, hour: 12))!
        while day < last {
            let seasonal = SeasonalTheme.allCases.filter { $0.isActive(day, calendar: cal) }
            XCTAssertLessThanOrEqual(seasonal.count, 1, "\(day) \(seasonal)")
            if let theme = seasonal.first {
                XCTAssertEqual(SeasonalTheme.resolve(day, calendar: cal), theme)
                XCTAssertFalse(HolidaySeason.isActive(day, calendar: cal),
                               "winter skin must be off whenever a Wheel A holiday is on: \(day)")
            }
            if HolidaySeason.isActive(day, calendar: cal) {
                XCTAssertNil(SeasonalTheme.resolve(day, calendar: cal), "\(day)")
            }
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }

        let (dec30, cal30) = date(2026, 12, 30)
        XCTAssertTrue(HolidaySeason.isActive(dec30, calendar: cal30), "Dec 30 is Christmas")
        XCTAssertFalse(SeasonalTheme.newYear.isActive(dec30, calendar: cal30), "Dec 30 is not New Year")
        XCTAssertNil(SeasonalTheme.resolve(dec30, calendar: cal30))

        let (dec31, cal31) = date(2026, 12, 31)
        XCTAssertFalse(HolidaySeason.isActive(dec31, calendar: cal31), "Dec 31 is not the winter skin")
        XCTAssertTrue(SeasonalTheme.newYear.isActive(dec31, calendar: cal31), "Dec 31 is New Year")
        XCTAssertEqual(SeasonalTheme.resolve(dec31, calendar: cal31), .newYear)

        let (jan1, calJan1) = date(2027, 1, 1)
        XCTAssertFalse(HolidaySeason.isActive(jan1, calendar: calJan1), "Jan 1 is not the winter skin")
        XCTAssertTrue(SeasonalTheme.newYear.isActive(jan1, calendar: calJan1), "Jan 1 is New Year")

        let (jan2, calJan2) = date(2027, 1, 2)
        XCTAssertTrue(SeasonalTheme.newYear.isActive(jan2, calendar: calJan2))
        XCTAssertFalse(HolidaySeason.isActive(jan2, calendar: calJan2), "Jan 2 is after Christmas")

        let (jan3, calJan3) = date(2027, 1, 3)
        XCTAssertFalse(HolidaySeason.isActive(jan3, calendar: calJan3))
        XCTAssertFalse(SeasonalTheme.newYear.isActive(jan3, calendar: calJan3))

        let (mar18, calMar18) = date(2027, 3, 18)
        XCTAssertTrue(SeasonalTheme.stPatricks.isActive(mar18, calendar: calMar18))
        XCTAssertFalse(SeasonalTheme.easter.isActive(mar18, calendar: calMar18))
        let (mar19, calMar19) = date(2027, 3, 19)
        XCTAssertNil(SeasonalTheme.resolve(mar19, calendar: calMar19), "gap between St. Patrick's and Easter")
        let (mar21, calMar21) = date(2027, 3, 21)
        XCTAssertTrue(SeasonalTheme.easter.isActive(mar21, calendar: calMar21))
        XCTAssertFalse(SeasonalTheme.stPatricks.isActive(mar21, calendar: calMar21))

        // Valentine's and the other Wheel A themes never land on a December Christmas Day.
        for theme in SeasonalTheme.allCases where theme != .newYear {
            var cursor = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12))!
            let stop = cal.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 12))!
            while cursor < stop {
                XCTAssertFalse(theme.isActive(cursor, calendar: cal), "\(theme) \(cursor)")
                cursor = cal.date(byAdding: .day, value: 1, to: cursor)!
            }
        }
    }

    func testApprovedTokensForTheSixNewThemes() {
        XCTAssertEqual(SeasonalPalette.stPatricks.backgroundHexes(dark: false), ["#F5F9F5", "#DCEBDD"])
        XCTAssertEqual(SeasonalPalette.stPatricks.backgroundHexes(dark: true), ["#0C1410", "#0E2A1C"])
        XCTAssertEqual(SeasonalPalette.stPatricks.accentHex(dark: false), "#1E6A43")
        XCTAssertEqual(SeasonalPalette.stPatricks.accentHex(dark: true), "#237A4C")
        XCTAssertEqual(SeasonalPalette.stPatricks.rim, "#1E5A3A")
        XCTAssertEqual(SeasonalPalette.stPatricks.metalLight, "#C6A15B")
        XCTAssertEqual(SeasonalPalette.stPatricks.metalDark, "#D4B06A")
        XCTAssertEqual(SeasonalPalette.stPatricks.pointerLight, "#D8B56A")
        XCTAssertEqual(SeasonalPalette.stPatricks.pointerDark, "#E2C27C")
        XCTAssertEqual(SeasonalPalette.stPatricks.badgeFillLight, "#E7F3EA")
        XCTAssertEqual(SeasonalPalette.stPatricks.badgeTextLight, "#1B5A38")
        XCTAssertEqual(SeasonalPalette.stPatricks.badgeFillDark, "#163024")
        XCTAssertEqual(SeasonalPalette.stPatricks.badgeTextDark, "#CDEBD6")
        XCTAssertEqual(SeasonalPalette.stPatricks.badgeOutline, "#C6A15B")
        XCTAssertEqual(SeasonalPalette.stPatricks.chipFillLight, "#E3F1E7")
        XCTAssertEqual(SeasonalPalette.stPatricks.chipTextLight, "#1B5A38")
        XCTAssertEqual(SeasonalPalette.stPatricks.chipFillDark, "#163024")
        XCTAssertEqual(SeasonalPalette.stPatricks.chipTextDark, "#CDEBD6")

        XCTAssertEqual(SeasonalPalette.easter.backgroundHexes(dark: false), ["#FBF8FC", "#EDE4F3"])
        XCTAssertEqual(SeasonalPalette.easter.backgroundHexes(dark: true), ["#120F16", "#2A1E36"])
        XCTAssertEqual(SeasonalPalette.easter.accentHex(dark: false), "#6A4C8C")
        XCTAssertEqual(SeasonalPalette.easter.accentHex(dark: true), "#7A5A9C")
        XCTAssertEqual(SeasonalPalette.easter.rim, "#6B5688")
        XCTAssertEqual(SeasonalPalette.easter.metalLight, "#C9A86A")
        XCTAssertEqual(SeasonalPalette.easter.metalDark, "#D8BA7C")
        XCTAssertEqual(SeasonalPalette.easter.pointerLight, "#DCC48A")
        XCTAssertEqual(SeasonalPalette.easter.pointerDark, "#E6D09A")
        XCTAssertEqual(SeasonalPalette.easter.badgeFillLight, "#F3ECF7")
        XCTAssertEqual(SeasonalPalette.easter.badgeTextLight, "#5C3F7A")
        XCTAssertEqual(SeasonalPalette.easter.badgeOutline, "#C9A86A")
        XCTAssertEqual(SeasonalPalette.easter.chipFillLight, "#F0E7F5")
        XCTAssertEqual(SeasonalPalette.easter.chipTextDark, "#E4D4F0")

        XCTAssertEqual(SeasonalPalette.independenceDay.backgroundHexes(dark: false), ["#F7F8FB", "#E4E8F1"])
        XCTAssertEqual(SeasonalPalette.independenceDay.backgroundHexes(dark: true), ["#0B0E14", "#121C30"])
        XCTAssertEqual(SeasonalPalette.independenceDay.accentHex(dark: false), "#A3333F")
        XCTAssertEqual(SeasonalPalette.independenceDay.accentHex(dark: true), "#B23E4C")
        XCTAssertEqual(SeasonalPalette.independenceDay.rim, "#1C3358")
        XCTAssertEqual(SeasonalPalette.independenceDay.metalLight, "#C5CDD6")
        XCTAssertEqual(SeasonalPalette.independenceDay.metalDark, "#D5DCE3")
        XCTAssertEqual(SeasonalPalette.independenceDay.pointerLight, "#D5DCE3")
        XCTAssertEqual(SeasonalPalette.independenceDay.pointerDark, "#E2E7EC")
        XCTAssertEqual(SeasonalPalette.independenceDay.badgeOutline, "#B7C0CB")
        XCTAssertEqual(SeasonalPalette.independenceDay.chipFillLight, "#E7EBF4")
        XCTAssertEqual(SeasonalPalette.independenceDay.chipTextLight, "#1E3A6E")

        XCTAssertEqual(SeasonalPalette.halloween.backgroundHexes(dark: false), ["#FBF7F2", "#F0E2D4"])
        XCTAssertEqual(SeasonalPalette.halloween.backgroundHexes(dark: true), ["#100C0A", "#2A140C"])
        XCTAssertEqual(SeasonalPalette.halloween.accentHex(dark: false), "#9A4516")
        XCTAssertEqual(SeasonalPalette.halloween.accentHex(dark: true), "#B0561E")
        XCTAssertEqual(SeasonalPalette.halloween.rimHueTarget, "#D2651A")
        XCTAssertEqual(SeasonalPalette.halloween.rim, "#88481C")
        XCTAssertEqual(SeasonalPalette.halloween.rimDark, "#85451B")
        XCTAssertEqual(SeasonalPalette.halloween.metalLight, "#C49A4A")
        XCTAssertEqual(SeasonalPalette.halloween.badgeFillLight, "#F8EDE3")
        XCTAssertEqual(SeasonalPalette.halloween.chipTextDark, "#F3D2B4")
        XCTAssertNil(SeasonalTheme.halloween.badgeSymbol)

        XCTAssertEqual(SeasonalPalette.thanksgiving.backgroundHexes(dark: false), ["#FBF7F1", "#F0E4D4"])
        XCTAssertEqual(SeasonalPalette.thanksgiving.backgroundHexes(dark: true), ["#120E0B", "#2C1A10"])
        XCTAssertEqual(SeasonalPalette.thanksgiving.accentHex(dark: false), "#8A3B2E")
        XCTAssertEqual(SeasonalPalette.thanksgiving.accentHex(dark: true), "#9C4A38")
        XCTAssertEqual(SeasonalPalette.thanksgiving.rimHueTarget, "#7A2E32")
        XCTAssertEqual(SeasonalPalette.thanksgiving.rim, "#582024")
        XCTAssertEqual(SeasonalPalette.thanksgiving.rimDark, "#561F23")
        XCTAssertEqual(SeasonalPalette.thanksgiving.metalLight, "#C4A05A")
        XCTAssertEqual(SeasonalPalette.thanksgiving.badgeOutline, "#C4A05A")
        XCTAssertEqual(SeasonalPalette.thanksgiving.chipFillLight, "#F4E6D6")
        XCTAssertNil(SeasonalTheme.thanksgiving.badgeSymbol)

        XCTAssertEqual(SeasonalPalette.newYear.backgroundHexes(dark: false), ["#F8F7F4", "#E8E6DF"])
        XCTAssertEqual(SeasonalPalette.newYear.backgroundHexes(dark: true), ["#0A0C12", "#141A2A"])
        XCTAssertEqual(SeasonalPalette.newYear.accentHex(dark: false), "#24365F")
        XCTAssertEqual(SeasonalPalette.newYear.accentHex(dark: true), "#314878")
        XCTAssertEqual(SeasonalPalette.newYear.rim, "#1A2744")
        XCTAssertEqual(SeasonalPalette.newYear.metalLight, "#D4B56A")
        XCTAssertEqual(SeasonalPalette.newYear.metalDark, "#E2C67E")
        XCTAssertEqual(SeasonalPalette.newYear.pointerLight, "#E1C98A")
        XCTAssertEqual(SeasonalPalette.newYear.pointerDark, "#EBD6A0")
        XCTAssertEqual(SeasonalPalette.newYear.badgeOutline, "#CDB57A")
        XCTAssertEqual(SeasonalPalette.newYear.chipFillLight, "#F1ECDD")
        XCTAssertEqual(SeasonalPalette.newYear.chipTextDark, "#F0E2B8")
        XCTAssertEqual(SeasonalTheme.newYear.badgeSymbol, "sparkle")
        XCTAssertEqual(SeasonalTheme.stPatricks.badgeSymbol, "suit.club.fill")
        XCTAssertEqual(SeasonalTheme.easter.badgeSymbol, "oval.fill")
        XCTAssertEqual(SeasonalTheme.independenceDay.badgeSymbol, "star.fill")
    }

    func testWheelAKeepsSlicesTrackBallAndLabelsForEverySeasonalTheme() {
        XCTAssertEqual(CategoryPalette.hex(forCategoryId: "cat-prestige"), "#9086A1")
        XCTAssertEqual(WheelATheme.label, "#14181A")
        XCTAssertEqual(WheelATheme.ball, "#F5F2EA")
        for theme in SeasonalTheme.allCases {
            for dark in [false, true] {
                let base = WheelATheme.forDarkMode(dark)
                let wheel = WheelATheme.seasonal(theme, dark: dark)
                XCTAssertEqual(wheel.trackOuter, base.trackOuter, "\(theme)")
                XCTAssertEqual(wheel.trackInner, base.trackInner, "\(theme)")
                XCTAssertEqual(wheel.shadowOpacity, base.shadowOpacity, "\(theme)")
                XCTAssertNotEqual(wheel.pointer, base.pointer, "\(theme)")
                XCTAssertFalse(wheel.rimStops.isEmpty, "\(theme)")
                XCTAssertEqual(wheel.metal, theme.palette.metal(dark: dark), "\(theme)")
                XCTAssertEqual(wheel.pointer, theme.palette.pointer(dark: dark), "\(theme)")
            }
        }
        XCTAssertTrue(WheelATheme.light.rimStops.isEmpty)
        XCTAssertTrue(WheelATheme.dark.rimStops.isEmpty)
        XCTAssertEqual(WheelATheme.valentines(dark: false).rimStops, ValentinesPalette.rimStops)
    }

    func testChristmasSeasonStaysDecemberFirstThroughDecemberThirtieth() {
        let cases: [(Int, Int, Int, Bool)] = [
            (2026, 11, 30, false), (2026, 12, 1, true), (2026, 12, 30, true),
            (2026, 12, 31, false), (2027, 1, 1, false), (2027, 1, 2, false),
        ]
        for (y, m, d, expected) in cases {
            let (dt, cal) = date(y, m, d)
            XCTAssertEqual(HolidaySeason.isActive(dt, calendar: cal), expected, "\(y)-\(m)-\(d)")
        }
    }

    func testMarginDecorationsOnlyOnValentinesHalloweenAndThanksgiving() {
        XCTAssertTrue(SeasonalTheme.valentines.showsMarginDecorations)
        XCTAssertTrue(SeasonalTheme.halloween.showsMarginDecorations)
        XCTAssertTrue(SeasonalTheme.thanksgiving.showsMarginDecorations)
        XCTAssertFalse(SeasonalTheme.stPatricks.showsMarginDecorations)
        XCTAssertFalse(SeasonalTheme.easter.showsMarginDecorations)
        XCTAssertFalse(SeasonalTheme.independenceDay.showsMarginDecorations)
        XCTAssertFalse(SeasonalTheme.newYear.showsMarginDecorations)
        XCTAssertFalse(SeasonalPalette.halloween.bokehLight.isEmpty)
        XCTAssertFalse(SeasonalPalette.thanksgiving.bokehDark.isEmpty)
    }
}
