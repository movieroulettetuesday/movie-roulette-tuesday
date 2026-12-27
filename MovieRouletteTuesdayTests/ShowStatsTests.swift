import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore

/// Pure Stats-tab aggregations: show progress, histograms, dinner facts,
/// listener rankings, You vs. Listeners, and empty-state handling.
final class ShowStatsTests: XCTestCase {
    private let catalog = MovieCatalog(
        categories: [
            RouletteCategory(id: "cat-horror", name: "Horror", colorHex: "#C25B5E", movieIds: ["gate", "room"]),
            RouletteCategory(id: "cat-cult", name: "Cult", colorHex: "#8670AE", movieIds: ["room", "outsiders"]),
            RouletteCategory(id: "cat-prestige", name: "Prestige", colorHex: "#6D597A", movieIds: ["outsiders"]),
        ],
        movies: [
            Movie(id: "gate", title: "The Gate", year: 1987, genre: "Horror", categories: ["cat-horror"], episodeIds: ["e1"]),
            Movie(id: "room", title: "The Room", year: 2003, genre: "Drama", categories: ["cat-horror", "cat-cult"], episodeIds: ["e2"]),
            Movie(id: "outsiders", title: "The Outsiders", year: 1983, genre: "Drama", categories: ["cat-cult", "cat-prestige"], episodeIds: ["e3"]),
            Movie(id: "heat", title: "Heat", year: 1995, genre: "Crime", categories: ["cat-prestige"], episodeIds: ["e4"]),
            Movie(id: "dune", title: "Dune", year: 2021, genre: "Sci-Fi", categories: ["cat-prestige"], episodeIds: ["e5"]),
        ]
    )

    // MARK: Decades

    func testDecadeLabels() {
        XCTAssertEqual(DecadeMath.label(forYear: 1972), "70s")
        XCTAssertEqual(DecadeMath.label(forYear: 1987), "80s")
        XCTAssertEqual(DecadeMath.label(forYear: 1999), "90s")
        XCTAssertEqual(DecadeMath.label(forYear: 2003), "00s")
        XCTAssertEqual(DecadeMath.label(forYear: 2014), "2010s")
        XCTAssertEqual(DecadeMath.label(forYear: 2021), "2020s")
        XCTAssertEqual(DecadeMath.label(forYear: 0), "Unknown")
        XCTAssertEqual(DecadeMath.startYear(for: 1987), 1980)
    }

    func testDecadeHistogramUsesPersonalMoviesAndSortsOldestFirst() {
        var ratings = PersonalRatings()
        ratings.setHalfStars(10, for: "gate")
        ratings.setStatus(.watched, for: "heat")
        let history = [SpinResult(movieId: "dune", categoryId: "cat-prestige")]
        let ids = PersonalShowStats.personalMovieIDs(
            ratings: ratings,
            spinStats: SpinStats(history: history),
            catalog: catalog
        )
        XCTAssertEqual(ids, ["gate", "heat", "dune"])
        let decades = PersonalShowStats.decadeHistogram(movieIDs: ids, catalog: catalog)
        XCTAssertEqual(decades.map(\.decade), ["80s", "90s", "2020s"])
        XCTAssertEqual(decades.map(\.count), [1, 1, 1])
        XCTAssertEqual(PersonalShowStats.favoriteDecade(decades)?.decade, "80s", "ties go to the older decade")
    }

    func testDecadeHistogramEmptyWhenNoPersonalMovies() {
        let ids = PersonalShowStats.personalMovieIDs(
            ratings: PersonalRatings(),
            spinStats: SpinStats(history: []),
            catalog: catalog
        )
        XCTAssertTrue(ids.isEmpty)
        XCTAssertTrue(PersonalShowStats.decadeHistogram(movieIDs: ids, catalog: catalog).isEmpty)
        XCTAssertNil(PersonalShowStats.favoriteDecade([]))
    }

    // MARK: Show progress ring

    func testShowProgressFractionAndEmptyCatalog() {
        var ratings = PersonalRatings()
        ratings.setHalfStars(8, for: "gate")
        ratings.setStatus(.watched, for: "heat")
        ratings.setStatus(.wantToWatch, for: "dune")
        let progress = PersonalShowStats.showProgress(ratings: ratings, catalog: catalog)
        XCTAssertEqual(progress.watched, 2, "rating implies watched; watchlist does not")
        XCTAssertEqual(progress.total, 5)
        XCTAssertEqual(progress.fraction, 0.4, accuracy: 0.0001)
        XCTAssertEqual(progress.label, "2 / 5")

        let empty = PersonalShowStats.showProgress(ratings: ratings, catalog: MovieCatalog(categories: [], movies: []))
        XCTAssertEqual(empty.watched, 0)
        XCTAssertEqual(empty.total, 0)
        XCTAssertEqual(empty.fraction, 0)
        XCTAssertEqual(PersonalShowStats.showProgress(ratings: ratings, catalog: nil).fraction, 0)
    }

    func testShowProgressCapsAtOne() {
        let progress = ShowProgress(watched: 9, total: 5)
        XCTAssertEqual(progress.fraction, 1)
    }

    // MARK: Rating histogram

    func testRatingHistogramBucketsHalfStarsThroughFive() {
        var ratings = PersonalRatings()
        ratings.setHalfStars(1, for: "gate")
        ratings.setHalfStars(1, for: "room")
        ratings.setHalfStars(7, for: "outsiders")
        ratings.setHalfStars(10, for: "heat")
        let histogram = PersonalShowStats.ratingHistogram(ratings: ratings)
        XCTAssertEqual(histogram.map(\.halfStars), Array(1...10))
        XCTAssertEqual(histogram.map(\.label), ["0.5", "1", "1.5", "2", "2.5", "3", "3.5", "4", "4.5", "5"])
        XCTAssertEqual(histogram[0].count, 2)
        XCTAssertEqual(histogram[6].count, 1)
        XCTAssertEqual(histogram[9].count, 1)
        XCTAssertEqual(histogram.map(\.count).reduce(0, +), 4)
        XCTAssertTrue(PersonalShowStats.hasAnyRatings(histogram))
    }

    func testRatingHistogramEmptyWhenUnrated() {
        let histogram = PersonalShowStats.ratingHistogram(ratings: PersonalRatings())
        XCTAssertEqual(histogram.count, 10)
        XCTAssertTrue(histogram.allSatisfy { $0.count == 0 })
        XCTAssertFalse(PersonalShowStats.hasAnyRatings(histogram))
    }

    // MARK: Show by the numbers

    func testShowByTheNumbersCatalogFacts() {
        let dinners = DinnerCatalog(records: [
            DinnerRecord(episodeID: "S01E01", season: 1, episode: 1, status: "found", mains: ["Salad"]),
        ])
        let show = ShowByTheNumbers.compute(catalog: catalog, liveEpisodeCount: 12, dinners: dinners)
        XCTAssertEqual(show.episodeCount, 12)
        XCTAssertEqual(show.movieCount, 5)
        XCTAssertEqual(show.mostCoveredDecade?.decade, "80s")
        XCTAssertEqual(show.mostCoveredDecade?.count, 2)
        XCTAssertEqual(show.mostCoveredCategory?.id, "cat-prestige")
        XCTAssertEqual(show.mostCoveredCategory?.count, 3)
    }

    func testShowByTheNumbersFallsBackWhenFeedHasNotLoaded() {
        let dinners = DinnerCatalog(records: [
            DinnerRecord(episodeID: "S01E01", season: 1, episode: 1, status: "not_found"),
            DinnerRecord(episodeID: "S01E02", season: 1, episode: 2, status: "found", mains: ["Tacos"]),
        ])
        XCTAssertEqual(
            ShowByTheNumbers.resolvedEpisodeCount(liveCount: 0, catalog: catalog, dinners: dinners),
            5,
            "unique catalog episode ids"
        )
        XCTAssertEqual(
            ShowByTheNumbers.resolvedEpisodeCount(liveCount: 0, catalog: nil, dinners: dinners),
            2
        )
        let empty = ShowByTheNumbers.compute(catalog: nil, liveEpisodeCount: 0, dinners: .empty)
        XCTAssertEqual(empty.episodeCount, 0)
        XCTAssertEqual(empty.movieCount, 0)
        XCTAssertNil(empty.mostCoveredDecade)
        XCTAssertNil(empty.mostCoveredCategory)
    }

    // MARK: Dinner stats

    func testDinnerStatsUseOnlyVisibleLoggedDinners() {
        let catalog = DinnerCatalog(records: [
            DinnerRecord(episodeID: "S01E01", season: 1, episode: 1, status: "not_found"),
            DinnerRecord(episodeID: "S01E02", season: 1, episode: 2, status: "found", mains: [], sides: [], dessert: []),
            DinnerRecord(episodeID: "S01E03", season: 1, episode: 3, status: "found", mains: ["Salad"], sides: ["Fries"], dessert: ["Ice cream"]),
            DinnerRecord(episodeID: "S01E04", season: 1, episode: 4, status: "found", mains: ["salad"], dessert: []),
            DinnerRecord(episodeID: "S01E05", season: 1, episode: 5, status: "found", mains: ["Pasta"], sides: ["Salad"]),
        ])
        let stats = DinnerStats.compute(catalog)
        XCTAssertEqual(stats.recordCount, 5)
        XCTAssertEqual(stats.loggedCount, 3)
        XCTAssertEqual(stats.withMainCount, 3)
        XCTAssertEqual(stats.withSidesCount, 2)
        XCTAssertEqual(stats.withDessertCount, 1)
        XCTAssertEqual(stats.topDish, CountedDish(name: "Salad", count: 3))
        XCTAssertEqual(stats.topMain, CountedDish(name: "Salad", count: 2))
    }

    func testDinnerStatsEmptyCatalog() {
        let stats = DinnerStats.compute(.empty)
        XCTAssertEqual(stats.loggedCount, 0)
        XCTAssertNil(stats.topDish)
        XCTAssertNil(stats.topMain)
    }

    func testBundledDinnerStatsMatchVisibleRecords() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "dinners", withExtension: "json"))
        let catalog = try DinnerCatalog.decode(Data(contentsOf: url))
        let stats = DinnerStats.compute(catalog)
        XCTAssertEqual(stats.recordCount, catalog.records.count)
        XCTAssertGreaterThanOrEqual(stats.loggedCount, 182)
        XCTAssertGreaterThan(stats.withMainCount, 0)
        XCTAssertGreaterThan(stats.withDessertCount, 0)
        XCTAssertNotNil(stats.topDish)
        XCTAssertGreaterThan(stats.topDish?.count ?? 0, 1)
        let visible = catalog.records.filter { $0.visibleDinner != nil }.count
        XCTAssertEqual(stats.loggedCount, visible)
    }

    // MARK: Listener rankings

    func testTopListenerRatedHonorsMinimumVotes() {
        let aggregates: [String: RatingAggregate] = [
            "gate": RatingAggregate.from(halfStars: [10]),
            "room": RatingAggregate.from(halfStars: [8, 8, 10]),
            "heat": RatingAggregate.from(halfStars: [6, 6, 6, 8]),
            "dune": RatingAggregate.from(halfStars: [10, 10, 10]),
        ]
        let top = ListenerStats.topRated(aggregates: aggregates, catalog: catalog, limit: 5, minVotes: 3)
        XCTAssertEqual(top.map(\.movieId), ["dune", "room", "heat"])
        XCTAssertFalse(top.contains { $0.movieId == "gate" }, "1-vote averages stay out")
        XCTAssertTrue(ListenerStats.topRated(aggregates: [:], catalog: catalog).isEmpty)
    }

    // MARK: You vs. Listeners

    func testYouVsListenersAgreementAndHotTake() throws {
        var ratings = PersonalRatings()
        ratings.setHalfStars(10, for: "gate")
        ratings.setHalfStars(8, for: "room")
        ratings.setHalfStars(4, for: "heat")
        ratings.setHalfStars(10, for: "dune")
        let aggregates: [String: RatingAggregate] = [
            "gate": RatingAggregate.from(halfStars: [7, 8, 8]),
            "room": RatingAggregate.from(halfStars: [8, 8, 8]),
            "heat": RatingAggregate.from(halfStars: [10]),
            "outsiders": RatingAggregate.from(halfStars: [6, 6, 6]),
        ]
        let comparison = try XCTUnwrap(YouVsListeners.compute(ratings: ratings, aggregates: aggregates, catalog: catalog))
        XCTAssertEqual(Set(comparison.comparisons.map(\.movieId)), ["gate", "room"])
        XCTAssertEqual(comparison.agreement?.movieId, "room")
        XCTAssertEqual(comparison.agreement?.absDelta ?? -1, 0, accuracy: 0.0001)
        XCTAssertEqual(comparison.hotTake?.movieId, "gate")
        XCTAssertGreaterThan(comparison.hotTake?.absDelta ?? 0, 1)
        XCTAssertEqual(comparison.hotTake?.yourHalfStars, 10)
    }

    func testYouVsListenersOmitsWhenNoOverlapOrCountsAreSmall() {
        var ratings = PersonalRatings()
        ratings.setHalfStars(10, for: "gate")
        XCTAssertNil(YouVsListeners.compute(ratings: ratings, aggregates: [:], catalog: catalog))
        XCTAssertNil(YouVsListeners.compute(
            ratings: ratings,
            aggregates: ["gate": RatingAggregate.from(halfStars: [6])],
            catalog: catalog
        ), "a single listener vote is below the floor")
        XCTAssertNil(YouVsListeners.compute(
            ratings: PersonalRatings(),
            aggregates: ["gate": RatingAggregate.from(halfStars: [6, 6, 6])],
            catalog: catalog
        ))
    }

    func testYouVsListenersSingleOverlapIsBothAgreementAndHotTake() throws {
        var ratings = PersonalRatings()
        ratings.setHalfStars(10, for: "gate")
        let comparison = try XCTUnwrap(YouVsListeners.compute(
            ratings: ratings,
            aggregates: ["gate": RatingAggregate.from(halfStars: [6, 8, 8])],
            catalog: catalog
        ))
        XCTAssertEqual(comparison.comparisons.count, 1)
        XCTAssertEqual(comparison.agreement?.movieId, "gate")
        XCTAssertEqual(comparison.hotTake?.movieId, "gate")
    }

    // MARK: Share facts + snapshot extras

    func testShareFactsPreferPersonalThenCatalogFallbacks() {
        var ratings = PersonalRatings()
        ratings.setHalfStars(8, for: "gate")
        ratings.setHalfStars(10, for: "heat")
        let history = [
            SpinResult(movieId: "gate", categoryId: "cat-horror"),
            SpinResult(movieId: "gate", categoryId: "cat-horror"),
            SpinResult(movieId: "heat", categoryId: "cat-prestige"),
        ]
        let facts = StatsShareFacts.make(catalog: catalog, ratings: ratings, history: history)
        XCTAssertEqual(facts.topCategoryName, "Horror")
        XCTAssertEqual(facts.favoriteDecade, "80s")
        XCTAssertEqual(facts.moviesWatched, 2)
        XCTAssertEqual(facts.catalogTotal, 5)
        XCTAssertEqual(facts.averageLabel, "4.5")

        let empty = StatsShareFacts.make(catalog: catalog, ratings: PersonalRatings(), history: [])
        XCTAssertEqual(empty.topCategoryName, "Prestige")
        XCTAssertEqual(empty.favoriteDecade, "80s")
        XCTAssertEqual(empty.averageLabel, "—")
        XCTAssertEqual(empty.moviesWatched, 0)
    }

    func testMostSpunMoviesListedOnSnapshot() {
        let history = [
            SpinResult(movieId: "gate", categoryId: "cat-horror"),
            SpinResult(movieId: "gate", categoryId: "cat-horror"),
            SpinResult(movieId: "heat", categoryId: "cat-prestige"),
        ]
        let snap = StatsCalculator.snapshot(history: history, catalog: catalog)
        XCTAssertEqual(snap.mostSpunMovies.map(\.id), ["gate", "heat"])
        XCTAssertEqual(snap.mostSpunMovies.first, snap.mostSpunMovie)
        XCTAssertTrue(StatsCalculator.snapshot(history: [], catalog: catalog).mostSpunMovies.isEmpty)
        XCTAssertEqual(SpinStats(history: history).spunMovieIDs, ["gate", "heat"])
    }
}
