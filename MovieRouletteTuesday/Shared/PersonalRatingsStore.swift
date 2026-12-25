import Foundation
import Observation
import MRTCore

/// Observable wrapper around the local personal-ratings JSON (Application
/// Support). Syncs only with the user's paired Apple Watch over WatchConnectivity.
@MainActor
@Observable
final class PersonalRatingsStore {
    private(set) var ratings = PersonalRatings()
    private(set) var clearedTimestamps: [String: Date] = [:]
    private(set) var lastError: String?

    /// Invoked after local mutations (never after applying remote Watch sync)
    /// so `WatchSyncManager` can push updates without ping-pong loops.
    @ObservationIgnored var onLocalChange: (() -> Void)?

    private let fileStore: PersonalRatingsFileStore?

    /// The app's one ratings file. App Intents run in this process, so a Siri
    /// change is the same store the screen is showing.
    static let shared = PersonalRatingsStore()

    /// Pass `nil` for an in-memory store (previews).
    init(fileStore: PersonalRatingsFileStore? = try? PersonalRatingsFileStore.applicationSupport()) {
        self.fileStore = fileStore
        guard let fileStore else { return }
        do {
            ratings = try fileStore.load()
        } catch {
            // Fail soft: keep the unreadable file as a backup (never overwrite
            // it silently), then start with no ratings.
            let backup = CorruptFileQuarantine.quarantine(fileStore.fileURL)
            lastError = backup == nil
                ? "Your saved ratings couldn't be read, so they were reset."
                : "Your saved ratings couldn't be read. A backup was kept and ratings were reset."
        }
    }

    func rating(for movieId: String) -> Int? { ratings.rating(for: movieId) }
    func status(for movieId: String) -> WatchStatus? { ratings.status(for: movieId) }
    func entry(for movieId: String) -> PersonalMovieEntry? { ratings.entry(for: movieId) }

    func halfStars(for movieId: String) -> Int? { ratings.halfStars(for: movieId) }

    func setHalfStars(_ halfStars: Int?, for movieId: String) {
        let hadEntry = ratings.entry(for: movieId) != nil
        ratings.setHalfStars(halfStars, for: movieId)
        recordTombstoneDelta(movieId: movieId, hadEntry: hadEntry)
        persist()
        onLocalChange?()
    }

    func setRating(_ stars: Int?, for movieId: String) {
        let hadEntry = ratings.entry(for: movieId) != nil
        ratings.setRating(stars, for: movieId)
        recordTombstoneDelta(movieId: movieId, hadEntry: hadEntry)
        persist()
        onLocalChange?()
    }

    func setStatus(_ status: WatchStatus?, for movieId: String) {
        let hadEntry = ratings.entry(for: movieId) != nil
        ratings.setStatus(status, for: movieId)
        recordTombstoneDelta(movieId: movieId, hadEntry: hadEntry)
        persist()
        onLocalChange?()
    }

    /// Applies one edit and saves it. Used by the watchlist intents so the
    /// value-type change and the on-screen store stay the same object.
    func edit(_ body: (inout PersonalRatings) -> Void) {
        let beforeKeys = Set(ratings.entries.keys)
        var copy = ratings
        body(&copy)
        ratings = copy
        let afterKeys = Set(ratings.entries.keys)
        let now = Date()
        for removed in beforeKeys.subtracting(afterKeys) {
            clearedTimestamps[removed] = now
        }
        for present in afterKeys {
            clearedTimestamps.removeValue(forKey: present)
        }
        persist()
        onLocalChange?()
    }

    /// Letterboxd import: fills gaps from the shared result in one write.
    /// Returns how many movies changed (0 on a re-run).
    @discardableResult
    func importLetterboxd(_ result: LetterboxdImportResult) -> Int {
        var copy = ratings
        let n = copy.applyLetterboxd(result)
        guard n > 0 else { return 0 }
        ratings = copy
        for present in ratings.entries.keys {
            clearedTimestamps.removeValue(forKey: present)
        }
        persist()
        onLocalChange?()
        return n
    }

    /// Merges personal ratings & watchlist entries synced from Apple Watch.
    @discardableResult
    func mergeRemoteEntries(
        _ remoteEntries: [String: PersonalMovieEntry],
        tombstones: [String: Date] = [:]
    ) -> Bool {
        let merged = WatchSyncMerge.mergePersonalRatings(
            local: ratings,
            remote: remoteEntries,
            localTombstones: clearedTimestamps,
            remoteTombstones: tombstones
        )
        guard merged.changed else { return false }
        ratings = merged.ratings
        clearedTimestamps = merged.tombstones
        persist()
        return true
    }

    private func recordTombstoneDelta(movieId: String, hadEntry: Bool) {
        if ratings.entry(for: movieId) == nil {
            if hadEntry {
                clearedTimestamps[movieId] = Date()
            }
        } else {
            clearedTimestamps.removeValue(forKey: movieId)
        }
    }

    private func persist() {
        guard let fileStore else { return }
        do {
            try fileStore.save(ratings)
            lastError = nil
        } catch {
            lastError = "Couldn’t save your ratings: \(error.localizedDescription)"
        }
    }
}
