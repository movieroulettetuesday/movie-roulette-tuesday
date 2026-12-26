import Foundation

/// One saved playback position for a podcast episode.
public struct EpisodeResumeRecord: Codable, Equatable, Sendable {
    public var position: TimeInterval
    public var duration: TimeInterval?
    /// Seconds since 1970; used to prune the oldest entries when the store is full.
    public var updatedAt: TimeInterval

    public init(position: TimeInterval, duration: TimeInterval?, updatedAt: TimeInterval) {
        self.position = position
        self.duration = duration
        self.updatedAt = updatedAt
    }
}

/// Per-episode resume positions in UserDefaults. UI-free so it can be tested
/// without `AVPlayer`. Writes during playback are throttled; pause, stop,
/// episode switch, and backgrounding force an immediate save.
public final class EpisodeResumeStore {
    public static let defaultsKey = "episode.playback.resume"
    public static let saveInterval: TimeInterval = 5
    public static let finishedFraction: Double = 0.95
    public static let finishedRemaining: TimeInterval = 30
    public static let maxEntries = 40
    /// Positions shorter than this are treated as the start of the episode.
    public static let minimumResumePosition: TimeInterval = 1

    private let defaults: UserDefaults
    private var lastSavedAt: [String: Date] = [:]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Saved position for `episodeID`, if one is stored and still worth resuming.
    public func position(for episodeID: String) -> TimeInterval? {
        records()[episodeID]?.position
    }

    /// Resume offset clamped to `[0, duration)`, or `nil` when playback should start at `0:00`.
    public func resumePosition(for episodeID: String, duration: TimeInterval?) -> TimeInterval? {
        guard let record = records()[episodeID] else { return nil }
        let knownDuration = Self.positiveDuration(duration) ?? Self.positiveDuration(record.duration)
        if Self.isFinished(position: record.position, duration: knownDuration) {
            return nil
        }
        let clamped = Self.clampedResumePosition(record.position, duration: knownDuration)
        guard clamped >= Self.minimumResumePosition else { return nil }
        return clamped
    }

    /// Saves `position` for `episodeID`. Throttled unless `force` is true.
    /// Finished positions are cleared instead of stored.
    @discardableResult
    public func save(
        episodeID: String,
        position: TimeInterval,
        duration: TimeInterval?,
        now: Date = Date(),
        force: Bool = false
    ) -> Bool {
        guard !episodeID.isEmpty else { return false }
        let knownDuration = Self.positiveDuration(duration)
        let safePosition = position.isFinite ? max(0, position) : 0

        if Self.isFinished(position: safePosition, duration: knownDuration) {
            clear(episodeID: episodeID)
            return true
        }

        if !force, let last = lastSavedAt[episodeID], now.timeIntervalSince(last) < Self.saveInterval {
            return false
        }

        var all = records()
        all[episodeID] = EpisodeResumeRecord(
            position: safePosition,
            duration: knownDuration,
            updatedAt: now.timeIntervalSince1970
        )
        prune(&all)
        persist(all)
        lastSavedAt[episodeID] = now
        return true
    }

    public func clear(episodeID: String) {
        var all = records()
        all.removeValue(forKey: episodeID)
        persist(all)
        lastSavedAt.removeValue(forKey: episodeID)
    }

    /// True when `position` is at least 95% of a known duration, or within the
    /// last 30 seconds of a duration longer than 30 seconds.
    public static func isFinished(position: TimeInterval, duration: TimeInterval?) -> Bool {
        guard position.isFinite, position > 0,
              let duration, duration.isFinite, duration > 0 else {
            return false
        }
        if position >= duration * finishedFraction {
            return true
        }
        if duration > finishedRemaining, duration - position <= finishedRemaining {
            return true
        }
        return false
    }

    /// Clamps a resume offset into `[0, duration)` when duration is known.
    public static func clampedResumePosition(_ position: TimeInterval, duration: TimeInterval?) -> TimeInterval {
        guard position.isFinite else { return 0 }
        let floor = max(0, position)
        guard let duration, duration.isFinite, duration > 0 else { return floor }
        if floor >= duration {
            return max(0, duration - 0.001)
        }
        return min(floor, duration - 0.001)
    }

    public func storedCount() -> Int {
        records().count
    }

    // MARK: - Private

    private func records() -> [String: EpisodeResumeRecord] {
        guard let data = defaults.data(forKey: Self.defaultsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: EpisodeResumeRecord].self, from: data)) ?? [:]
    }

    private func persist(_ records: [String: EpisodeResumeRecord]) {
        if records.isEmpty {
            defaults.removeObject(forKey: Self.defaultsKey)
            return
        }
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    private func prune(_ records: inout [String: EpisodeResumeRecord]) {
        records = records.filter { _, record in
            !Self.isFinished(position: record.position, duration: record.duration)
        }
        guard records.count > Self.maxEntries else { return }
        let overflow = records.count - Self.maxEntries
        let oldest = records.sorted { $0.value.updatedAt < $1.value.updatedAt }.prefix(overflow)
        for entry in oldest {
            records.removeValue(forKey: entry.key)
            lastSavedAt.removeValue(forKey: entry.key)
        }
    }

    private static func positiveDuration(_ duration: TimeInterval?) -> TimeInterval? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        return duration
    }
}
