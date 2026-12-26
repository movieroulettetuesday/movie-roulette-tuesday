import SwiftUI
import UIKit
import MRTCore

// December holiday skin (1.1.1). Shared values with Android: /workspace/mrt-shared/holiday/README.md
// (bulb colors, 24 bulbs, 2.4 s twinkle, 36 flakes from seed 1225).

/// Dec 1 through Dec 30, local time. Pure, so tests can pin any date.
/// New Year owns Dec 31 through Jan 2, so the winter skin stops on Dec 30.
enum HolidaySeason {
    static func isActive(_ date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.month, .day], from: date)
        guard c.month == 12, let day = c.day else { return false }
        return (1...30).contains(day)
    }

    /// The season a date belongs to, named by its December's year (Jan 1 2027 -> 2026).
    static func seasonYear(_ date: Date, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.year, .month], from: date)
        let year = c.year ?? 0
        return c.month == 12 ? year : year - 1
    }

    /// "Now", or the `-MRTHolidayDate yyyy-MM-dd` override in DEBUG builds (UI tests, screenshots).
    @MainActor static var now: Date {
        #if DEBUG
        if let override = DebugLaunch.value(for: "-MRTHolidayDate") {
            let f = DateFormatter()
            f.calendar = Calendar(identifier: .gregorian)
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            if let d = f.date(from: override) { return d.addingTimeInterval(12 * 3600) }
        }
        #endif
        return Date()
    }

    /// Debug builds show the skin only when a test or screenshot pins a date, so the
    /// existing UI tests run unchanged in December. Release builds follow the calendar.
    @MainActor static var isActiveNow: Bool {
        #if DEBUG
        guard DebugLaunch.value(for: "-MRTHolidayDate") != nil else { return false }
        #endif
        return isActive(now)
    }
}

/// Which wheel the Roulette tab draws. The classic wheel stays the default through
/// Jan 1, 2027; from Jan 2, 2027 (local time) Wheel A (walnut and brass, with the ball) is the default.
enum WheelStyle: Equatable {
    case classic
    case wheelA

    /// First day of Wheel A, local time (the day after the 2026 holiday season ends).
    static let cutover = DateComponents(year: 2027, month: 1, day: 2)

    /// Pure, so tests can pin any date.
    static func resolve(_ date: Date, calendar: Calendar = .current) -> WheelStyle {
        guard let start = calendar.date(from: cutover) else { return .classic }
        return date >= start ? .wheelA : .classic
    }

    /// The calendar (or the `-MRTHolidayDate` pin); `-MRTWheelA` forces Wheel A in DEBUG builds
    /// (UI tests, screenshots) before the cutover.
    @MainActor static var current: WheelStyle {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-MRTWheelA") { return .wheelA }
        #endif
        return resolve(HolidaySeason.now)
    }
}

/// Which icon prompt (if any) to show once per season. Pure so it can be unit tested.
enum HolidayIconPrompt: Equatable {
    case offerHolidayIcon
    case offerClassicIcon

    /// `onboardingPending`: first-launch onboarding hasn't been finished or skipped yet. Onboarding
    /// always wins; the offer waits for a later foreground (an alert would dismiss the onboarding cover).
    static func next(inSeason: Bool, seasonYear: Int, usingHolidayIcon: Bool, themeOn: Bool,
                     offeredYear: Int, revertAskedYear: Int, supportsIcons: Bool,
                     onboardingPending: Bool = false) -> HolidayIconPrompt? {
        guard supportsIcons, !onboardingPending else { return nil }
        if inSeason {
            guard themeOn, !usingHolidayIcon, offeredYear != seasonYear else { return nil }
            return .offerHolidayIcon
        }
        // After the season: ask once whether to go back to the classic icon.
        guard usingHolidayIcon, revertAskedYear != seasonYear else { return nil }
        return .offerClassicIcon
    }

    /// Onboarding may still be shown: not finished or skipped, and not (yet) known to be an existing
    /// user. Includes the moment before `existingUser` is set on the first launch.
    static func onboardingPending(_ local: TasteLocalState, onboardingAllowed: Bool) -> Bool {
        onboardingAllowed && local.existingUser != true && !local.onboarded && !local.onboardingDismissed
    }
}

enum HolidayIcon {
    static let name = "AppIcon-Holiday"
    @MainActor static var isInUse: Bool { UIApplication.shared.alternateIconName == name }
    @MainActor static var isSupported: Bool { UIApplication.shared.supportsAlternateIcons }
    /// iOS shows its own "You have changed the icon" alert; that can't be suppressed.
    @MainActor static func set(_ holiday: Bool) async {
        guard isSupported, holiday != isInUse else { return }
        try? await UIApplication.shared.setAlternateIconName(holiday ? name : nil)
    }
}

enum HolidayPalette {
    static let red = Color(hex: "#C62833")
    static let gold = Color(hex: "#F2C14E")
    static let green = Color(hex: "#1F7A4D")
    static let blue = Color(hex: "#4FA3E0")
    static let bulbs = [red, gold, green, blue]
}

/// Bulb ring math, same as Android's HolidayLights.
enum HolidayLights {
    static let bulbs = 24
    static let twinkleSeconds = 2.4
    static func angles(count: Int = bulbs) -> [Double] { (0..<count).map { 360.0 * Double($0) / Double(count) } }
    /// Brightness 0.35...1 for bulb `i` at twinkle `phase` 0..<1; neighbours alternate so the ring chases.
    static func brightness(_ i: Int, phase: Double) -> Double {
        let p = (phase + Double(i % 2) * 0.5).truncatingRemainder(dividingBy: 1)
        return 0.35 + 0.65 * (p < 0.5 ? p * 2 : (1 - p) * 2)
    }
}

/// Snowflakes from a fixed seed (java.util.Random's generator, so Android's seed 1225 gives the same flakes).
enum SnowField {
    static let maxFlakes = 36
    struct Flake: Equatable { let x, y0, radius, speed, drift: Double }

    static func flakes(count: Int = maxFlakes, seed: Int64 = 1225) -> [Flake] {
        var rng = JavaRandom(seed: seed)
        return (0..<min(max(count, 0), maxFlakes)).map { _ in
            Flake(x: rng.nextFloat(), y0: rng.nextFloat(), radius: 1.2 + rng.nextFloat() * 2.2,
                  speed: 0.25 + rng.nextFloat() * 0.5, drift: rng.nextFloat() * 2 - 1)
        }
    }

    /// Position as fractions of the area at fall time `t` 0..<1; wraps at the bottom.
    static func position(_ f: Flake, t: Double) -> CGPoint {
        let y = (f.y0 + t * f.speed * 2).truncatingRemainder(dividingBy: 1)
        let x = (f.x + 0.02 * f.drift * sin(2 * .pi * (y + f.x)) + 1).truncatingRemainder(dividingBy: 1)
        return CGPoint(x: x, y: y)
    }
}

struct JavaRandom {
    private var seed: UInt64
    init(seed: Int64) { self.seed = (UInt64(bitPattern: seed) ^ 0x5DEECE66D) & ((1 << 48) - 1) }
    private mutating func next(_ bits: Int) -> Int32 {
        seed = (seed &* 0x5DEECE66D &+ 0xB) & ((1 << 48) - 1)
        return Int32(truncatingIfNeeded: Int64(seed >> (48 - UInt64(bits))))
    }
    mutating func nextFloat() -> Double { Double(Float(next(24)) / Float(1 << 24)) }
}

/// Whether the skin is on and whether it may move (off under Reduce Motion and Low Power Mode).
struct HolidaySkin: Equatable {
    var active: Bool
    var animate: Bool
    static let off = HolidaySkin(active: false, animate: false)
    static func resolve(inSeason: Bool, themeOn: Bool, reduceMotion: Bool, lowPower: Bool) -> HolidaySkin {
        inSeason && themeOn ? HolidaySkin(active: true, animate: !reduceMotion && !lowPower) : .off
    }
}

/// Low Power Mode as the holiday skin last saw it, plus a token that restarts the animations.
/// The system doesn't post the power-state notification to a suspended app, so a flip while we were
/// in the background left `lowPower` stale (true) and the TimelineViews paused for good (1.1.1 freeze).
/// Every return to the foreground re-reads the flag and bumps `resumeCount` (used as the views' `.id`).
struct HolidayMotion: Equatable {
    var lowPower: Bool
    private(set) var resumeCount = 0
    mutating func resume(lowPowerNow: Bool) {
        lowPower = lowPowerNow
        resumeCount += 1
    }
}

/// String of lights around the wheel rim. Static layer: it doesn't rotate with the face.
struct HolidayWheelLights: View {
    let animate: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animate)) { context in
            let phase = animate
                ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: HolidayLights.twinkleSeconds) / HolidayLights.twinkleSeconds
                : 0.25
            Canvas { gc, size in
                let d = min(size.width, size.height)
                let r = d / 2 - WheelView.rimWidth(for: d) / 2
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let bulb = d / 2 * 0.028
                // Gold trim on the rim, under the bulbs (Android: 0.02r stroke).
                gc.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                          with: .color(HolidayPalette.gold), lineWidth: d / 2 * 0.02)
                for (i, a) in HolidayLights.angles().enumerated() {
                    let rad = (a - 90) * .pi / 180
                    let p = CGPoint(x: c.x + r * cos(rad), y: c.y + r * sin(rad))
                    let color = HolidayPalette.bulbs[i % HolidayPalette.bulbs.count]
                    let b = HolidayLights.brightness(i, phase: phase)
                    let glow = bulb * 2.2
                    gc.fill(Path(ellipseIn: CGRect(x: p.x - glow, y: p.y - glow, width: glow * 2, height: glow * 2)),
                            with: .color(color.opacity(0.35 * b)))
                    gc.fill(Path(ellipseIn: CGRect(x: p.x - bulb, y: p.y - bulb, width: bulb * 2, height: bulb * 2)),
                            with: .color(color.opacity(b)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .accessibilityIdentifier("holiday-lights")
    }
}

/// Gentle snowfall for the top of the Roulette tab. Fades out toward the bottom.
struct HolidaySnow: View {
    let animate: Bool
    private let flakes = SnowField.flakes()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animate)) { context in
            let t = animate ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 24) / 24 : 0.35
            Canvas { gc, size in
                let color: Color = scheme == .dark ? .white.opacity(0.85) : Color(hex: "#8CBCD4").opacity(0.9)
                for f in flakes {
                    let p = SnowField.position(f, t: t)
                    let r = f.radius
                    gc.fill(Path(ellipseIn: CGRect(x: p.x * size.width - r, y: p.y * size.height - r, width: r * 2, height: r * 2)),
                            with: .color(color))
                }
            }
        }
        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .accessibilityIdentifier("holiday-snow")
    }
}

/// Two holly leaves and three berries for the top of the wheel pointer.
struct HollySprig: View {
    var body: some View {
        Canvas { gc, size in
            let w = size.width, h = size.height
            for (dx, angle) in [(-0.22, -28.0), (0.22, 28.0)] {
                var leaf = gc
                leaf.translateBy(x: w * (0.5 + dx), y: h * 0.45)
                leaf.rotate(by: .degrees(angle))
                leaf.fill(Path(ellipseIn: CGRect(x: -w * 0.24, y: -h * 0.16, width: w * 0.48, height: h * 0.32)),
                          with: .color(HolidayPalette.green))
            }
            for (bx, by) in [(0.42, 0.42), (0.58, 0.42), (0.5, 0.58)] {
                let r = w * 0.09
                gc.fill(Path(ellipseIn: CGRect(x: w * bx - r, y: h * by - r, width: r * 2, height: r * 2)),
                        with: .color(HolidayPalette.red))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}


// MARK: - Wheel A seasonal themes (1.4)
// Valentine's Day 2027 plus the six remaining approved 2027 holidays. Inclusive local-time
// windows, the same Settings > Holidays switch as the December skin, Wheel A only.
// Debug builds show a theme only when a date is pinned with `-MRTHolidayDate yyyy-MM-dd`.

/// Inclusive local-time window, as year-month-day triples.
struct SeasonalWindow: Equatable {
    let start: (year: Int, month: Int, day: Int)
    let end: (year: Int, month: Int, day: Int)

    static func == (lhs: SeasonalWindow, rhs: SeasonalWindow) -> Bool {
        lhs.start == rhs.start && lhs.end == rhs.end
    }

    func contains(_ date: Date, calendar: Calendar) -> Bool {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let m = c.month, let d = c.day else { return false }
        let key = y * 10_000 + m * 100 + d
        let first = start.year * 10_000 + start.month * 100 + start.day
        let last = end.year * 10_000 + end.month * 100 + end.day
        return (first...last).contains(key)
    }
}

/// The seven Wheel A seasonal themes. December's snow and lights stay on `HolidaySeason`.
enum SeasonalTheme: String, CaseIterable, Equatable {
    case valentines
    case stPatricks
    case easter
    case independenceDay
    case halloween
    case thanksgiving
    case newYear

    var windows: [SeasonalWindow] {
        switch self {
        case .valentines:
            return [SeasonalWindow(start: (2027, 2, 7), end: (2027, 2, 15))]
        case .stPatricks:
            return [SeasonalWindow(start: (2027, 3, 14), end: (2027, 3, 18))]
        case .easter:
            return [SeasonalWindow(start: (2027, 3, 21), end: (2027, 3, 29))]
        case .independenceDay:
            return [SeasonalWindow(start: (2027, 6, 28), end: (2027, 7, 5))]
        case .halloween:
            return [SeasonalWindow(start: (2027, 10, 17), end: (2027, 11, 1))]
        case .thanksgiving:
            return [SeasonalWindow(start: (2027, 11, 19), end: (2027, 11, 28))]
        case .newYear:
            return [
                SeasonalWindow(start: (2026, 12, 31), end: (2027, 1, 2)),
                SeasonalWindow(start: (2027, 12, 31), end: (2028, 1, 2)),
            ]
        }
    }

    /// Pure, so tests can pin any date.
    func isActive(_ date: Date, calendar: Calendar = .current) -> Bool {
        windows.contains { $0.contains(date, calendar: calendar) }
    }

    /// The Wheel A seasonal theme for `date`, if any. Windows do not overlap.
    static func resolve(_ date: Date, calendar: Calendar = .current) -> SeasonalTheme? {
        allCases.first { $0.isActive(date, calendar: calendar) }
    }

    /// Debug builds show a theme only when a test or screenshot pins a date with
    /// `-MRTHolidayDate yyyy-MM-dd`, like the December skin. Release builds follow the calendar.
    @MainActor static var activeNow: SeasonalTheme? {
        #if DEBUG
        guard DebugLaunch.value(for: "-MRTHolidayDate") != nil else { return nil }
        #endif
        return resolve(HolidaySeason.now)
    }

    /// The theme that is on: in its window and the Holidays switch is on.
    @MainActor static func current(themeOn: Bool) -> SeasonalTheme? {
        themeOn ? activeNow : nil
    }

    var palette: SeasonalPalette {
        switch self {
        case .valentines: return .valentines
        case .stPatricks: return .stPatricks
        case .easter: return .easter
        case .independenceDay: return .independenceDay
        case .halloween: return .halloween
        case .thanksgiving: return .thanksgiving
        case .newYear: return .newYear
        }
    }

    var badgeTitle: String {
        switch self {
        case .valentines: return "Valentine's Day"
        case .stPatricks: return "St. Patrick's Day"
        case .easter: return "Easter"
        case .independenceDay: return "Independence Day"
        case .halloween: return "Halloween"
        case .thanksgiving: return "Thanksgiving"
        case .newYear: return "New Year"
        }
    }

    /// SF Symbol beside the pill title. Halloween and Thanksgiving are text-only.
    var badgeSymbol: String? {
        switch self {
        case .valentines: return "heart.fill"
        case .stPatricks: return "suit.club.fill"
        case .easter: return "oval.fill"
        case .independenceDay: return "star.fill"
        case .halloween, .thanksgiving: return nil
        case .newYear: return "sparkle"
        }
    }

    var badgeIdentifier: String {
        self == .valentines ? "valentines-badge" : "seasonal-badge"
    }

    /// Margin hearts (Valentine's) or soft seasonal bokeh (Halloween, Thanksgiving).
    var showsMarginDecorations: Bool {
        switch self {
        case .valentines, .halloween, .thanksgiving: return true
        default: return false
        }
    }
}

/// Pure, so tests can pin any date. Kept so existing Valentine's tests stay valid.
enum ValentinesSeason {
    static let year = 2027
    static let firstDay = 7
    static let lastDay = 15

    static func isActive(_ date: Date, calendar: Calendar = .current) -> Bool {
        SeasonalTheme.valentines.isActive(date, calendar: calendar)
    }

    @MainActor static var isActiveNow: Bool { SeasonalTheme.activeNow == .valentines }

    @MainActor static func isOn(themeOn: Bool) -> Bool { themeOn && isActiveNow }
}

/// Approved Light/Dark hex tokens for one Wheel A seasonal theme. Colors are "#RRGGBB".
struct SeasonalPalette: Equatable {
    let backgroundTopLight: String
    let backgroundBottomLight: String
    let backgroundTopDark: String
    let backgroundBottomDark: String
    let accentLight: String
    let accentDark: String
    /// Characteristic rim / hub color (grain and walnut shading kept).
    let rim: String
    /// Optional Dark Mode rim when the rendered walnut median differs (Halloween, Thanksgiving).
    let rimDark: String?
    /// Hue target used to shift walnut (Halloween pumpkin, Thanksgiving cranberry).
    let rimHueTarget: String?
    /// Rim gradient stops, outer edge to inner edge.
    let rimStops: [String]
    let rimStopsDark: [String]?
    let metalLight: String
    let metalDark: String
    let metalHighlight: String
    let pointerLight: String
    let pointerDark: String
    let badgeFillLight: String
    let badgeFillDark: String
    let badgeOutline: String
    let badgeTextLight: String
    let badgeTextDark: String
    let accentMarkLight: String
    let accentMarkDark: String
    let bokehLight: [String]
    let bokehDark: [String]
    let chipFillLight: String
    let chipTextLight: String
    let chipFillDark: String
    let chipTextDark: String

    func backgroundHexes(dark: Bool) -> [String] {
        dark ? [backgroundTopDark, backgroundBottomDark] : [backgroundTopLight, backgroundBottomLight]
    }
    func accentHex(dark: Bool) -> String { dark ? accentDark : accentLight }
    func accent(dark: Bool) -> Color { Color(hex: accentHex(dark: dark)) }
    func rimHex(dark: Bool) -> String { dark ? (rimDark ?? rim) : rim }
    func stops(dark: Bool) -> [String] { dark ? (rimStopsDark ?? rimStops) : rimStops }
    func metal(dark: Bool) -> String { dark ? metalDark : metalLight }
    func pointer(dark: Bool) -> String { dark ? pointerDark : pointerLight }
    func badgeFill(dark: Bool) -> String { dark ? badgeFillDark : badgeFillLight }
    func badgeText(dark: Bool) -> String { dark ? badgeTextDark : badgeTextLight }
    func chipFill(dark: Bool) -> String { dark ? chipFillDark : chipFillLight }
    func chipText(dark: Bool) -> String { dark ? chipTextDark : chipTextLight }
    func bokeh(dark: Bool) -> [String] { dark ? bokehDark : bokehLight }
    func accentMark(dark: Bool) -> String { dark ? accentMarkDark : accentMarkLight }

    static let valentines = SeasonalPalette(
        backgroundTopLight: "#FEF9F7", backgroundBottomLight: "#F1E0DE",
        backgroundTopDark: "#100C0F", backgroundBottomDark: "#2E0B0F",
        accentLight: "#9B3A50", accentDark: "#A7425A",
        rim: "#6E2A3A", rimDark: nil, rimHueTarget: nil,
        rimStops: ["#441A24", "#551F2C", "#662735", "#732B3C"], rimStopsDark: nil,
        metalLight: "#BB8F45", metalDark: "#CDA155", metalHighlight: "#F6E6C4",
        pointerLight: "#E1C18B", pointerDark: "#E7CB96",
        badgeFillLight: "#FBECEE", badgeFillDark: "#2A1A20", badgeOutline: "#C9A46A",
        badgeTextLight: "#8A3044", badgeTextDark: "#F1C9D1",
        accentMarkLight: "#B8455E", accentMarkDark: "#E08A9C",
        bokehLight: ["#E7A9B6", "#E9CF9C"], bokehDark: ["#B8506A", "#D9B36E"],
        chipFillLight: "#F7E3E6", chipTextLight: "#69273A",
        chipFillDark: "#2A1A20", chipTextDark: "#F1C9D1")

    static let stPatricks = SeasonalPalette(
        backgroundTopLight: "#F5F9F5", backgroundBottomLight: "#DCEBDD",
        backgroundTopDark: "#0C1410", backgroundBottomDark: "#0E2A1C",
        accentLight: "#1E6A43", accentDark: "#237A4C",
        rim: "#1E5A3A", rimDark: nil, rimHueTarget: nil,
        rimStops: ["#133824", "#17442C", "#1C5336", "#1F5D3C"], rimStopsDark: nil,
        metalLight: "#C6A15B", metalDark: "#D4B06A", metalHighlight: "#E0CBA5",
        pointerLight: "#D8B56A", pointerDark: "#E2C27C",
        badgeFillLight: "#E7F3EA", badgeFillDark: "#163024", badgeOutline: "#C6A15B",
        badgeTextLight: "#1B5A38", badgeTextDark: "#CDEBD6",
        accentMarkLight: "#1B5A38", accentMarkDark: "#CDEBD6",
        bokehLight: [], bokehDark: [],
        chipFillLight: "#E3F1E7", chipTextLight: "#1B5A38",
        chipFillDark: "#163024", chipTextDark: "#CDEBD6")

    static let easter = SeasonalPalette(
        backgroundTopLight: "#FBF8FC", backgroundBottomLight: "#EDE4F3",
        backgroundTopDark: "#120F16", backgroundBottomDark: "#2A1E36",
        accentLight: "#6A4C8C", accentDark: "#7A5A9C",
        rim: "#6B5688", rimDark: nil, rimHueTarget: nil,
        rimStops: ["#423554", "#514167", "#634F7E", "#6F598D"], rimStopsDark: nil,
        metalLight: "#C9A86A", metalDark: "#D8BA7C", metalHighlight: "#E1CFAD",
        pointerLight: "#DCC48A", pointerDark: "#E6D09A",
        badgeFillLight: "#F3ECF7", badgeFillDark: "#2A2034", badgeOutline: "#C9A86A",
        badgeTextLight: "#5C3F7A", badgeTextDark: "#E4D4F0",
        accentMarkLight: "#5C3F7A", accentMarkDark: "#E4D4F0",
        bokehLight: [], bokehDark: [],
        chipFillLight: "#F0E7F5", chipTextLight: "#5C3F7A",
        chipFillDark: "#2A2034", chipTextDark: "#E4D4F0")

    static let independenceDay = SeasonalPalette(
        backgroundTopLight: "#F7F8FB", backgroundBottomLight: "#E4E8F1",
        backgroundTopDark: "#0B0E14", backgroundBottomDark: "#121C30",
        accentLight: "#A3333F", accentDark: "#B23E4C",
        rim: "#1C3358", rimDark: nil, rimHueTarget: nil,
        rimStops: ["#112036", "#152743", "#1A2F51", "#1D355B"], rimStopsDark: nil,
        metalLight: "#C5CDD6", metalDark: "#D5DCE3", metalHighlight: "#E8ECF0",
        pointerLight: "#D5DCE3", pointerDark: "#E2E7EC",
        badgeFillLight: "#EEF1F7", badgeFillDark: "#1A2233", badgeOutline: "#B7C0CB",
        badgeTextLight: "#1E3A6E", badgeTextDark: "#D5DDF0",
        accentMarkLight: "#1E3A6E", accentMarkDark: "#D5DDF0",
        bokehLight: [], bokehDark: [],
        chipFillLight: "#E7EBF4", chipTextLight: "#1E3A6E",
        chipFillDark: "#1A2233", chipTextDark: "#D5DDF0")

    static let halloween = SeasonalPalette(
        backgroundTopLight: "#FBF7F2", backgroundBottomLight: "#F0E2D4",
        backgroundTopDark: "#100C0A", backgroundBottomDark: "#2A140C",
        accentLight: "#9A4516", accentDark: "#B0561E",
        rim: "#88481C", rimDark: "#85451B", rimHueTarget: "#D2651A",
        rimStops: ["#542D11", "#673715", "#7E421A", "#8D4A1D"],
        rimStopsDark: ["#522B11", "#653414", "#7B4019", "#8A471C"],
        metalLight: "#C49A4A", metalDark: "#D4AE5E", metalHighlight: "#DFC79B",
        pointerLight: "#D8B56A", pointerDark: "#E2C27C",
        badgeFillLight: "#F8EDE3", badgeFillDark: "#2C1A12", badgeOutline: "#C49A4A",
        badgeTextLight: "#8A3E12", badgeTextDark: "#F3D2B4",
        accentMarkLight: "#8A3E12", accentMarkDark: "#F3D2B4",
        bokehLight: ["#E8A05A", "#E9CF9C"], bokehDark: ["#C46A2A", "#D4AE5E"],
        chipFillLight: "#F6E6D8", chipTextLight: "#8A3E12",
        chipFillDark: "#2C1A12", chipTextDark: "#F3D2B4")

    static let thanksgiving = SeasonalPalette(
        backgroundTopLight: "#FBF7F1", backgroundBottomLight: "#F0E4D4",
        backgroundTopDark: "#120E0B", backgroundBottomDark: "#2C1A10",
        accentLight: "#8A3B2E", accentDark: "#9C4A38",
        rim: "#582024", rimDark: "#561F23", rimHueTarget: "#7A2E32",
        rimStops: ["#361416", "#43191C", "#511E21", "#5B2125"],
        rimStopsDark: ["#351315", "#41181B", "#4F1D20", "#592024"],
        metalLight: "#C4A05A", metalDark: "#D4B26A", metalHighlight: "#DFCBA4",
        pointerLight: "#D8B56A", pointerDark: "#E2C27C",
        badgeFillLight: "#F6EBDD", badgeFillDark: "#2E1E16", badgeOutline: "#C4A05A",
        badgeTextLight: "#7A3A28", badgeTextDark: "#F0D2BC",
        accentMarkLight: "#7A3A28", accentMarkDark: "#F0D2BC",
        bokehLight: ["#C46A5A", "#E0C48A"], bokehDark: ["#8A3B2E", "#D4B26A"],
        chipFillLight: "#F4E6D6", chipTextLight: "#7A3A28",
        chipFillDark: "#2E1E16", chipTextDark: "#F0D2BC")

    static let newYear = SeasonalPalette(
        backgroundTopLight: "#F8F7F4", backgroundBottomLight: "#E8E6DF",
        backgroundTopDark: "#0A0C12", backgroundBottomDark: "#141A2A",
        accentLight: "#24365F", accentDark: "#314878",
        rim: "#1A2744", rimDark: nil, rimHueTarget: nil,
        rimStops: ["#10182A", "#141E33", "#18243F", "#1B2846"], rimStopsDark: nil,
        metalLight: "#D4B56A", metalDark: "#E2C67E", metalHighlight: "#E7D6AD",
        pointerLight: "#E1C98A", pointerDark: "#EBD6A0",
        badgeFillLight: "#F4F1E8", badgeFillDark: "#1A2030", badgeOutline: "#CDB57A",
        badgeTextLight: "#24365F", badgeTextDark: "#F0E2B8",
        accentMarkLight: "#24365F", accentMarkDark: "#F0E2B8",
        bokehLight: [], bokehDark: [],
        chipFillLight: "#F1ECDD", chipTextLight: "#24365F",
        chipFillDark: "#1A2030", chipTextDark: "#F0E2B8")
}

/// Approved Valentine's Light/Dark hex tokens. Forwards to `SeasonalPalette.valentines`.
enum ValentinesPalette {
    static let backgroundTopLight = SeasonalPalette.valentines.backgroundTopLight
    static let backgroundBottomLight = SeasonalPalette.valentines.backgroundBottomLight
    static let backgroundTopDark = SeasonalPalette.valentines.backgroundTopDark
    static let backgroundBottomDark = SeasonalPalette.valentines.backgroundBottomDark
    static let accentLight = SeasonalPalette.valentines.accentLight
    static let accentDark = SeasonalPalette.valentines.accentDark
    static let velvet = SeasonalPalette.valentines.rim
    static let rimStops = SeasonalPalette.valentines.rimStops
    static let champagneLight = SeasonalPalette.valentines.metalLight
    static let champagneDark = SeasonalPalette.valentines.metalDark
    static let champagneHighlight = SeasonalPalette.valentines.metalHighlight
    static let pointerLight = SeasonalPalette.valentines.pointerLight
    static let pointerDark = SeasonalPalette.valentines.pointerDark
    static let badgeFillLight = SeasonalPalette.valentines.badgeFillLight
    static let badgeFillDark = SeasonalPalette.valentines.badgeFillDark
    static let badgeOutline = SeasonalPalette.valentines.badgeOutline
    static let badgeTextLight = SeasonalPalette.valentines.badgeTextLight
    static let badgeTextDark = SeasonalPalette.valentines.badgeTextDark
    static let heartLight = SeasonalPalette.valentines.accentMarkLight
    static let heartDark = SeasonalPalette.valentines.accentMarkDark
    static let bokehLight = SeasonalPalette.valentines.bokehLight
    static let bokehDark = SeasonalPalette.valentines.bokehDark
    static let chipFillLight = SeasonalPalette.valentines.chipFillLight
    static let chipTextLight = SeasonalPalette.valentines.chipTextLight
    static let chipFillDark = SeasonalPalette.valentines.chipFillDark
    static let chipTextDark = SeasonalPalette.valentines.chipTextDark

    static func backgroundHexes(dark: Bool) -> [String] {
        SeasonalPalette.valentines.backgroundHexes(dark: dark)
    }
    static func accentHex(dark: Bool) -> String { SeasonalPalette.valentines.accentHex(dark: dark) }
    static func accent(dark: Bool) -> Color { SeasonalPalette.valentines.accent(dark: dark) }
}

extension WheelATheme {
    /// Wheel A with the walnut rim and hub shifted to the seasonal color (grain and shading kept)
    /// and the bead, spokes, hub metal, frets, deflectors, and pointer in the theme metal.
    /// Track, ball and slice colors are the unchanged Wheel A ones.
    static func seasonal(_ theme: SeasonalTheme, dark: Bool) -> WheelATheme {
        let palette = theme.palette
        let stops = palette.stops(dark: dark)
        let base = forDarkMode(dark)
        return WheelATheme(
            rimOuter: stops[0], rimInner: stops[stops.count - 1],
            metal: palette.metal(dark: dark), metalHighlight: palette.metalHighlight,
            trackOuter: base.trackOuter, trackInner: base.trackInner,
            hubOuter: stops[0], hubInner: stops[stops.count - 1],
            pointer: palette.pointer(dark: dark), shadowOpacity: base.shadowOpacity,
            rimStops: stops)
    }

    static let valentinesLight = seasonal(.valentines, dark: false)
    static let valentinesDark = seasonal(.valentines, dark: true)
    static func valentines(dark: Bool) -> WheelATheme { seasonal(.valentines, dark: dark) }
}

private struct SeasonalThemeKey: EnvironmentKey {
    static let defaultValue: SeasonalTheme? = nil
}

extension EnvironmentValues {
    /// The Wheel A seasonal theme that is on (set once at the root of the app).
    var seasonalTheme: SeasonalTheme? {
        get { self[SeasonalThemeKey.self] }
        set { self[SeasonalThemeKey.self] = newValue }
    }

    /// True while the Valentine's Day 2027 theme is on.
    var valentinesTheme: Bool {
        get { seasonalTheme == .valentines }
        set { seasonalTheme = newValue ? .valentines : (seasonalTheme == .valentines ? nil : seasonalTheme) }
    }
}

/// Small holiday capsule under the Roulette subtitle. Decorative.
struct SeasonalBadge: View {
    let theme: SeasonalTheme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let palette = theme.palette
        HStack(spacing: DS.Space.xs) {
            if let symbol = theme.badgeSymbol {
                Image(systemName: symbol)
            }
            Text(theme.badgeTitle)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Color(hex: palette.badgeText(dark: dark)))
        .padding(.horizontal, DS.Space.m)
        .padding(.vertical, DS.Space.xs)
        .background(Capsule().fill(Color(hex: palette.badgeFill(dark: dark))))
        .overlay(Capsule().strokeBorder(Color(hex: palette.badgeOutline), lineWidth: 1))
        .accessibilityHidden(true)
        .accessibilityIdentifier(theme.badgeIdentifier)
    }
}

/// Valentine's badge, kept for the existing call sites.
struct ValentinesBadge: View {
    var body: some View { SeasonalBadge(theme: .valentines) }
}

/// Margin hearts (Valentine's) or soft seasonal bokeh (Halloween, Thanksgiving). Placed as
/// fractions of the screen so they stay clear of the wheel and the text. Static (no motion),
/// including under Reduce Motion and Low Power Mode.
struct SeasonalDecorations: View {
    let theme: SeasonalTheme
    @Environment(\.colorScheme) private var scheme

    private struct Spot { let x, y, size: Double; let mark: Bool; let tone: Int }
    /// x, y: centre as a fraction of width/height. size: diameter as a fraction of width.
    private static let spots: [Spot] = [
        Spot(x: 0.07, y: 0.165, size: 0.030, mark: true, tone: 0),
        Spot(x: 0.93, y: 0.175, size: 0.024, mark: true, tone: 0),
        Spot(x: 0.16, y: 0.150, size: 0.070, mark: false, tone: 0),
        Spot(x: 0.86, y: 0.145, size: 0.080, mark: false, tone: 1),
        Spot(x: 0.035, y: 0.66, size: 0.022, mark: true, tone: 0),
        Spot(x: 0.965, y: 0.70, size: 0.026, mark: true, tone: 0),
        Spot(x: 0.03, y: 0.60, size: 0.060, mark: false, tone: 1),
        Spot(x: 0.97, y: 0.63, size: 0.055, mark: false, tone: 0),
    ]

    var body: some View {
        let dark = scheme == .dark
        let palette = theme.palette
        let mark = Color(hex: palette.accentMark(dark: dark))
        let bokeh = palette.bokeh(dark: dark).map { Color(hex: $0) }
        let hearts = theme == .valentines
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ForEach(Array(Self.spots.enumerated()), id: \.offset) { _, spot in
                let d = w * spot.size
                Group {
                    if hearts && spot.mark {
                        Image(systemName: "heart.fill")
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(mark.opacity(dark ? 0.55 : 0.45))
                    } else if !bokeh.isEmpty {
                        Circle()
                            .fill(bokeh[spot.tone % bokeh.count].opacity(dark ? 0.22 : 0.30))
                            .blur(radius: d * 0.25)
                    }
                }
                .frame(width: d, height: d)
                .position(x: w * spot.x, y: h * spot.y)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Valentine's hearts and bokeh, kept for the existing call sites.
struct ValentinesDecorations: View {
    var body: some View { SeasonalDecorations(theme: .valentines) }
}

