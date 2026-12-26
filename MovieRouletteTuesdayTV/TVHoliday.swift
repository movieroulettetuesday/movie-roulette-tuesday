import MRTCore
import SwiftUI
import MRTShared

// December holiday skin (tvOS 1.1.1, skin only: no alternate icon on Apple TV).
// Same pure code as iOS Shared/Holiday.swift; the two merge into MRTKit with the 1.2 consolidation.
// Shared values with Android: /workspace/mrt-shared/holiday/README.md
// (bulb colors, 24 bulbs, 2.4 s twinkle, 36 flakes from seed 1225).

/// Dec 1 through Dec 30, local time. Pure, so tests can pin any date.
/// New Year owns Dec 31–Jan 2, so the December winter skin ends on Dec 30.
/// Holiday theme switch (same key as iOS Settings > Holidays).
enum HolidaySettings {
    static let theme = "settings.holidayTheme"
}

#if DEBUG
@MainActor private var holidayDateArgument: String? {
    let args = ProcessInfo.processInfo.arguments
    guard let i = args.firstIndex(of: "-MRTHolidayDate"), args.indices.contains(i + 1) else { return nil }
    return args[i + 1]
}
#endif

enum HolidaySeason {
    /// December winter skin: Dec 1–30 inclusive. Off on Dec 31, Jan 1, and Jan 2.
    static func isActive(_ date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.month, .day], from: date)
        return c.month == 12 && (1...30).contains(c.day ?? 0)
    }

    /// The season a date belongs to, named by its December's year.
    static func seasonYear(_ date: Date, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.year, .month], from: date)
        let year = c.year ?? 0
        return c.month == 12 ? year : year - 1
    }

    /// "Now", or the `-MRTHolidayDate yyyy-MM-dd` override in DEBUG builds (UI tests, screenshots).
    @MainActor static var now: Date {
        #if DEBUG
        if let override = holidayDateArgument {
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
        guard holidayDateArgument != nil else { return false }
        #endif
        return isActive(now)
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

/// Whether the skin is on and whether it may move (off under Reduce Motion).
struct HolidaySkin: Equatable {
    var active: Bool
    var animate: Bool
    static let off = HolidaySkin(active: false, animate: false)
    static func resolve(inSeason: Bool, themeOn: Bool, reduceMotion: Bool) -> HolidaySkin {
        inSeason && themeOn ? HolidaySkin(active: true, animate: !reduceMotion) : .off
    }
}

/// A token that restarts the holiday animations. A pausable TimelineView can stay paused after
/// a trip to the background (the 1.1.1 freeze), so every return to the foreground bumps
/// `resumeCount`, which the snow and wheel lights use as their `.id`. Apple TV has no Low Power
/// Mode, so unlike iOS `HolidayMotion` there is no power flag to re-read.
struct HolidayMotion: Equatable {
    private(set) var resumeCount = 0
    mutating func resume() { resumeCount += 1 }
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
                    let r = f.radius * 2.5 // 10-foot screen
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

/// Which wheel face the Roulette tab shows: classic through Jan 1, 2027, Wheel A (walnut, brass,
/// ball) from Jan 2 onward. The December winter skin runs Dec 1–30 on the classic wheel.
enum WheelStyle: Equatable {
    case classic
    case wheelA

    /// Classic through Jan 1, 2027, Wheel A from Jan 2.
    static func resolve(date: Date, calendar: Calendar = .current) -> WheelStyle {
        var c = DateComponents()
        c.year = 2027
        c.month = 1
        c.day = 2
        guard let cutoff = calendar.date(from: c) else { return .classic }
        return date >= cutoff ? .wheelA : .classic
    }

    /// Active wheel for this launch. `-MRTWheelA` forces Wheel A in DEBUG (tests, screenshots).
    @MainActor static var current: WheelStyle {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-MRTWheelA") { return .wheelA }
        #endif
        return resolve(date: HolidaySeason.now)
    }
}


// MARK: - Valentine's Day 2027 theme (tvOS 1.4)
// Same theme as iOS: Feb 7 through Feb 15, 2027, inclusive, local time, behind the Holidays switch.
// Tokens live in MRTCore (`ValentinesPalette`). Date math lives in `SeasonalCalendar`.

/// Pure, so tests can pin any date.
enum ValentinesSeason {
    static let year = 2027
    static let firstDay = 7
    static let lastDay = 15

    static func isActive(_ date: Date, calendar: Calendar = .current) -> Bool {
        SeasonalCalendar.isActive(.valentines, on: date, calendar: calendar)
    }

    /// Debug builds show the theme only when a test or screenshot pins a date with
    /// `-MRTHolidayDate yyyy-MM-dd`, like the December skin. Release builds follow the calendar.
    @MainActor static var isActiveNow: Bool {
        SeasonalHolidayClock.wheelAHolidayNow == .valentines
    }
}

/// Debug builds show Wheel A seasonal themes only when a test or screenshot pins a date.
enum SeasonalHolidayClock {
    @MainActor static var holidayNow: SeasonalHoliday? {
        #if DEBUG
        guard holidayDateArgument != nil else { return nil }
        #endif
        return SeasonalCalendar.holiday(on: HolidaySeason.now)
    }

    @MainActor static var wheelAHolidayNow: SeasonalHoliday? {
        guard let holiday = holidayNow, holiday.isWheelATheme else { return nil }
        return holiday
    }
}

private struct SeasonalHolidayKey: EnvironmentKey {
    static let defaultValue: SeasonalHoliday? = nil
}

private struct ValentinesThemeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The Wheel A seasonal theme that is on (set once at the root of the TV app).
    var seasonalHoliday: SeasonalHoliday? {
        get { self[SeasonalHolidayKey.self] }
        set { self[SeasonalHolidayKey.self] = newValue }
    }

    /// True while the Valentine's Day 2027 theme is on (set once at the root of the TV app).
    var valentinesTheme: Bool {
        get { self[ValentinesThemeKey.self] }
        set { self[ValentinesThemeKey.self] = newValue }
    }
}

/// Small holiday capsule under the home tagline. Decorative.
struct SeasonalBadge: View {
    let holiday: SeasonalHoliday
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        if let palette = SeasonalTheme.palette(for: holiday) {
            HStack(spacing: DS.Space.m) {
                badgeIcon(palette)
                Text(holiday.badgeTitle)
            }
            .font(.system(size: 30, weight: .semibold))
            .foregroundStyle(Color(hex: palette.badgeTextHex(dark: dark)))
            .padding(.horizontal, DS.Space.xxl)
            .padding(.vertical, DS.Space.m)
            .background(Capsule().fill(Color(hex: palette.badgeFillHex(dark: dark))))
            .overlay(Capsule().strokeBorder(Color(hex: palette.badgeOutline), lineWidth: 2))
            .accessibilityHidden(true)
            .accessibilityIdentifier(holiday == .valentines ? "tv.valentines.badge" : "tv.seasonal.badge")
        }
    }

    @ViewBuilder
    private func badgeIcon(_ palette: SeasonalPalette) -> some View {
        if palette.usesEggIcon {
            EasterEggIcon()
                .frame(width: 28, height: 34)
        } else if let symbol = palette.badgeSymbol {
            Image(systemName: symbol)
        }
    }
}

/// Small "heart Valentine's Day" capsule under the home tagline. Decorative.
struct ValentinesBadge: View {
    var body: some View { SeasonalBadge(holiday: .valentines) }
}

/// Simple egg silhouette for the Easter badge. Static.
private struct EasterEggIcon: View {
    var body: some View {
        Canvas { gc, size in
            var egg = Path()
            egg.addEllipse(in: CGRect(x: size.width * 0.12, y: 0, width: size.width * 0.76, height: size.height))
            gc.fill(egg, with: .foreground)
        }
        .accessibilityHidden(true)
    }
}

/// Soft seasonal marks along the top band and screen edges, clear of the wheel and the text.
/// Static (no motion), including under Reduce Motion.
struct SeasonalDecorations: View {
    let holiday: SeasonalHoliday
    @Environment(\.colorScheme) private var scheme

    private struct Spot { let x, y, size: Double; let icon: Bool; let tone: Int }
    private static let spots: [Spot] = [
        Spot(x: 0.05, y: 0.08, size: 0.018, icon: true, tone: 0),
        Spot(x: 0.95, y: 0.09, size: 0.016, icon: true, tone: 0),
        Spot(x: 0.12, y: 0.06, size: 0.045, icon: false, tone: 0),
        Spot(x: 0.88, y: 0.05, size: 0.050, icon: false, tone: 1),
        Spot(x: 0.025, y: 0.62, size: 0.014, icon: true, tone: 0),
        Spot(x: 0.975, y: 0.66, size: 0.016, icon: true, tone: 0),
        Spot(x: 0.02, y: 0.52, size: 0.040, icon: false, tone: 1),
        Spot(x: 0.98, y: 0.55, size: 0.038, icon: false, tone: 0),
    ]

    var body: some View {
        let dark = scheme == .dark
        if let palette = SeasonalTheme.palette(for: holiday) {
            let icon = Color(hex: dark
                ? (holiday == .valentines ? ValentinesPalette.heartDark : palette.accentDark)
                : (holiday == .valentines ? ValentinesPalette.heartLight : palette.accentLight))
            let bokeh = palette.bokehHexes(dark: dark).map { Color(hex: $0) }
            GeometryReader { proxy in
                let w = proxy.size.width, h = proxy.size.height
                ForEach(Array(Self.spots.enumerated()), id: \.offset) { _, spot in
                    let d = w * spot.size
                    Group {
                        if spot.icon, let symbol = palette.marginSymbol {
                            Image(systemName: symbol)
                                .resizable()
                                .scaledToFit()
                                .foregroundStyle(icon.opacity(dark ? 0.55 : 0.45))
                        } else if spot.icon, palette.usesEggIcon {
                            EasterEggIcon()
                                .foregroundStyle(icon.opacity(dark ? 0.55 : 0.45))
                        } else {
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
}

/// A few small hearts and soft bokeh circles along the top band and screen edges, clear of the
/// wheel and the text. Static (no motion).
struct ValentinesDecorations: View {
    var body: some View { SeasonalDecorations(holiday: .valentines) }
}

