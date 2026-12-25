import Foundation

/// The eight 2027 holiday windows on Apple TV. Christmas stays the December snow/lights
/// skin; the other seven are Wheel A seasonal themes that share one palette path.
public enum SeasonalHoliday: String, CaseIterable, Sendable, Equatable {
    case christmas
    case newYear
    case valentines
    case stPatricks
    case easter
    case independenceDay
    case halloween
    case thanksgiving

    /// Wheel A seasonal themes (Valentine's plus the six 2027 holidays). Christmas is the
    /// December skin on the classic wheel, not a Wheel A recolor.
    public var isWheelATheme: Bool { self != .christmas }

    public var badgeTitle: String {
        switch self {
        case .christmas: return "Christmas"
        case .newYear: return "New Year"
        case .valentines: return "Valentine's Day"
        case .stPatricks: return "St. Patrick's Day"
        case .easter: return "Easter"
        case .independenceDay: return "Independence Day"
        case .halloween: return "Halloween"
        case .thanksgiving: return "Thanksgiving"
        }
    }
}

/// Inclusive local-time windows. Pure, so tests can pin any date.
public enum SeasonalCalendar {
    /// The holiday a local date belongs to, or nil on an ordinary day.
    /// Windows never overlap: Dec 30 is Christmas, Dec 31 is New Year; Mar 18 is
    /// St. Patrick's Day, Mar 21 is Easter.
    public static func holiday(on date: Date, calendar: Calendar = .current) -> SeasonalHoliday? {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = c.year, let month = c.month, let day = c.day else { return nil }
        let stamp = Stamp(year: year, month: month, day: day)

        if newYearWindows.contains(where: { $0.contains(stamp) }) { return .newYear }
        if christmasContains(month: month, day: day) { return .christmas }
        if year == 2027 {
            if month == 2, (7...15).contains(day) { return .valentines }
            if month == 3, (14...18).contains(day) { return .stPatricks }
            if month == 3, (21...29).contains(day) { return .easter }
            if independenceContains(month: month, day: day) { return .independenceDay }
            if halloweenContains(month: month, day: day) { return .halloween }
            if month == 11, (19...28).contains(day) { return .thanksgiving }
        }
        return nil
    }

    public static func isActive(_ holiday: SeasonalHoliday, on date: Date, calendar: Calendar = .current) -> Bool {
        Self.holiday(on: date, calendar: calendar) == holiday
    }

    /// Wheel A seasonal theme for a date, if any. Christmas returns nil.
    public static func wheelAHoliday(on date: Date, calendar: Calendar = .current) -> SeasonalHoliday? {
        guard let holiday = holiday(on: date, calendar: calendar), holiday.isWheelATheme else { return nil }
        return holiday
    }

    /// Inclusive start and end of a holiday window, as local calendar days.
    public static func windows(for holiday: SeasonalHoliday) -> [(start: DateComponents, end: DateComponents)] {
        switch holiday {
        case .christmas:
            return [
                (DateComponents(year: 2026, month: 12, day: 1), DateComponents(year: 2026, month: 12, day: 30)),
                (DateComponents(year: 2027, month: 12, day: 1), DateComponents(year: 2027, month: 12, day: 30)),
            ]
        case .newYear:
            return [
                (DateComponents(year: 2026, month: 12, day: 31), DateComponents(year: 2027, month: 1, day: 2)),
                (DateComponents(year: 2027, month: 12, day: 31), DateComponents(year: 2028, month: 1, day: 2)),
            ]
        case .valentines:
            return [(DateComponents(year: 2027, month: 2, day: 7), DateComponents(year: 2027, month: 2, day: 15))]
        case .stPatricks:
            return [(DateComponents(year: 2027, month: 3, day: 14), DateComponents(year: 2027, month: 3, day: 18))]
        case .easter:
            return [(DateComponents(year: 2027, month: 3, day: 21), DateComponents(year: 2027, month: 3, day: 29))]
        case .independenceDay:
            return [(DateComponents(year: 2027, month: 6, day: 28), DateComponents(year: 2027, month: 7, day: 5))]
        case .halloween:
            return [(DateComponents(year: 2027, month: 10, day: 17), DateComponents(year: 2027, month: 11, day: 1))]
        case .thanksgiving:
            return [(DateComponents(year: 2027, month: 11, day: 19), DateComponents(year: 2027, month: 11, day: 28))]
        }
    }

    private static let newYearWindows: [ClosedStampRange] = [
        ClosedStampRange(start: Stamp(year: 2026, month: 12, day: 31), end: Stamp(year: 2027, month: 1, day: 2)),
        ClosedStampRange(start: Stamp(year: 2027, month: 12, day: 31), end: Stamp(year: 2028, month: 1, day: 2)),
    ]

    /// Approved 2027 Christmas window is Dec 1–30. The December snow/lights skin still
    /// uses `HolidaySeason` (Dec 1–Jan 1); New Year takes precedence on Dec 31–Jan 1.
    private static func christmasContains(month: Int, day: Int) -> Bool {
        month == 12 && (1...30).contains(day)
    }

    private static func independenceContains(month: Int, day: Int) -> Bool {
        (month == 6 && day >= 28) || (month == 7 && day <= 5)
    }

    private static func halloweenContains(month: Int, day: Int) -> Bool {
        (month == 10 && day >= 17) || (month == 11 && day <= 1)
    }
}

private struct Stamp: Comparable, Equatable {
    let year: Int
    let month: Int
    let day: Int

    static func < (lhs: Stamp, rhs: Stamp) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

private struct ClosedStampRange {
    let start: Stamp
    let end: Stamp
    func contains(_ stamp: Stamp) -> Bool { stamp >= start && stamp <= end }
}

/// Approved Light/Dark hex tokens for one Wheel A seasonal theme. Colors are "#RRGGBB".
public struct SeasonalPalette: Equatable, Sendable {
    public let backgroundTopLight: String
    public let backgroundBottomLight: String
    public let backgroundTopDark: String
    public let backgroundBottomDark: String
    public let accentLight: String
    public let accentDark: String
    /// Rim / hub hue. Walnut grain and shading are kept by shifting Wheel A's wood stops.
    public let rimHub: String
    public let metalLight: String
    public let metalDark: String
    public let pointerLight: String
    public let pointerDark: String
    public let badgeFillLight: String
    public let badgeTextLight: String
    public let badgeFillDark: String
    public let badgeTextDark: String
    public let badgeOutline: String
    public let chipFillLight: String
    public let chipTextLight: String
    public let chipFillDark: String
    public let chipTextDark: String
    public let badgeSymbol: String?
    public let usesEggIcon: Bool
    public let marginBokehLight: [String]
    public let marginBokehDark: [String]
    public let marginSymbol: String?

    public func backgroundHexes(dark: Bool) -> [String] {
        dark ? [backgroundTopDark, backgroundBottomDark] : [backgroundTopLight, backgroundBottomLight]
    }

    public func accentHex(dark: Bool) -> String { dark ? accentDark : accentLight }
    public func metalHex(dark: Bool) -> String { dark ? metalDark : metalLight }
    public func pointerHex(dark: Bool) -> String { dark ? pointerDark : pointerLight }
    public func badgeFillHex(dark: Bool) -> String { dark ? badgeFillDark : badgeFillLight }
    public func badgeTextHex(dark: Bool) -> String { dark ? badgeTextDark : badgeTextLight }
    public func chipFillHex(dark: Bool) -> String { dark ? chipFillDark : chipFillLight }
    public func chipTextHex(dark: Bool) -> String { dark ? chipTextDark : chipTextLight }
    public func bokehHexes(dark: Bool) -> [String] { dark ? marginBokehDark : marginBokehLight }

    public func metalHighlightHex(dark: Bool) -> String {
        Self.highlight(of: metalHex(dark: dark))
    }

    /// Lift the metal toward white so spoke ends still read as a highlight.
    static func highlight(of hex: String) -> String {
        guard let color = HexColor(hex) else { return hex }
        let mix = 0.55
        return HexColor(
            red: color.red + (1 - color.red) * mix,
            green: color.green + (1 - color.green) * mix,
            blue: color.blue + (1 - color.blue) * mix
        ).hexString
    }
}

public enum SeasonalTheme {
    public static func palette(for holiday: SeasonalHoliday) -> SeasonalPalette? {
        switch holiday {
        case .christmas: return nil
        case .valentines: return valentines
        case .stPatricks: return stPatricks
        case .easter: return easter
        case .independenceDay: return independenceDay
        case .halloween: return halloween
        case .thanksgiving: return thanksgiving
        case .newYear: return newYear
        }
    }

    /// Wheel A with the walnut rim and hub shifted to the holiday hue (grain and shading kept)
    /// and the metal and pointer in the holiday metal. Track, ball and slice colors stay Wheel A.
    public static func wheelA(for holiday: SeasonalHoliday, dark: Bool) -> WheelATheme? {
        if holiday == .valentines { return WheelATheme.valentines(dark: dark) }
        guard let palette = palette(for: holiday) else { return nil }
        let base = WheelATheme.forDarkMode(dark)
        let rim = walnutShifted(to: palette.rimHub)
        return WheelATheme(
            rimOuter: rim.rimOuter, rimInner: rim.rimInner,
            metal: palette.metalHex(dark: dark), metalHighlight: palette.metalHighlightHex(dark: dark),
            trackOuter: base.trackOuter, trackInner: base.trackInner,
            hubOuter: rim.hubOuter, hubInner: rim.hubInner,
            pointer: palette.pointerHex(dark: dark), shadowOpacity: base.shadowOpacity)
    }

    /// Shift Wheel A's walnut stops to `hueTarget`, keeping each stop's brightness so the
    /// grain and inner-to-outer shading stay.
    public static func walnutShifted(to hueTarget: String) -> (rimOuter: String, rimInner: String, hubOuter: String, hubInner: String) {
        (
            shiftWalnut(WheelATheme.light.rimOuter, toward: hueTarget),
            shiftWalnut(WheelATheme.light.rimInner, toward: hueTarget),
            shiftWalnut(WheelATheme.light.hubOuter, toward: hueTarget),
            shiftWalnut(WheelATheme.light.hubInner, toward: hueTarget)
        )
    }

    static func shiftWalnut(_ walnutHex: String, toward hueTarget: String) -> String {
        guard let walnut = HexColor(walnutHex), let target = HexColor(hueTarget) else { return walnutHex }
        let wood = walnut.hsb
        let hue = target.hsb
        return HexColor(hue: hue.hue, saturation: hue.saturation, brightness: wood.brightness).hexString
    }

    /// Valentine's tokens stay the approved 2027 values already shipped on tvOS.
    public static let valentines = SeasonalPalette(
        backgroundTopLight: ValentinesPalette.backgroundTopLight,
        backgroundBottomLight: ValentinesPalette.backgroundBottomLight,
        backgroundTopDark: ValentinesPalette.backgroundTopDark,
        backgroundBottomDark: ValentinesPalette.backgroundBottomDark,
        accentLight: ValentinesPalette.accentLight,
        accentDark: ValentinesPalette.accentDark,
        rimHub: ValentinesPalette.velvet,
        metalLight: ValentinesPalette.champagneLight,
        metalDark: ValentinesPalette.champagneDark,
        pointerLight: ValentinesPalette.pointerLight,
        pointerDark: ValentinesPalette.pointerDark,
        badgeFillLight: ValentinesPalette.badgeFillLight,
        badgeTextLight: ValentinesPalette.badgeTextLight,
        badgeFillDark: ValentinesPalette.badgeFillDark,
        badgeTextDark: ValentinesPalette.badgeTextDark,
        badgeOutline: ValentinesPalette.badgeOutline,
        chipFillLight: ValentinesPalette.chipFillLight,
        chipTextLight: ValentinesPalette.chipTextLight,
        chipFillDark: ValentinesPalette.chipFillDark,
        chipTextDark: ValentinesPalette.chipTextDark,
        badgeSymbol: "heart.fill",
        usesEggIcon: false,
        marginBokehLight: ValentinesPalette.bokehLight,
        marginBokehDark: ValentinesPalette.bokehDark,
        marginSymbol: "heart.fill"
    )

    public static let stPatricks = SeasonalPalette(
        backgroundTopLight: "#F5F9F5", backgroundBottomLight: "#DCEBDD",
        backgroundTopDark: "#0C1410", backgroundBottomDark: "#0E2A1C",
        accentLight: "#1E6A43", accentDark: "#237A4C",
        rimHub: "#1E5A3A",
        metalLight: "#C6A15B", metalDark: "#D4B06A",
        pointerLight: "#D8B56A", pointerDark: "#E2C27C",
        badgeFillLight: "#E7F3EA", badgeTextLight: "#1B5A38",
        badgeFillDark: "#163024", badgeTextDark: "#CDEBD6",
        badgeOutline: "#C6A15B",
        chipFillLight: "#E3F1E7", chipTextLight: "#1B5A38",
        chipFillDark: "#163024", chipTextDark: "#CDEBD6",
        badgeSymbol: "suit.club.fill",
        usesEggIcon: false,
        marginBokehLight: ["#1E6A43", "#C6A15B"],
        marginBokehDark: ["#237A4C", "#D4B06A"],
        marginSymbol: "suit.club.fill"
    )

    public static let easter = SeasonalPalette(
        backgroundTopLight: "#FBF8FC", backgroundBottomLight: "#EDE4F3",
        backgroundTopDark: "#120F16", backgroundBottomDark: "#2A1E36",
        accentLight: "#6A4C8C", accentDark: "#7A5A9C",
        rimHub: "#6B5688",
        metalLight: "#C9A86A", metalDark: "#D8BA7C",
        pointerLight: "#DCC48A", pointerDark: "#E6D09A",
        badgeFillLight: "#F3ECF7", badgeTextLight: "#5C3F7A",
        badgeFillDark: "#2A2034", badgeTextDark: "#E4D4F0",
        badgeOutline: "#C9A86A",
        chipFillLight: "#F0E7F5", chipTextLight: "#5C3F7A",
        chipFillDark: "#2A2034", chipTextDark: "#E4D4F0",
        badgeSymbol: nil,
        usesEggIcon: true,
        marginBokehLight: ["#6A4C8C", "#C9A86A"],
        marginBokehDark: ["#7A5A9C", "#D8BA7C"],
        marginSymbol: nil
    )

    public static let independenceDay = SeasonalPalette(
        backgroundTopLight: "#F7F8FB", backgroundBottomLight: "#E4E8F1",
        backgroundTopDark: "#0B0E14", backgroundBottomDark: "#121C30",
        accentLight: "#A3333F", accentDark: "#B23E4C",
        rimHub: "#1C3358",
        metalLight: "#C5CDD6", metalDark: "#D5DCE3",
        pointerLight: "#D5DCE3", pointerDark: "#E2E7EC",
        badgeFillLight: "#EEF1F7", badgeTextLight: "#1E3A6E",
        badgeFillDark: "#1A2233", badgeTextDark: "#D5DDF0",
        badgeOutline: "#B7C0CB",
        chipFillLight: "#E7EBF4", chipTextLight: "#1E3A6E",
        chipFillDark: "#1A2233", chipTextDark: "#D5DDF0",
        badgeSymbol: "star.fill",
        usesEggIcon: false,
        marginBokehLight: ["#A3333F", "#1C3358"],
        marginBokehDark: ["#B23E4C", "#D5DCE3"],
        marginSymbol: "star.fill"
    )

    public static let halloween = SeasonalPalette(
        backgroundTopLight: "#FBF7F2", backgroundBottomLight: "#F0E2D4",
        backgroundTopDark: "#100C0A", backgroundBottomDark: "#2A140C",
        accentLight: "#9A4516", accentDark: "#B0561E",
        rimHub: "#D2651A",
        metalLight: "#C49A4A", metalDark: "#D4AE5E",
        pointerLight: "#D8B56A", pointerDark: "#E2C27C",
        badgeFillLight: "#F8EDE3", badgeTextLight: "#8A3E12",
        badgeFillDark: "#2C1A12", badgeTextDark: "#F3D2B4",
        badgeOutline: "#C49A4A",
        chipFillLight: "#F6E6D8", chipTextLight: "#8A3E12",
        chipFillDark: "#2C1A12", chipTextDark: "#F3D2B4",
        badgeSymbol: nil,
        usesEggIcon: false,
        marginBokehLight: ["#D2651A", "#C49A4A"],
        marginBokehDark: ["#B0561E", "#D4AE5E"],
        marginSymbol: nil
    )

    public static let thanksgiving = SeasonalPalette(
        backgroundTopLight: "#FBF7F1", backgroundBottomLight: "#F0E4D4",
        backgroundTopDark: "#120E0B", backgroundBottomDark: "#2C1A10",
        accentLight: "#8A3B2E", accentDark: "#9C4A38",
        rimHub: "#7A2E32",
        metalLight: "#C4A05A", metalDark: "#D4B26A",
        pointerLight: "#D8B56A", pointerDark: "#E2C27C",
        badgeFillLight: "#F6EBDD", badgeTextLight: "#7A3A28",
        badgeFillDark: "#2E1E16", badgeTextDark: "#F0D2BC",
        badgeOutline: "#C4A05A",
        chipFillLight: "#F4E6D6", chipTextLight: "#7A3A28",
        chipFillDark: "#2E1E16", chipTextDark: "#F0D2BC",
        badgeSymbol: nil,
        usesEggIcon: false,
        marginBokehLight: ["#7A2E32", "#C4A05A"],
        marginBokehDark: ["#9C4A38", "#D4B26A"],
        marginSymbol: nil
    )

    public static let newYear = SeasonalPalette(
        backgroundTopLight: "#F8F7F4", backgroundBottomLight: "#E8E6DF",
        backgroundTopDark: "#0A0C12", backgroundBottomDark: "#141A2A",
        accentLight: "#24365F", accentDark: "#314878",
        rimHub: "#1A2744",
        metalLight: "#D4B56A", metalDark: "#E2C67E",
        pointerLight: "#E1C98A", pointerDark: "#EBD6A0",
        badgeFillLight: "#F4F1E8", badgeTextLight: "#24365F",
        badgeFillDark: "#1A2030", badgeTextDark: "#F0E2B8",
        badgeOutline: "#CDB57A",
        chipFillLight: "#F1ECDD", chipTextLight: "#24365F",
        chipFillDark: "#1A2030", chipTextDark: "#F0E2B8",
        badgeSymbol: "sparkle",
        usesEggIcon: false,
        marginBokehLight: ["#24365F", "#D4B56A"],
        marginBokehDark: ["#314878", "#E2C67E"],
        marginSymbol: "sparkle"
    )
}
