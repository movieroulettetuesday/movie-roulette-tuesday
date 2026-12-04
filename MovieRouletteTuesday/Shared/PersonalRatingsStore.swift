import Foundation
import Observation
import MRTCore
import MRTShared

/// Observable wrapper around the local personal-ratings JSON (Application
/// Support). Never leaves the device.
@MainActor
@Observable
final class PersonalRatingsStore {
    /// UserDefaults key for ratings on Apple TV. Not used by iOS.
    /// `nonisolated` so it can be a default argument (the type is `@MainActor`).
    nonisolated static let tvDefaultsKey = "tv.personalRatings"

    private(set) var ratings = PersonalRatings()
    private(set) var lastError: String?

    private let fileStore: PersonalRatingsFileStore?
    /// When set, ratings are JSON in UserDefaults (Apple TV). `fileStore` is ignored.
    private let defaults: UserDefaults?
    private let defaultsKey: String

    #if os(tvOS)
    /// The store the TV UI and the App Intents share: UserDefaults, same key.
    static let shared = PersonalRatingsStore(fileStore: nil, defaults: .standard)
    #else
    /// The app's one ratings file. App Intents run in this process, so a Siri
    /// change is the same store the screen is showing.
    static let shared = PersonalRatingsStore()
    #endif

    /// Pass `fileStore: nil` for an in-memory store (previews).
    /// Pass `defaults` for Apple TV, where Application Support can be purged.
    init(
        fileStore: PersonalRatingsFileStore? = try? PersonalRatingsFileStore.applicationSupport(),
        defaults: UserDefaults? = nil,
        defaultsKey: String = PersonalRatingsStore.tvDefaultsKey
    ) {
        self.fileStore = defaults == nil ? fileStore : nil
        self.defaults = defaults
        self.defaultsKey = defaultsKey
        if let defaults {
            if let data = defaults.data(forKey: defaultsKey) {
                do {
                    ratings = try JSONDecoder().decode(PersonalRatings.self, from: data)
                } catch {
                    defaults.removeObject(forKey: defaultsKey)
                    lastError = "Your saved ratings couldn't be read, so they were reset."
                }
            }
            return
        }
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
        ratings.setHalfStars(halfStars, for: movieId)
        persist()
    }

    func setRating(_ stars: Int?, for movieId: String) {
        ratings.setRating(stars, for: movieId)
        persist()
    }

    func setStatus(_ status: WatchStatus?, for movieId: String) {
        ratings.setStatus(status, for: movieId)
        persist()
    }

    /// Applies one edit and saves it. Used by the watchlist intents so the
    /// value-type change and the on-screen store stay the same object.
    func edit(_ body: (inout PersonalRatings) -> Void) {
        var copy = ratings
        body(&copy)
        ratings = copy
        persist()
    }

    /// Letterboxd import: fills gaps from the shared result in one write.
    /// Returns how many movies changed (0 on a re-run).
    @discardableResult
    func importLetterboxd(_ result: LetterboxdImportResult) -> Int {
        var copy = ratings
        let n = copy.applyLetterboxd(result)
        guard n > 0 else { return 0 }
        ratings = copy
        persist()
        return n
    }

    private func persist() {
        if let defaults {
            do {
                defaults.set(try JSONEncoder().encode(ratings), forKey: defaultsKey)
                lastError = nil
            } catch {
                lastError = "Couldn’t save your ratings: \(error.localizedDescription)"
            }
            return
        }
        guard let fileStore else { return }
        do {
            try fileStore.save(ratings)
            lastError = nil
        } catch {
            lastError = "Couldn’t save your ratings: \(error.localizedDescription)"
        }
    }
}
