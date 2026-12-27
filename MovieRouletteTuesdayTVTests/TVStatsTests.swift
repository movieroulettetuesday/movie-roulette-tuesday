import XCTest
@testable import MovieRouletteTuesdayTV
import MRTCore

/// Apple TV Stats tab aggregations: progress ring, histogram, decades, show numbers,
/// dinner facts, and You vs. Listeners.
final class TVStatsTests: XCTestCase {
    private let categories = [
        RouletteCategory(id: "cat-horror", name: "Horror", colorHex: "#7A1F1F"),
        RouletteCategory(id: "cat-cult", name: "Cult", colorHex: "#8670AE"),
        RouletteCategory(id: "cat-scifi", name: "Sci-Fi", colorHex: "#4D97C2"),
    ]

    private var catalog: MovieCatalog {
        MovieCatalog(
            categories: categories,
            movies: [
                Movie(id: "gate", title: "The Gate", year: 1987, genre: "Horror",
                      categories: ["cat-horror"], episodeIds: ["ep-gate"]),
                Movie(id: "thing", title: "The Thing", year: 1982, genre: "Horror",
                      categories: ["cat-horror", "cat-cult"], episodeIds: ["ep-thing"]),
                Movie(id: "alien", title: "Alien", year: 1979, genre: "Sci-Fi",
                      categories: ["cat-scifi"], episodeIds: ["ep-alien"]),
                Movie(id: "dune", title: "Dune", year: 2021, genre: "Sci-Fi",
                      categories: ["cat-scifi"], episodeIds: ["ep-dune"]),
                Movie(id: "raiders", title: "Raiders of the Lost Ark", year: 1981, genre: "Action",
                      categories: ["cat-cult"], episodeIds: ["ep-raiders"]),
            ]
        )
    }

    // MARK: - Show Progress Ring

    func testShowProgressRingCountsCatalogWatchedOverTotal() {
        var ratings = PersonalRatings()
        ratings.setStatus(.watched, for: "gate")
        ratings.setHalfStars(8, for: "thing") // rating writes watched
        ratings.setStatus(.wantToWatch, for: "alien")
        ratings.setStatus(.watched, for: "not-in-catalog")
        let progress = ShowStats.showProgress(catalog: catalog, ratings: ratings)
        XCTAssertEqual(progress.watched, 2)
        XCTAssertEqual(progress.total, 5)
        XCTAssertEqual(progress.label, "2 / 5")
        XCTAssertEqual(progress.fraction, 0.4, accuracy: 1e-12)
    }

    func testShowProgressRingEmptyCatalogAndZeroWatched() {
        let empty = ShowStats.showProgress(catalog: nil, ratings: PersonalRatings())
        XCTAssertEqual(empty.watched, 0)
        XCTAssertEqual(empty.total, 0)
        XCTAssertEqual(empty.fraction, 0)
        XCTAssertEqual(empty.label, "0 / 0")

        let none = ShowStats.showProgress(catalog: catalog, ratings: PersonalRatings())
        XCTAssertEqual(none.watched, 0)
        XCTAssertEqual(none.total, 5)
        XCTAssertEqual(none.fraction, 0)
        XCTAssertEqual(none.label, "0 / 5")
    }

    // MARK: - Rating histogram

    func testRatingHistogramAlwaysHasHalfStarBuckets() {
        let empty = ShowStats.ratingHistogram(ratings: PersonalRatings())
        XCTAssertEqual(empty.map(\.halfStars), Array(1...10))
        XCTAssertEqual(empty.map(\.label), ["0.5", "1", "1.5", "2", "2.5", "3", "3.5", "4", "4.5", "5"])
        XCTAssertTrue(empty.allSatisfy { $0.count == 0 })
    }

    func testRatingHistogramCountsHalfStars() {
        var ratings = PersonalRatings()
        ratings.setHalfStars(1, for: "gate")   // 0.5
        ratings.setHalfStars(1, for: "thing")  // 0.5
        ratings.setHalfStars(7, for: "alien")  // 3.5
        ratings.setHalfStars(10, for: "dune")  // 5
        ratings.setStatus(.watched, for: "raiders") // watched, unrated: ignored
        let buckets = ShowStats.ratingHistogram(ratings: ratings)
        XCTAssertEqual(buckets.first { $0.halfStars == 1 }?.count, 2)
        XCTAssertEqual(buckets.first { $0.halfStars == 7 }?.count, 1)
        XCTAssertEqual(buckets.first { $0.halfStars == 10 }?.count, 1)
        XCTAssertEqual(buckets.map(\.count).reduce(0, +), 4)
        XCTAssertEqual(buckets.first { $0.halfStars == 2 }?.count, 0)
    }

    // MARK: - Decades

    func testDecadesUnionWatchedSpunAndRatedCatalogMovies() {
        var ratings = PersonalRatings()
        ratings.setStatus(.watched, for: "alien")     // 1979 -> 1970s
        ratings.setHalfStars(9, for: "dune")          // 2021 -> 2020s, also watched
        let history = [
            SpinResult(movieId: "gate", categoryId: "cat-horror"),   // 1987 -> 1980s
            SpinResult(movieId: "thing", categoryId: "cat-horror"),  // 1982 -> 1980s
            SpinResult(movieId: "gate", categoryId: "cat-horror"),
        ]
        let stats = SpinStats(history: history)
        let decades = ShowStats.decades(catalog: catalog, ratings: ratings, stats: stats)
        XCTAssertEqual(decades.map(\.decade), [1970, 1980, 2020])
        XCTAssertEqual(decades.map(\.count), [1, 2, 1])
        XCTAssertEqual(decades.map(\.label), ["1970s", "1980s", "2020s"])
    }

    func testDecadesEmptyWhenNothingWatchedSpunOrRated() {
        XCTAssertTrue(ShowStats.decades(catalog: catalog, ratings: PersonalRatings(), stats: SpinStats(history: [])).isEmpty)
        XCTAssertTrue(ShowStats.decades(catalog: nil, ratings: PersonalRatings(), stats: SpinStats(history: [])).isEmpty)
    }

    func testCatalogDecadesAndMostCoveredDecade() {
        let decades = ShowStats.catalogDecades(catalog)
        XCTAssertEqual(decades.first { $0.decade == 1980 }?.count, 3)
        XCTAssertEqual(ShowStats.mostCoveredDecade(decades)?.decade, 1980)
        XCTAssertEqual(ShowStats.decade(forYear: 1987), 1980)
        XCTAssertEqual(ShowStats.decade(forYear: 2021), 2020)
        XCTAssertNil(ShowStats.mostCoveredDecade([]))
    }

    // MARK: - Category slices

    func testCategorySlicesUseWheelDisplayHex() {
        let slices = ShowStats.categorySlices(
            breakdown: [CountedID(id: "cat-horror", count: 4), CountedID(id: "cat-cult", count: 1)],
            catalog: catalog
        )
        XCTAssertEqual(slices.map(\.id), ["cat-horror", "cat-cult"])
        XCTAssertEqual(slices[0].colorHex, catalog.category(withId: "cat-horror")?.displayHex)
        XCTAssertEqual(slices[0].name, "Horror")
        XCTAssertEqual(slices[0].count, 4)
        XCTAssertEqual(CategoryPalette.known["cat-horror"], slices[0].colorHex)
    }

    func testMostSpunMoviesSkipUnknownIdsAndKeepRank() {
        let history = [
            SpinResult(movieId: "gate", categoryId: "cat-horror"),
            SpinResult(movieId: "gate", categoryId: "cat-horror"),
            SpinResult(movieId: "missing", categoryId: "cat-horror"),
            SpinResult(movieId: "thing", categoryId: "cat-horror"),
        ]
        let stats = SpinStats(history: history)
        XCTAssertEqual(stats.rankedMovies().map(\.id), ["gate", "missing", "thing"])
        let rows = ShowStats.mostSpunMovies(stats: stats, catalog: catalog, limit: 8)
        XCTAssertEqual(rows.map(\.movieId), ["gate", "thing"])
        XCTAssertEqual(rows.map(\.count), [2, 1])
    }

    // MARK: - The Show by the Numbers

    func testShowNumbersStayPopulatedAtZeroSpins() {
        let numbers = ShowStats.showNumbers(
            catalog: catalog,
            liveEpisodeCount: 0,
            listenerAverages: [:],
            listenerCounts: [:]
        )
        XCTAssertEqual(numbers.movieCount, 5)
        XCTAssertEqual(numbers.episodeCount, 5) // unique catalog episode ids
        XCTAssertEqual(numbers.mostCoveredDecade?.decade, 1980)
        XCTAssertEqual(numbers.mostCoveredDecade?.count, 3)
        // Three-way tie at 2 movies; ranked order breaks ties by category id.
        XCTAssertEqual(numbers.mostCoveredCategory?.id, "cat-cult")
        XCTAssertEqual(numbers.mostCoveredCategory?.count, 2)
        XCTAssertTrue(numbers.topListenerMovies.isEmpty)
    }

    func testShowNumbersPrefersLiveEpisodeCount() {
        XCTAssertEqual(ShowStats.episodeCount(liveCount: 193, catalog: catalog), 193)
        XCTAssertEqual(ShowStats.episodeCount(liveCount: 0, catalog: catalog), 5)
        XCTAssertEqual(ShowStats.episodeCount(liveCount: 0, catalog: nil), 0)
    }

    func testTopListenerRatedRanksByAverageThenCount() {
        let top = ShowStats.topListenerRated(
            catalog: catalog,
            averages: ["gate": 4.8, "thing": 4.8, "alien": 3.1, "ghost": 5.0, "dune": 4.0],
            counts: ["gate": 2, "thing": 9, "alien": 4, "ghost": 3, "dune": 0],
            limit: 3
        )
        // dune has count 0 so it is dropped; ghost is not in the catalog.
        XCTAssertEqual(top.map(\.movieId), ["thing", "gate", "alien"])
        XCTAssertEqual(top[0].listenerAverage, 4.8)
        XCTAssertEqual(top[0].listenerCount, 9)
    }

    func testCatalogCategoryCoverageCountsMoviesInEachCategory() {
        let coverage = ShowStats.catalogCategoryCoverage(catalog)
        XCTAssertEqual(coverage.first?.id, "cat-cult")
        XCTAssertEqual(coverage.first?.count, 2)
        XCTAssertEqual(coverage.first { $0.id == "cat-cult" }?.count, 2)
        XCTAssertEqual(coverage.first { $0.id == "cat-scifi" }?.count, 2)
    }

    // MARK: - Dinner stats

    func testDinnerStatsFromFixtureRecords() {
        let catalog = DinnerCatalog(records: [
            DinnerRecord(episodeID: "S01E01", season: 1, episode: 1, status: "not_found"),
            DinnerRecord(episodeID: "S01E02", season: 1, episode: 2, status: "found",
                         mains: ["Pork chops"], sides: ["Salad"], dessert: ["Ice cream"]),
            DinnerRecord(episodeID: "S01E03", season: 1, episode: 3, status: "found",
                         mains: ["pork chops", "Chicken pasta"], sides: ["Salad"]),
            DinnerRecord(episodeID: "S01E04", season: 1, episode: 4, status: "found",
                         mains: [], sides: [], dessert: []),
            DinnerRecord(episodeID: "S01E05", season: 1, episode: 5, status: "found",
                         mains: ["Baked ziti"], dessert: ["Ice cream"]),
        ])
        let stats = ShowStats.dinnerStats(catalog)
        XCTAssertEqual(stats.episodeRecords, 5)
        XCTAssertEqual(stats.visibleDinners, 3)
        XCTAssertEqual(stats.mostCommonMain, "Pork chops")
        XCTAssertEqual(stats.mostCommonMainCount, 2)
        XCTAssertEqual(stats.mostCommonSide, "Salad")
        XCTAssertEqual(stats.mostCommonSideCount, 2)
        XCTAssertEqual(stats.mostCommonDessert, "Ice cream")
        XCTAssertEqual(stats.mostCommonDessertCount, 2)
        XCTAssertEqual(stats.dinnersWithDessert, 2)
        XCTAssertEqual(stats.chickenDinners, 1)
        XCTAssertEqual(stats.pastaDinners, 1)
        XCTAssertFalse(stats.facts.isEmpty)
        XCTAssertTrue(stats.facts.contains { $0.contains("Pork chops") })
        XCTAssertTrue(stats.facts.contains { $0.contains("3 dinners recorded across 5 episodes") })
    }

    func testDinnerStatsEmptyCatalog() {
        let stats = ShowStats.dinnerStats(.empty)
        XCTAssertEqual(stats.episodeRecords, 0)
        XCTAssertEqual(stats.visibleDinners, 0)
        XCTAssertNil(stats.mostCommonMain)
        XCTAssertTrue(stats.facts.isEmpty)
    }

    @MainActor
    func testDinnerStatsFromBundledDinnersJSONAreRealFacts() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "dinners", withExtension: "json"))
        let decoded = try DinnerCatalog.decode(Data(contentsOf: url))
        let stats = ShowStats.dinnerStats(decoded)
        XCTAssertEqual(stats.episodeRecords, decoded.records.count)
        XCTAssertGreaterThanOrEqual(stats.episodeRecords, 193)
        XCTAssertGreaterThan(stats.visibleDinners, 0)
        XCTAssertLessThanOrEqual(stats.visibleDinners, stats.episodeRecords)
        XCTAssertEqual(stats.visibleDinners, decoded.records.filter { $0.visibleDinner != nil }.count)
        XCTAssertNotNil(stats.mostCommonMain)
        XCTAssertGreaterThan(stats.mostCommonMainCount, 0)
        XCTAssertNotNil(stats.mostCommonSide)
        XCTAssertNotNil(stats.mostCommonDessert)
        XCTAssertGreaterThan(stats.uniqueDishes, 0)
        XCTAssertFalse(stats.facts.isEmpty)
        // Facts are derived from the file, not hardcoded copy.
        XCTAssertTrue(stats.facts[0].contains("\(stats.visibleDinners) dinners recorded"))
        if let main = stats.mostCommonMain {
            XCTAssertTrue(stats.facts.contains { $0.contains(main) })
        }
        XCTAssertEqual(TVDinners.shared.records.count, decoded.records.count)
        XCTAssertEqual(ShowStats.dinnerStats(TVDinners.shared).visibleDinners, stats.visibleDinners)
    }

    // MARK: - You vs. Listeners

    func testYouVsListenersAgreementAndHotTake() {
        var ratings = PersonalRatings()
        ratings.setHalfStars(10, for: "gate")  // 5.0 vs 3.8 -> hot take (delta 1.2)
        ratings.setHalfStars(8, for: "thing")  // 4.0 vs 4.1 -> agreement (delta 0.1)
        ratings.setHalfStars(6, for: "alien")  // 3.0 vs 2.0 -> delta 1.0
        ratings.setHalfStars(4, for: "dune")   // no listener average
        let versus = ShowStats.youVsListeners(
            ratings: ratings,
            catalog: catalog,
            listenerAverages: ["gate": 3.8, "thing": 4.1, "alien": 2.0],
            listenerCounts: ["gate": 12, "thing": 8, "alien": 5]
        )
        XCTAssertEqual(versus.overlapCount, 3)
        XCTAssertEqual(versus.agreement?.movieId, "thing")
        XCTAssertEqual(versus.hotTake?.movieId, "gate")
        XCTAssertEqual(versus.hotTake?.headline, "You rated The Gate 5★ · listeners average 3.8★")
        XCTAssertFalse(versus.isSingleOverlap)
        XCTAssertFalse(versus.isEmpty)
    }

    func testYouVsListenersOmittedWhenNoOverlapOrZeroCounts() {
        var ratings = PersonalRatings()
        ratings.setHalfStars(10, for: "gate")
        let none = ShowStats.youVsListeners(
            ratings: ratings, catalog: catalog,
            listenerAverages: [:], listenerCounts: [:]
        )
        XCTAssertTrue(none.isEmpty)
        XCTAssertNil(none.agreement)
        XCTAssertNil(none.hotTake)

        let zeroCount = ShowStats.youVsListeners(
            ratings: ratings, catalog: catalog,
            listenerAverages: ["gate": 3.8], listenerCounts: ["gate": 0]
        )
        XCTAssertTrue(zeroCount.isEmpty)

        let noPersonal = ShowStats.youVsListeners(
            ratings: PersonalRatings(), catalog: catalog,
            listenerAverages: ["gate": 3.8], listenerCounts: ["gate": 4]
        )
        XCTAssertTrue(noPersonal.isEmpty)
    }

    func testYouVsListenersSingleOverlapIsBothAgreementAndHotTake() {
        var ratings = PersonalRatings()
        ratings.setHalfStars(9, for: "gate")
        let versus = ShowStats.youVsListeners(
            ratings: ratings, catalog: catalog,
            listenerAverages: ["gate": 4.0], listenerCounts: ["gate": 3]
        )
        XCTAssertEqual(versus.overlapCount, 1)
        XCTAssertTrue(versus.isSingleOverlap)
        XCTAssertEqual(versus.agreement?.movieId, "gate")
        XCTAssertEqual(versus.hotTake?.movieId, "gate")
        XCTAssertEqual(versus.agreement?.headline, "You rated The Gate 4.5★ · listeners average 4.0★")
    }
}
