import XCTest
import MRTCore
@testable import MovieRouletteTuesdayWatch

@MainActor
final class WatchAppTests: XCTestCase {
    private struct SeededRNG: RandomNumberGenerator {
        var state: UInt64 = 0x5EED_CAFE_1234_5678
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    func testBundledCatalogLoadsAndValidates() async throws {
        let store = WatchCatalogStore(
            localSource: BundleCatalogSource(resourceName: "movies"),
            refresher: nil,
            historyStore: nil
        )
        await store.loadInitial()

        XCTAssertNil(store.loadError)
        XCTAssertGreaterThanOrEqual(store.movies.count, 180)
        XCTAssertFalse(store.categories.isEmpty)
    }

    func testSpinOfTheDayIsDeterministicForFixedDate() async throws {
        let store = WatchCatalogStore(
            localSource: BundleCatalogSource(resourceName: "movies"),
            refresher: nil,
            historyStore: nil
        )
        await store.loadInitial()

        let fixedDate = Date(timeIntervalSince1970: 1_767_500_000)
        let pick1 = store.spinOfTheDay(for: fixedDate)
        let pick2 = store.spinOfTheDay(for: fixedDate)

        XCTAssertNotNil(pick1)
        XCTAssertEqual(pick1, pick2)
    }

    func testPerformSpinLandsOnSelectedCategoryAndPersistsHistory() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrt-watch-tests-\(UUID().uuidString)", isDirectory: true)
        let historyURL = tempDir.appendingPathComponent("spin-history.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let historyStore = SpinHistoryFileStore(fileURL: historyURL)
        let store = WatchCatalogStore(
            localSource: BundleCatalogSource(resourceName: "movies"),
            refresher: nil,
            historyStore: historyStore
        )
        await store.loadInitial()

        var rng = SeededRNG()
        let outcome = try XCTUnwrap(store.performSpin(from: 0, using: &rng))

        let geometry = WheelGeometry(categories: store.categories)
        let landedIndex = geometry.segmentIndex(forRotation: outcome.targetRotation)
        XCTAssertEqual(store.categories[landedIndex].id, outcome.category.id)
        XCTAssertEqual(store.recentSpins.first?.movieId, outcome.movie.id)

        let persisted = try historyStore.load()
        XCTAssertEqual(persisted.last?.movieId, outcome.movie.id)
    }

    func testEpisodeStoreLoadsCachedFeed() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrt-watch-ep-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let cacheURL = tempDir.appendingPathComponent("episodes-cache.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sample = CachedEpisodeFeed(
            title: "Movie Roulette Tuesday: The Podcast",
            episodes: [
                PodcastEpisode(
                    guid: "Buzzsprout-1001",
                    title: "Episode 150: The Thing (1982)",
                    pubDate: Date(timeIntervalSince1970: 1_767_000_000),
                    season: 4,
                    episode: 12,
                    summary: "The hosts spin horror and land on John Carpenter's classic."
                ),
                PodcastEpisode(
                    guid: "Buzzsprout-1000",
                    title: "Episode 149: Jaws (1975)",
                    pubDate: Date(timeIntervalSince1970: 1_766_400_000),
                    season: 4,
                    episode: 11,
                    summary: "Summer blockbuster roulette."
                ),
            ]
        )
        try EpisodeFeedIO.saveCache(sample, to: cacheURL)

        let store = WatchEpisodeStore(cacheURL: cacheURL)
        await store.loadCache()

        XCTAssertEqual(store.latestEpisode?.guid, "Buzzsprout-1001")
        XCTAssertEqual(store.latestEpisode?.seasonEpisodeLabel, "S4E12")
        XCTAssertEqual(store.recentEpisodes.count, 1)
    }
}
