import Foundation
import Observation
import MRTCore

/// Observable Watch store for personal watchlist / watched status & ratings,
/// persisted locally via `PersonalRatingsFileStore` and synced bidirectionally
/// with the iPhone app via `WatchSyncManager`.
@MainActor
@Observable
final class WatchPersonalRatingsStore {
    private(set) var ratings = PersonalRatings()
    private(set) var clearedTimestamps: [String: Date] = [:]

    /// Invoked after local mutations (never after applying remote iPhone sync).
    @ObservationIgnored var onLocalChange: (() -> Void)?

    private let fileStore: PersonalRatingsFileStore?

    init(fileStore: PersonalRatingsFileStore? = try? PersonalRatingsFileStore.applicationSupport()) {
        self.fileStore = fileStore
        if let fileStore, let loaded = try? fileStore.load() {
            ratings = loaded
        }
    }

    var watchlistMovieIDs: Set<String> { ratings.watchlist }
    var watchedMovieIDs: Set<String> { ratings.watched }

    func status(for movieId: String) -> WatchStatus? {
        ratings.status(for: movieId)
    }

    func halfStars(for movieId: String) -> Int? {
        ratings.halfStars(for: movieId)
    }

    func setStatus(_ status: WatchStatus?, for movieId: String) {
        let hadEntry = ratings.entry(for: movieId) != nil
        ratings.setStatus(status, for: movieId)
        if ratings.entry(for: movieId) == nil {
            if hadEntry {
                clearedTimestamps[movieId] = Date()
            }
        } else {
            clearedTimestamps.removeValue(forKey: movieId)
        }
        persist()
        onLocalChange?()
    }

    func toggleWatchlist(for movieId: String) {
        let next: WatchStatus? = (status(for: movieId) == .wantToWatch) ? nil : .wantToWatch
        setStatus(next, for: movieId)
    }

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

    private func persist() {
        guard let fileStore else { return }
        try? fileStore.save(ratings)
    }
}
