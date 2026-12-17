import SwiftUI
import UIKit
import MRTCore
import MRTShared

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
