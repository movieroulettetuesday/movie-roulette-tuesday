import Foundation

/// Spoken-audio playback speeds for in-app episode listening.
/// Persistence is UserDefaults-backed so the chosen rate survives app restarts
/// and can be unit-tested with an injectable suite.
public enum EpisodePlaybackRate {
    public static let speeds: [Float] = [1.0, 1.25, 1.5, 2.0]
    public static let defaultRate: Float = 1.0
    public static let defaultsKey = "episode.playback.rate"

    /// Snaps an arbitrary rate onto the supported set, falling back to `1×`.
    public static func normalized(_ rate: Float) -> Float {
        guard rate.isFinite else { return defaultRate }
        if let match = speeds.first(where: { abs($0 - rate) < 0.001 }) {
            return match
        }
        return defaultRate
    }

    /// Next speed in the `1× → 1.25× → 1.5× → 2× → 1×` cycle.
    public static func next(after rate: Float) -> Float {
        let current = normalized(rate)
        guard let index = speeds.firstIndex(where: { abs($0 - current) < 0.001 }) else {
            return defaultRate
        }
        return speeds[(index + 1) % speeds.count]
    }

    /// Compact label used on the Now Playing speed control (`1×`, `1.25×`, …).
    public static func label(for rate: Float) -> String {
        switch normalized(rate) {
        case 1.25: return "1.25×"
        case 1.5: return "1.5×"
        case 2.0: return "2×"
        default: return "1×"
        }
    }

    /// VoiceOver phrase for the current speed.
    public static func accessibilityLabel(for rate: Float) -> String {
        switch normalized(rate) {
        case 1.25: return "1.25 times"
        case 1.5: return "1.5 times"
        case 2.0: return "2 times"
        default: return "1 time"
        }
    }

    /// Now Playing / lock-screen rate: `0` when paused, otherwise the chosen speed.
    public static func nowPlayingRate(isPlaying: Bool, speed: Float) -> Float {
        isPlaying ? normalized(speed) : 0
    }

    public static func load(from defaults: UserDefaults) -> Float {
        if defaults.object(forKey: defaultsKey) == nil {
            return defaultRate
        }
        return normalized(defaults.float(forKey: defaultsKey))
    }

    public static func save(_ rate: Float, to defaults: UserDefaults) {
        defaults.set(normalized(rate), forKey: defaultsKey)
    }
}
