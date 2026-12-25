import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore

final class HolidayTests: XCTestCase {
    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12, tz: String = "America/New_York") -> (Date, Calendar) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tz)!
        return (cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!, cal)
    }

    func testSeasonRunsDecemberFirstThroughJanuaryFirst() {
        let cases: [(Int, Int, Int, Bool)] = [
            (2026, 11, 30, false), (2026, 12, 1, true), (2026, 12, 25, true), (2026, 12, 31, true),
            (2027, 1, 1, true), (2027, 1, 2, false), (2028, 2, 29, false), (2026, 7, 4, false),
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
        let (end, cal2) = date(2027, 1, 2, hour: 0)
        XCTAssertFalse(HolidaySeason.isActive(end, calendar: cal2))
        XCTAssertTrue(HolidaySeason.isActive(end.addingTimeInterval(-1), calendar: cal2))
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
        // Same instant, different zones: Honolulu is still Feb 6 while New York is Feb 7.
        let (honolulu, hcal) = date(2027, 2, 7, hour: 0, tz: "Pacific/Honolulu")
        XCTAssertTrue(ValentinesSeason.isActive(honolulu, calendar: hcal))
        XCTAssertFalse(ValentinesSeason.isActive(honolulu, calendar: cal))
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
