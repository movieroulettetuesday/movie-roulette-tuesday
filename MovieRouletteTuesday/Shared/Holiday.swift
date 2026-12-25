import SwiftUI
import UIKit
import MRTCore

// December holiday skin (1.1.1). Shared values with Android: /workspace/mrt-shared/holiday/README.md
// (bulb colors, 24 bulbs, 2.4 s twinkle, 36 flakes from seed 1225).

/// Dec 1 through Jan 1, local time. Pure, so tests can pin any date.
enum HolidaySeason {
    static func isActive(_ date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.month, .day], from: date)
        return c.month == 12 || (c.month == 1 && c.day == 1)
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

/// Which wheel the Roulette tab draws. The December skin keeps running on the classic wheel through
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


// MARK: - Valentine's Day 2027 theme (1.4)
// Approved mockups: /workspace/mrt-app/drafts/1.4-valentines/README.md. Shared tokens with Android.
// Feb 7 through Feb 15, 2027, inclusive, local time. Uses the same Settings > Holidays switch
// as the December skin. Wheel A only (Wheel A is the default from Jan 2, 2027).

/// Pure, so tests can pin any date.
enum ValentinesSeason {
    static let year = 2027
    static let firstDay = 7
    static let lastDay = 15

    static func isActive(_ date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        guard c.year == year, c.month == 2, let day = c.day else { return false }
        return (firstDay...lastDay).contains(day)
    }

    /// Debug builds show the theme only when a test or screenshot pins a date with
    /// `-MRTHolidayDate yyyy-MM-dd`, like the December skin. Release builds follow the calendar.
    @MainActor static var isActiveNow: Bool {
        #if DEBUG
        guard DebugLaunch.value(for: "-MRTHolidayDate") != nil else { return false }
        #endif
        return isActive(HolidaySeason.now)
    }

    /// The theme is on: in the window and the Holidays switch is on.
    @MainActor static func isOn(themeOn: Bool) -> Bool { themeOn && isActiveNow }
}

/// Approved Light/Dark hex tokens. Colors are "#RRGGBB".
enum ValentinesPalette {
    static let backgroundTopLight = "#FEF9F7"
    static let backgroundBottomLight = "#F1E0DE"
    static let backgroundTopDark = "#100C0F"
    static let backgroundBottomDark = "#2E0B0F"
    static let accentLight = "#9B3A50"
    static let accentDark = "#A7425A"
    static let velvet = "#6E2A3A"
    /// Velvet rim, outer edge to inner edge.
    static let rimStops = ["#441A24", "#551F2C", "#662735", "#732B3C"]
    static let champagneLight = "#BB8F45"
    static let champagneDark = "#CDA155"
    static let champagneHighlight = "#F6E6C4"
    static let pointerLight = "#E1C18B"
    static let pointerDark = "#E7CB96"
    static let badgeFillLight = "#FBECEE"
    static let badgeFillDark = "#2A1A20"
    static let badgeOutline = "#C9A46A"
    static let badgeTextLight = "#8A3044"
    static let badgeTextDark = "#F1C9D1"
    static let heartLight = "#B8455E"
    static let heartDark = "#E08A9C"
    static let bokehLight = ["#E7A9B6", "#E9CF9C"]
    static let bokehDark = ["#B8506A", "#D9B36E"]
    static let chipFillLight = "#F7E3E6"
    static let chipTextLight = "#69273A"
    /// Dark Mode chips were not mocked: the badge fill and text, which pass AA (11.06:1).
    static let chipFillDark = badgeFillDark
    static let chipTextDark = badgeTextDark

    static func backgroundHexes(dark: Bool) -> [String] {
        dark ? [backgroundTopDark, backgroundBottomDark] : [backgroundTopLight, backgroundBottomLight]
    }
    static func accentHex(dark: Bool) -> String { dark ? accentDark : accentLight }
    static func accent(dark: Bool) -> Color { Color(hex: accentHex(dark: dark)) }
}

extension WheelATheme {
    /// Wheel A with the walnut rim and hub shifted to velvet rose (grain and shading kept) and the
    /// brass bead, spokes, hub metal, frets and deflectors, and the pointer in champagne gold.
    /// Track, ball and slice colors are the unchanged Wheel A ones.
    static let valentinesLight = WheelATheme(
        rimOuter: ValentinesPalette.rimStops[0], rimInner: ValentinesPalette.rimStops[3],
        metal: ValentinesPalette.champagneLight, metalHighlight: ValentinesPalette.champagneHighlight,
        trackOuter: light.trackOuter, trackInner: light.trackInner,
        hubOuter: ValentinesPalette.rimStops[0], hubInner: ValentinesPalette.rimStops[3],
        pointer: ValentinesPalette.pointerLight, shadowOpacity: light.shadowOpacity,
        rimStops: ValentinesPalette.rimStops)
    static let valentinesDark = WheelATheme(
        rimOuter: ValentinesPalette.rimStops[0], rimInner: ValentinesPalette.rimStops[3],
        metal: ValentinesPalette.champagneDark, metalHighlight: ValentinesPalette.champagneHighlight,
        trackOuter: dark.trackOuter, trackInner: dark.trackInner,
        hubOuter: ValentinesPalette.rimStops[0], hubInner: ValentinesPalette.rimStops[3],
        pointer: ValentinesPalette.pointerDark, shadowOpacity: dark.shadowOpacity,
        rimStops: ValentinesPalette.rimStops)

    static func valentines(dark: Bool) -> WheelATheme { dark ? .valentinesDark : .valentinesLight }
}

private struct ValentinesThemeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True while the Valentine's Day 2027 theme is on (set once at the root of the app).
    var valentinesTheme: Bool {
        get { self[ValentinesThemeKey.self] }
        set { self[ValentinesThemeKey.self] = newValue }
    }
}

/// Small "♥ Valentine's Day" capsule under the Roulette subtitle. Decorative.
struct ValentinesBadge: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        HStack(spacing: 5) {
            Image(systemName: "heart.fill")
            Text("Valentine's Day")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Color(hex: dark ? ValentinesPalette.badgeTextDark : ValentinesPalette.badgeTextLight))
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color(hex: dark ? ValentinesPalette.badgeFillDark : ValentinesPalette.badgeFillLight)))
        .overlay(Capsule().strokeBorder(Color(hex: ValentinesPalette.badgeOutline), lineWidth: 1))
        .accessibilityHidden(true)
        .accessibilityIdentifier("valentines-badge")
    }
}

/// A few small hearts and soft bokeh circles in the header band and side margins. Placed as
/// fractions of the screen so they stay clear of the wheel and the text. Static (no motion).
struct ValentinesDecorations: View {
    @Environment(\.colorScheme) private var scheme

    private struct Spot { let x, y, size: Double; let heart: Bool; let tone: Int }
    /// x, y: centre as a fraction of width/height. size: diameter as a fraction of width.
    private static let spots: [Spot] = [
        Spot(x: 0.07, y: 0.165, size: 0.030, heart: true, tone: 0),
        Spot(x: 0.93, y: 0.175, size: 0.024, heart: true, tone: 0),
        Spot(x: 0.16, y: 0.150, size: 0.070, heart: false, tone: 0),
        Spot(x: 0.86, y: 0.145, size: 0.080, heart: false, tone: 1),
        Spot(x: 0.035, y: 0.66, size: 0.022, heart: true, tone: 0),
        Spot(x: 0.965, y: 0.70, size: 0.026, heart: true, tone: 0),
        Spot(x: 0.03, y: 0.60, size: 0.060, heart: false, tone: 1),
        Spot(x: 0.97, y: 0.63, size: 0.055, heart: false, tone: 0),
    ]

    var body: some View {
        let dark = scheme == .dark
        let heart = Color(hex: dark ? ValentinesPalette.heartDark : ValentinesPalette.heartLight)
        let bokeh = (dark ? ValentinesPalette.bokehDark : ValentinesPalette.bokehLight).map { Color(hex: $0) }
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ForEach(Array(Self.spots.enumerated()), id: \.offset) { _, spot in
                let d = w * spot.size
                Group {
                    if spot.heart {
                        Image(systemName: "heart.fill")
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(heart.opacity(dark ? 0.55 : 0.45))
                    } else {
                        Circle()
                            .fill(bokeh[spot.tone].opacity(dark ? 0.22 : 0.30))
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

