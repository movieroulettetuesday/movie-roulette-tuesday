import Foundation

/// Bidirectional sync payload exchanged between the iPhone and Apple Watch apps
/// over WatchConnectivity (`updateApplicationContext`, `transferUserInfo`, and
/// live `sendMessage`).
///
/// Serialized as a single JSON `Data` blob under `WatchSyncPayload.messageKey`
/// so every WatchConnectivity transport receives an identical, property-list-safe
/// dictionary.
public struct WatchSyncPayload: Codable, Equatable, Sendable {
    public static let schemaVersion = 1
    public static let messageKey = "mrtWatchSyncPayload"

    public var version: Int
    public var sentAt: Date
    /// Recent detailed spin results, chronological (oldest first), capped to
    /// `WatchSyncMerge.maxSyncedSpins` so the payload stays compact.
    public var spinResults: [SpinResult]
    /// Personal ratings and watchlist entries keyed by movie id.
    public var personalEntries: [String: PersonalMovieEntry]
    /// Tombstones for movies explicitly cleared on one device (`movieId -> clearedAt`)
    /// so a stale copy on the other device does not resurrect them.
    public var clearedPersonalMovieIds: [String: Date]

    public init(
        version: Int = Self.schemaVersion,
        sentAt: Date = Date(),
        spinResults: [SpinResult] = [],
        personalEntries: [String: PersonalMovieEntry] = [:],
        clearedPersonalMovieIds: [String: Date] = [:]
    ) {
        self.version = version
        self.sentAt = sentAt
        if spinResults.count > WatchSyncMerge.maxSyncedSpins {
            self.spinResults = Array(spinResults.suffix(WatchSyncMerge.maxSyncedSpins))
        } else {
            self.spinResults = spinResults
        }
        self.personalEntries = personalEntries.filter { !$0.value.isEmpty }
        self.clearedPersonalMovieIds = clearedPersonalMovieIds
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case sentAt
        case spinResults
        case personalEntries
        case clearedPersonalMovieIds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? Self.schemaVersion
        sentAt = (try? c.decodeIfPresent(Date.self, forKey: .sentAt)) ?? Date()
        spinResults = (try? c.decodeIfPresent([SpinResult].self, forKey: .spinResults)) ?? []
        let rawEntries = (try? c.decodeIfPresent([String: PersonalMovieEntry].self, forKey: .personalEntries)) ?? [:]
        personalEntries = rawEntries.filter { !$0.value.isEmpty }
        clearedPersonalMovieIds = (try? c.decodeIfPresent([String: Date].self, forKey: .clearedPersonalMovieIds)) ?? [:]
    }

    public func encodedData() throws -> Data {
        try Self.encoder.encode(self)
    }

    public static func decode(from data: Data) throws -> WatchSyncPayload {
        try Self.decoder.decode(WatchSyncPayload.self, from: data)
    }

    public func encodedDictionary() throws -> [String: Any] {
        [Self.messageKey: try encodedData()]
    }

    public static func decode(from dictionary: [String: Any]) throws -> WatchSyncPayload? {
        guard let data = dictionary[Self.messageKey] as? Data else { return nil }
        return try decode(from: data)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        JSONDecoder()
    }
}

/// Pure, deterministic, conflict-free merge rules for iPhone <-> Watch sync.
public enum WatchSyncMerge {
    /// Maximum detailed spin records carried in a single WatchConnectivity snapshot.
    /// Keeps payloads well below WCSession's applicationContext size limit.
    public static let maxSyncedSpins = 200

    /// Merges remote spin results into a local `SpinHistoryLog` without losing
    /// offline spins made on either device.
    ///
    /// Deduplicates by `SpinResult.id` (and near-identical timestamp + movie +
    /// category), sorts chronologically, preserves local archive counts, and
    /// compacts overflow into the archive when `detailLimit` is exceeded.
    public static func mergeSpinLog(
        local: SpinHistoryLog,
        remoteSpins: [SpinResult],
        detailLimit: Int = SpinHistoryLog.defaultDetailLimit
    ) -> (log: SpinHistoryLog, changed: Bool) {
        guard !remoteSpins.isEmpty else {
            return (local, false)
        }
        var merged = local.results
        var seenIDs = Set(merged.map(\.id))
        var addedAny = false

        for spin in remoteSpins {
            if seenIDs.contains(spin.id) { continue }
            if merged.contains(where: { isNearDuplicate($0, spin) }) { continue }
            seenIDs.insert(spin.id)
            merged.append(spin)
            addedAny = true
        }

        guard addedAny else {
            return (local, false)
        }

        merged.sort(by: chronologicalOrder)
        var nextLog = SpinHistoryLog(results: merged, archive: local.archive)
        nextLog.compact(detailLimit: detailLimit)
        return (nextLog, nextLog != local)
    }

    /// Merges two spin arrays chronologically (oldest first), deduplicating by id
    /// and capping to the newest `limit` items.
    public static func mergeSpinResults(
        local: [SpinResult],
        remote: [SpinResult],
        limit: Int = SpinHistoryLog.defaultDetailLimit
    ) -> (results: [SpinResult], changed: Bool) {
        var combined = local
        var seenIDs = Set(combined.map(\.id))
        var addedAny = false

        for spin in remote {
            if seenIDs.contains(spin.id) { continue }
            if combined.contains(where: { isNearDuplicate($0, spin) }) { continue }
            seenIDs.insert(spin.id)
            combined.append(spin)
            addedAny = true
        }

        guard addedAny else {
            return (local, false)
        }

        combined.sort(by: chronologicalOrder)
        let cap = max(0, limit)
        if combined.count > cap {
            combined = Array(combined.suffix(cap))
        }
        return (combined, combined != local)
    }

    /// Conflict-free bidirectional merge of personal ratings & watchlist entries.
    ///
    /// - Offline additions on either device are union-merged.
    /// - Conflicting edits for the same movie resolve by last-write-wins (`updatedAt`),
    ///   with a deterministic tie-breaker favoring entries with more information.
    /// - Explicit removals recorded in tombstones beat older entries (`clearedAt > updatedAt`),
    ///   while newer re-additions override older tombstones.
    public static func mergePersonalRatings(
        local: PersonalRatings,
        remote: [String: PersonalMovieEntry],
        localTombstones: [String: Date] = [:],
        remoteTombstones: [String: Date] = [:]
    ) -> (ratings: PersonalRatings, tombstones: [String: Date], changed: Bool) {
        var mergedTombstones = localTombstones
        for (movieId, remoteClearedAt) in remoteTombstones {
            if let existing = mergedTombstones[movieId] {
                if remoteClearedAt > existing {
                    mergedTombstones[movieId] = remoteClearedAt
                }
            } else {
                mergedTombstones[movieId] = remoteClearedAt
            }
        }

        let allMovieIDs = Set(local.entries.keys).union(remote.keys)
        var nextEntries: [String: PersonalMovieEntry] = [:]

        for movieId in allMovieIDs {
            let localEntry = local.entries[movieId].flatMap { $0.isEmpty ? nil : $0 }
            let remoteEntry = remote[movieId].flatMap { $0.isEmpty ? nil : $0 }
            guard let winner = preferredEntry(local: localEntry, remote: remoteEntry) else {
                continue
            }
            if let clearedAt = mergedTombstones[movieId], clearedAt > winner.updatedAt {
                continue
            }
            nextEntries[movieId] = winner
            if let clearedAt = mergedTombstones[movieId], clearedAt <= winner.updatedAt {
                mergedTombstones.removeValue(forKey: movieId)
            }
        }

        let mergedRatings = PersonalRatings(entries: nextEntries)
        let changed = mergedRatings != local || mergedTombstones != localTombstones
        return (mergedRatings, mergedTombstones, changed)
    }

    private static func preferredEntry(
        local: PersonalMovieEntry?,
        remote: PersonalMovieEntry?
    ) -> PersonalMovieEntry? {
        switch (local, remote) {
        case (nil, nil):
            return nil
        case let (l?, nil):
            return l
        case let (nil, r?):
            return r
        case let (l?, r?):
            if l.updatedAt > r.updatedAt { return l }
            if r.updatedAt > l.updatedAt { return r }
            let lScore = richnessScore(l)
            let rScore = richnessScore(r)
            if lScore != rScore { return lScore > rScore ? l : r }
            return l
        }
    }

    private static func richnessScore(_ entry: PersonalMovieEntry) -> Int {
        (entry.halfStars != nil ? 2 : 0) + (entry.status != nil ? 1 : 0)
    }

    private static func isNearDuplicate(_ a: SpinResult, _ b: SpinResult) -> Bool {
        a.movieId == b.movieId
            && a.categoryId == b.categoryId
            && abs(a.timestamp.timeIntervalSince(b.timestamp)) < 0.001
    }

    private static func chronologicalOrder(_ a: SpinResult, _ b: SpinResult) -> Bool {
        if a.timestamp != b.timestamp {
            return a.timestamp < b.timestamp
        }
        return a.id.uuidString < b.id.uuidString
    }
}

// MARK: - Watch Complication Timeline

/// Pure Foundation data backing a single watchOS Spin-of-the-Day complication
/// timeline entry. Shared via `MRTCore` so timeline generation is unit-tested
/// deterministically on both iOS and watchOS.
public struct WatchComplicationEntryData: Equatable, Sendable {
    public let date: Date
    public let movieId: String?
    public let movieTitle: String
    public let movieYear: Int?
    public let categoryName: String
    public let categoryColorHex: String
    public let dayKey: String
    public let deepLinkURL: URL

    public init(
        date: Date,
        movieId: String?,
        movieTitle: String,
        movieYear: Int?,
        categoryName: String,
        categoryColorHex: String,
        dayKey: String,
        deepLinkURL: URL
    ) {
        self.date = date
        self.movieId = movieId
        self.movieTitle = movieTitle
        self.movieYear = movieYear
        self.categoryName = categoryName
        self.categoryColorHex = categoryColorHex
        self.dayKey = dayKey
        self.deepLinkURL = deepLinkURL
    }
}

public enum WatchComplicationTimeline {
    /// Deep link that opens the Watch app directly on the Spin wheel screen.
    public static var quickSpinURL: URL { DeepLink.spin.url }

    public static func placeholderEntry(at date: Date = Date()) -> WatchComplicationEntryData {
        WatchComplicationEntryData(
            date: date,
            movieId: "the-outsiders-1983",
            movieTitle: "The Outsiders",
            movieYear: 1983,
            categoryName: "Prestige",
            categoryColorHex: "#6D597A",
            dayKey: "placeholder",
            deepLinkURL: DeepLink.movie(id: "the-outsiders-1983").url
        )
    }

    public static func entry(
        for date: Date,
        catalog: MovieCatalog?,
        calendar: Calendar = .current
    ) -> WatchComplicationEntryData {
        guard let catalog, let pick = SpinOfTheDay.pick(for: date, in: catalog, calendar: calendar) else {
            return WatchComplicationEntryData(
                date: date,
                movieId: nil,
                movieTitle: "Spin the Wheel",
                movieYear: nil,
                categoryName: "Movie Roulette",
                categoryColorHex: CleanProColors.hubTealDark,
                dayKey: SpinOfTheDay.dayKey(for: date, calendar: calendar),
                deepLinkURL: quickSpinURL
            )
        }
        let categoryName = pick.category?.displayName ?? pick.movie.genre
        let colorHex = pick.category.map {
            CategoryPalette.hex(forCategoryId: $0.id, catalogHex: $0.colorHex)
        } ?? CleanProColors.hubTealDark
        return WatchComplicationEntryData(
            date: date,
            movieId: pick.movie.id,
            movieTitle: pick.movie.title,
            movieYear: pick.movie.year,
            categoryName: categoryName,
            categoryColorHex: colorHex,
            dayKey: pick.dayKey,
            deepLinkURL: DeepLink.movie(id: pick.movie.id).url
        )
    }

    /// Builds a multi-day Spin-of-the-Day timeline schedule starting at `date`,
    /// with midnight rollovers and a midnight `refreshAfter` date.
    public static func buildSpinOfTheDaySchedule(
        from date: Date,
        catalog: MovieCatalog?,
        days: Int = SpinOfTheDay.defaultTimelineDays,
        calendar: Calendar = .current
    ) -> (entries: [WatchComplicationEntryData], refreshAfter: Date) {
        guard let catalog else {
            let fallback = entry(for: date, catalog: nil, calendar: calendar)
            return ([fallback], date.addingTimeInterval(SpinOfTheDay.fallbackRetryInterval))
        }
        let schedule = SpinOfTheDay.timelineSchedule(from: date, days: days, calendar: calendar)
        let entries = schedule.dates.map { entryDate in
            entry(for: entryDate, catalog: catalog, calendar: calendar)
        }
        return (entries, schedule.refreshAfter)
    }
}
