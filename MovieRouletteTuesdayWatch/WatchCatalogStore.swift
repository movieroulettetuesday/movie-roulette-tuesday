import Foundation
import Observation
import MRTCore

struct WatchSpinOutcome: Identifiable, Equatable, Sendable {
    let id: UUID
    let movie: Movie
    let category: RouletteCategory
    let targetRotation: Double

    init(id: UUID = UUID(), movie: Movie, category: RouletteCategory, targetRotation: Double) {
        self.id = id
        self.movie = movie
        self.category = category
        self.targetRotation = targetRotation
    }
}

@MainActor
@Observable
final class WatchCatalogStore {
    private(set) var catalog: MovieCatalog?
    private(set) var recentSpins: [SpinResult] = []
    private(set) var isRefreshing = false
    private(set) var loadError: String?

    private let selector: MovieSelector
    private let historyStore: SpinHistoryFileStore?
    private let refresher: CatalogRefresher?
    private let localSource: any MovieCatalogSource

    static var appBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    static var isRunningTests: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        return false
        #endif
    }

    init(
        localSource: (any MovieCatalogSource)? = nil,
        refresher: CatalogRefresher? = nil,
        historyStore: SpinHistoryFileStore? = nil,
        selector: MovieSelector = MovieSelector()
    ) {
        let cache = Self.isRunningTests ? nil : CatalogCache.standard(build: Self.appBuild)
        self.localSource = localSource ?? LocalCatalog.source(
            cache: cache,
            bundled: BundleCatalogSource(resourceName: "movies")
        )
        self.refresher = refresher ?? (Self.isRunningTests ? nil : CatalogRefresher(cache: cache))
        self.historyStore = historyStore ?? (try? SpinHistoryFileStore.applicationSupport())
        self.selector = selector
        self.recentSpins = (try? self.historyStore?.load().reversed()) ?? []
    }

    var categories: [RouletteCategory] {
        catalog?.categories ?? []
    }

    var movies: [Movie] {
        catalog?.movies ?? []
    }

    func spinOfTheDay(for date: Date = Date()) -> SpinOfTheDay.Pick? {
        guard let catalog else { return nil }
        return SpinOfTheDay.pick(for: date, in: catalog)
    }

    func loadInitial() async {
        if catalog == nil {
            do {
                let loaded = try await localSource.loadCatalog().deduplicated()
                catalog = loaded
                loadError = nil
            } catch {
                loadError = error.localizedDescription
            }
        }
        await refreshFromRemote()
    }

    func refreshFromRemote() async {
        guard let refresher, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        if let fresh = try? await refresher.refresh().deduplicated() {
            catalog = fresh
            loadError = nil
        }
    }

    /// Picks a category on the wheel, selects a weighted movie from that category,
    /// computes the target wheel rotation, and records the spin in Watch history.
    func performSpin(from currentRotation: Double) -> WatchSpinOutcome? {
        var rng = SystemRandomNumberGenerator()
        return performSpin(from: currentRotation, using: &rng)
    }

    func performSpin<G: RandomNumberGenerator>(
        from currentRotation: Double,
        using generator: inout G
    ) -> WatchSpinOutcome? {
        guard let catalog, !catalog.categories.isEmpty else { return nil }
        let geometry = WheelGeometry(categories: catalog.categories)
        let targetRotation = geometry.randomTargetRotation(
            from: currentRotation,
            fullTurns: 3...5,
            using: &generator
        )
        let landedIndex = geometry.segmentIndex(forRotation: targetRotation)
        guard catalog.categories.indices.contains(landedIndex) else { return nil }
        let category = catalog.categories[landedIndex]

        let chronologicalHistory = Array(recentSpins.reversed())
        guard let movie = selector.selectMovie(
            from: category,
            in: catalog,
            history: chronologicalHistory,
            using: &generator
        ) else {
            return nil
        }

        let record = SpinResult(movieId: movie.id, categoryId: category.id, timestamp: Date())
        recentSpins.insert(record, at: 0)
        if recentSpins.count > 25 {
            recentSpins = Array(recentSpins.prefix(25))
        }
        persistHistory()

        return WatchSpinOutcome(
            movie: movie,
            category: category,
            targetRotation: targetRotation
        )
    }

    func movie(for id: String) -> Movie? {
        catalog?.movie(withId: id)
    }

    func category(for id: String) -> RouletteCategory? {
        catalog?.category(withId: id)
    }

    private func persistHistory() {
        guard let historyStore else { return }
        let chronological = Array(recentSpins.reversed())
        try? historyStore.save(chronological)
    }
}
