import Foundation
import Observation
import MRTCore
#if canImport(WidgetKit)
import WidgetKit
#endif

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
    /// Full chronological spin history (oldest first), bounded to `SpinHistoryLog.defaultDetailLimit`.
    private(set) var allSpins: [SpinResult] = []
    /// Most recent spins (newest first, up to 25) for Watch UI lists.
    private(set) var recentSpins: [SpinResult] = []
    private(set) var isRefreshing = false
    private(set) var loadError: String?

    /// Invoked after local spins (never after applying remote iPhone sync).
    @ObservationIgnored var onLocalChange: (() -> Void)?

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
        let loaded = (try? self.historyStore?.load()) ?? []
        self.allSpins = loaded
        self.recentSpins = Array(loaded.reversed().prefix(25))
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
            reloadComplicationsIfNeeded()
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

        guard let movie = selector.selectMovie(
            from: category,
            in: catalog,
            history: allSpins,
            using: &generator
        ) else {
            return nil
        }

        let record = SpinResult(movieId: movie.id, categoryId: category.id, timestamp: Date())
        allSpins.append(record)
        if allSpins.count > SpinHistoryLog.defaultDetailLimit {
            allSpins = Array(allSpins.suffix(SpinHistoryLog.defaultDetailLimit))
        }
        recentSpins = Array(allSpins.reversed().prefix(25))
        persistHistory()
        writeWidgetSnapshot(lastSpin: record, movie: movie, category: category)
        reloadComplicationsIfNeeded()
        onLocalChange?()

        return WatchSpinOutcome(
            movie: movie,
            category: category,
            targetRotation: targetRotation
        )
    }

    /// Merges spin history synced from iPhone without losing offline Watch spins.
    @discardableResult
    func mergeRemoteSpins(_ remoteSpins: [SpinResult]) -> Bool {
        let merged = WatchSyncMerge.mergeSpinResults(
            local: allSpins,
            remote: remoteSpins,
            limit: SpinHistoryLog.defaultDetailLimit
        )
        guard merged.changed else { return false }
        allSpins = merged.results
        recentSpins = Array(allSpins.reversed().prefix(25))
        persistHistory()
        if let latest = allSpins.last, let movie = movie(for: latest.movieId) {
            writeWidgetSnapshot(lastSpin: latest, movie: movie, category: category(for: latest.categoryId))
        }
        return true
    }

    func movie(for id: String) -> Movie? {
        catalog?.movie(withId: id)
    }

    func category(for id: String) -> RouletteCategory? {
        catalog?.category(withId: id)
    }

    private func persistHistory() {
        guard let historyStore else { return }
        try? historyStore.save(allSpins)
    }

    private func writeWidgetSnapshot(lastSpin: SpinResult, movie: Movie, category: RouletteCategory?) {
        guard !Self.isRunningTests, let store = WidgetSnapshotStore.appGroup() else { return }
        let colorHex = category.map {
            CategoryPalette.hex(forCategoryId: $0.id, catalogHex: $0.colorHex)
        } ?? CleanProColors.hubTealDark
        let info = WidgetSnapshot.SpinInfo(
            movieId: movie.id,
            title: movie.title,
            year: movie.year,
            categoryName: category?.displayName ?? movie.genre,
            colorHex: colorHex,
            timestamp: lastSpin.timestamp
        )
        _ = try? store.update { snapshot in
            snapshot.lastSpin = info
        }
    }

    private func reloadComplicationsIfNeeded() {
        #if canImport(WidgetKit)
        guard !Self.isRunningTests else { return }
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
