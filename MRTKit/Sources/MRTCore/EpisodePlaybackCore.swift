import Foundation

/// Pure Foundation helpers for episode audio URL validation, duration parsing,
/// seek clamping, and time formatting. UI-free so it builds and tests cleanly in MRTCore.
public enum EpisodePlaybackCore {
    /// Returns the URL only when it has an http/https scheme and a non-empty host.
    public static func validatedAudioURL(_ url: URL?) -> URL? {
        guard let url,
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    /// Parses a raw string into a validated http(s) audio URL.
    public static func validatedAudioURL(string raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else { return nil }
        return validatedAudioURL(url)
    }

    /// Validated audio URL for a podcast episode, if present.
    public static func audioURL(for episode: PodcastEpisode) -> URL? {
        validatedAudioURL(episode.audioURL)
    }

    /// Returns true if an RSS `<enclosure>` MIME type is acceptable for audio playback.
    /// An omitted/empty type is accepted when the URL itself is valid; explicit non-audio
    /// types (e.g. `image/jpeg`, `video/mp4`) are rejected.
    public static func isAudioEnclosureType(_ mimeType: String?) -> Bool {
        guard let raw = mimeType?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return true
        }
        return raw.lowercased().hasPrefix("audio/")
    }

    /// Parses `<itunes:duration>` values: seconds ("3612", "3612.5"), "MM:SS", or "HH:MM:SS".
    /// Returns nil for empty, malformed, zero, or negative values.
    public static func parseDuration(_ raw: String) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        let seconds: TimeInterval?
        switch parts.count {
        case 1:
            seconds = TimeInterval(parts[0])
        case 2:
            if let m = TimeInterval(parts[0]), let s = TimeInterval(parts[1]), m >= 0, s >= 0 {
                seconds = m * 60 + s
            } else {
                seconds = nil
            }
        case 3:
            if let h = TimeInterval(parts[0]), let m = TimeInterval(parts[1]), let s = TimeInterval(parts[2]),
               h >= 0, m >= 0, s >= 0 {
                seconds = h * 3600 + m * 60 + s
            } else {
                seconds = nil
            }
        default:
            seconds = nil
        }

        guard let value = seconds, value.isFinite, value > 0 else { return nil }
        return value
    }

    /// Clamps a seek target to `0...duration` when duration is positive, or `>= 0` otherwise.
    public static func clampedSeekTime(_ target: TimeInterval, duration: TimeInterval?) -> TimeInterval {
        guard target.isFinite else { return 0 }
        let floor = max(0, target)
        if let duration, duration.isFinite, duration > 0 {
            return min(floor, duration)
        }
        return floor
    }

    /// Allowed in-app playback rates for tvOS episode audio.
    public static let playbackRates: [Float] = [1.0, 1.25, 1.5, 2.0]

    /// Default rate when nothing is stored or a stored value is invalid.
    public static let defaultPlaybackRate: Float = 1.0

    /// How often active playback writes the resume position.
    public static let resumeSaveInterval: TimeInterval = 5

    /// Treat an episode as finished when this fraction of a known duration has played.
    public static let finishedProgressThreshold: Double = 0.95

    /// Treat an episode as finished when this many seconds (or fewer) remain.
    public static let finishedRemainingThreshold: TimeInterval = 30

    /// Returns `rate` when it is one of `playbackRates`; otherwise `defaultPlaybackRate`.
    public static func sanitizedPlaybackRate(_ rate: Float) -> Float {
        playbackRates.contains(rate) ? rate : defaultPlaybackRate
    }

    /// Next rate in the 1× → 1.25× → 1.5× → 2× → 1× cycle.
    public static func nextPlaybackRate(after rate: Float) -> Float {
        let current = sanitizedPlaybackRate(rate)
        guard let index = playbackRates.firstIndex(of: current) else { return defaultPlaybackRate }
        return playbackRates[(index + 1) % playbackRates.count]
    }

    /// Compact label for a playback rate, e.g. "1×", "1.25×", "1.5×", "2×".
    public static func playbackRateLabel(_ rate: Float) -> String {
        switch sanitizedPlaybackRate(rate) {
        case 1.25: return "1.25×"
        case 1.5: return "1.5×"
        case 2.0: return "2×"
        default: return "1×"
        }
    }

    /// Now Playing rate: `0` while paused, otherwise the chosen speed.
    public static func nowPlayingPlaybackRate(isPlaying: Bool, rate: Float) -> Float {
        isPlaying ? sanitizedPlaybackRate(rate) : 0
    }

    /// True when a known duration is ≥95% complete or within the last 30 seconds.
    public static func shouldClearResumePosition(currentTime: TimeInterval, duration: TimeInterval?) -> Bool {
        guard currentTime.isFinite, currentTime >= 0,
              let duration, duration.isFinite, duration > 0 else {
            return false
        }
        if currentTime / duration >= finishedProgressThreshold { return true }
        if duration - currentTime <= finishedRemainingThreshold { return true }
        return false
    }

    /// Resume start time clamped to `[0, duration)`. Finished or invalid saved
    /// positions start at `0` so a replay begins at the top of the episode.
    public static func clampedResumeTime(_ saved: TimeInterval?, duration: TimeInterval?) -> TimeInterval {
        guard let saved, saved.isFinite, saved > 0 else { return 0 }
        if shouldClearResumePosition(currentTime: saved, duration: duration) { return 0 }
        if let duration, duration.isFinite, duration > 0 {
            if saved >= duration { return 0 }
            return saved
        }
        return saved
    }

    /// Formats a time interval as "M:SS" or "H:MM:SS" (e.g. "0:00", "12:34", "1:05:09").
    public static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}
