import Foundation

/// Decade labels used on the Stats tab (`70s`, `80s`, `00s`, `2010s`, …).
public enum DecadeMath {
    /// Start year of the decade (`1987` → `1980`). Non-positive years return `0`.
    public static func startYear(for year: Int) -> Int {
        guard year > 0 else { return 0 }
        return (year / 10) * 10
    }

    /// `70s`, `80s`, `90s`, `00s`, `2010s`, `2020s`. Unknown years → `"Unknown"`.
    public static func label(forYear year: Int) -> String {
        let start = startYear(for: year)
        guard start > 0 else { return "Unknown" }
        if start == 2000 { return "00s" }
        if start >= 2010 { return "\(start)s" }
        return String(format: "%02ds", start % 100)
    }
}

public struct CountedDecade: Equatable, Sendable, Identifiable {
    public var decade: String
    public var startYear: Int
    public var count: Int
    public var id: String { decade }

    public init(decade: String, startYear: Int, count: Int) {
        self.decade = decade
        self.startYear = startYear
        self.count = count
    }
}

public struct RatingBucket: Equatable, Sendable, Identifiable {
    /// Half-stars 1...10 (`1` = 0.5★, `10` = 5★).
    public var halfStars: Int
    public var stars: Double { HalfStars.stars(halfStars) }
    public var label: String { HalfStars.label(halfStars) }
    public var count: Int
    public var id: Int { halfStars }

    public init(halfStars: Int, count: Int) {
        self.halfStars = halfStars
        self.count = count
    }
}

/// Catalog show movies the user has watched, as a ring fraction.
public struct ShowProgress: Equatable, Sendable {
    public var watched: Int
    public var total: Int

    public init(watched: Int, total: Int) {
        self.watched = max(0, watched)
        self.total = max(0, total)
    }

    /// `0` when the catalog is empty; otherwise `watched / total`, capped at 1.
    public var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, Double(watched) / Double(total))
    }

    public var label: String { "\(watched) / \(total)" }
}

/// Personal aggregations for the Stats tab (pure; no SwiftUI).
public enum PersonalShowStats {
    /// Catalog movies marked watched. Rating a movie implies watched.
    public static func showProgress(ratings: PersonalRatings, catalog: MovieCatalog?) -> ShowProgress {
        let movies = catalog?.movies ?? []
        let ids = Set(movies.map(\.id))
        let watched = ratings.watched.intersection(ids).count
        return ShowProgress(watched: watched, total: movies.count)
    }

    /// Always 10 buckets, 0.5★ through 5★, including zeros.
    public static func ratingHistogram(ratings: PersonalRatings) -> [RatingBucket] {
        var counts = [Int](repeating: 0, count: 10)
        for entry in ratings.entries.values {
            guard let half = entry.halfStars, HalfStars.range.contains(half) else { continue }
            counts[half - 1] += 1
        }
        return (1...10).map { RatingBucket(halfStars: $0, count: counts[$0 - 1]) }
    }

    public static func hasAnyRatings(_ histogram: [RatingBucket]) -> Bool {
        histogram.contains { $0.count > 0 }
    }

    /// Unique catalog movies the user spun, watched, or rated.
    public static func personalMovieIDs(
        ratings: PersonalRatings,
        spinStats: SpinStats,
        catalog: MovieCatalog?
    ) -> Set<String> {
        let catalogIDs = Set((catalog?.movies ?? []).map(\.id))
        var ids = ratings.watched
        for (id, entry) in ratings.entries where entry.halfStars != nil {
            ids.insert(id)
        }
        ids.formUnion(spinStats.spunMovieIDs)
        if catalogIDs.isEmpty { return ids }
        return ids.intersection(catalogIDs)
    }

    /// Decades of the given movies, oldest first. Movies missing from the
    /// catalog or with a non-positive year are skipped.
    public static func decadeHistogram(movieIDs: Set<String>, catalog: MovieCatalog?) -> [CountedDecade] {
        var counts: [Int: Int] = [:]
        for id in movieIDs {
            guard let year = catalog?.movie(withId: id)?.year, year > 0 else { continue }
            counts[DecadeMath.startYear(for: year), default: 0] += 1
        }
        return counts.keys.sorted().map { start in
            CountedDecade(decade: DecadeMath.label(forYear: start), startYear: start, count: counts[start] ?? 0)
        }
    }

    /// Highest count; ties go to the older decade.
    public static func favoriteDecade(_ decades: [CountedDecade]) -> CountedDecade? {
        decades.max { a, b in
            if a.count != b.count { return a.count < b.count }
            return a.startYear > b.startYear
        }
    }
}

/// Catalog-wide "The Show by the Numbers" facts.
public struct ShowByTheNumbers: Equatable, Sendable {
    public var episodeCount: Int
    public var movieCount: Int
    public var mostCoveredDecade: CountedDecade?
    public var mostCoveredCategory: CountedID?

    public init(
        episodeCount: Int,
        movieCount: Int,
        mostCoveredDecade: CountedDecade?,
        mostCoveredCategory: CountedID?
    ) {
        self.episodeCount = episodeCount
        self.movieCount = movieCount
        self.mostCoveredDecade = mostCoveredDecade
        self.mostCoveredCategory = mostCoveredCategory
    }

    /// Live feed count when it has arrived; otherwise unique episode ids on
    /// catalog movies; otherwise dinner-record count.
    public static func resolvedEpisodeCount(
        liveCount: Int,
        catalog: MovieCatalog?,
        dinners: DinnerCatalog
    ) -> Int {
        if liveCount > 0 { return liveCount }
        let fromMovies = Set((catalog?.movies ?? []).flatMap(\.episodeIds)).count
        if fromMovies > 0 { return fromMovies }
        return dinners.records.count
    }

    public static func compute(
        catalog: MovieCatalog?,
        liveEpisodeCount: Int,
        dinners: DinnerCatalog
    ) -> ShowByTheNumbers {
        let movies = catalog?.movies ?? []
        let decades = PersonalShowStats.decadeHistogram(
            movieIDs: Set(movies.map(\.id)),
            catalog: catalog
        )
        var categoryCounts: [String: Int] = [:]
        for movie in movies {
            for id in movie.categories {
                categoryCounts[id, default: 0] += 1
            }
        }
        let topCategory = StatsCalculator.ranked(categoryCounts).first.map {
            CountedID(id: $0.key, count: $0.count)
        }
        return ShowByTheNumbers(
            episodeCount: resolvedEpisodeCount(liveCount: liveEpisodeCount, catalog: catalog, dinners: dinners),
            movieCount: movies.count,
            mostCoveredDecade: PersonalShowStats.favoriteDecade(decades),
            mostCoveredCategory: topCategory
        )
    }
}

public struct CountedDish: Equatable, Sendable, Identifiable {
    public var name: String
    public var count: Int
    public var id: String { name }

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }
}

/// Facts computed only from fields that exist on `dinners.json`.
public struct DinnerStats: Equatable, Sendable {
    public var recordCount: Int
    public var loggedCount: Int
    public var withMainCount: Int
    public var withSidesCount: Int
    public var withDessertCount: Int
    public var topDish: CountedDish?
    public var topMain: CountedDish?

    public init(
        recordCount: Int,
        loggedCount: Int,
        withMainCount: Int,
        withSidesCount: Int,
        withDessertCount: Int,
        topDish: CountedDish?,
        topMain: CountedDish?
    ) {
        self.recordCount = recordCount
        self.loggedCount = loggedCount
        self.withMainCount = withMainCount
        self.withSidesCount = withSidesCount
        self.withDessertCount = withDessertCount
        self.topDish = topDish
        self.topMain = topMain
    }

    public static func compute(_ catalog: DinnerCatalog) -> DinnerStats {
        var logged = 0, mains = 0, sides = 0, dessert = 0
        var dishCounts: [String: (display: String, count: Int)] = [:]
        var mainCounts: [String: (display: String, count: Int)] = [:]

        for record in catalog.records {
            guard let dinner = record.visibleDinner else { continue }
            logged += 1
            if !dinner.mains.isEmpty { mains += 1 }
            if !dinner.sides.isEmpty { sides += 1 }
            if !dinner.dessert.isEmpty { dessert += 1 }
            for item in dinner.mains {
                bump(&mainCounts, item)
                bump(&dishCounts, item)
            }
            for item in dinner.sides + dinner.dessert {
                bump(&dishCounts, item)
            }
        }

        return DinnerStats(
            recordCount: catalog.records.count,
            loggedCount: logged,
            withMainCount: mains,
            withSidesCount: sides,
            withDessertCount: dessert,
            topDish: top(dishCounts),
            topMain: top(mainCounts)
        )
    }

    private static func bump(_ counts: inout [String: (display: String, count: Int)], _ item: String) {
        let key = item.lowercased()
        if var existing = counts[key] {
            existing.count += 1
            counts[key] = existing
        } else {
            counts[key] = (item, 1)
        }
    }

    /// Highest count; ties break by display name (case-insensitive, then raw).
    private static func top(_ counts: [String: (display: String, count: Int)]) -> CountedDish? {
        counts.values.max { a, b in
            if a.count != b.count { return a.count < b.count }
            let order = a.display.localizedCaseInsensitiveCompare(b.display)
            if order != .orderedSame { return order == .orderedDescending }
            return a.display > b.display
        }.map { CountedDish(name: $0.display, count: $0.count) }
    }
}

public struct ListenerMovieRank: Equatable, Sendable, Identifiable {
    public var movieId: String
    public var title: String
    public var average: Double
    public var count: Int
    public var id: String { movieId }

    public init(movieId: String, title: String, average: Double, count: Int) {
        self.movieId = movieId
        self.title = title
        self.average = average
        self.count = count
    }
}

public enum ListenerStats {
    /// Votes needed before a listener average is used in rankings or You vs. Listeners.
    public static let minimumVotes = 3

    /// Highest listener average first; ties by vote count, then title.
    public static func topRated(
        aggregates: [String: RatingAggregate],
        catalog: MovieCatalog?,
        limit: Int = 5,
        minVotes: Int = minimumVotes
    ) -> [ListenerMovieRank] {
        let floor = max(1, minVotes)
        let rows: [ListenerMovieRank] = aggregates.compactMap { id, aggregate in
            guard aggregate.count >= floor, let average = aggregate.average, average.isFinite else { return nil }
            let title = catalog?.movie(withId: id)?.title ?? id
            return ListenerMovieRank(movieId: id, title: title, average: average, count: aggregate.count)
        }
        return Array(rows.sorted { a, b in
            if a.average != b.average { return a.average > b.average }
            if a.count != b.count { return a.count > b.count }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }.prefix(max(0, limit)))
    }
}

/// Personal ratings compared with listener averages that meet the vote floor.
public struct YouVsListeners: Equatable, Sendable {
    public struct Comparison: Equatable, Sendable, Identifiable {
        public var movieId: String
        public var title: String
        public var yourHalfStars: Int
        public var yourStars: Double { HalfStars.stars(yourHalfStars) }
        public var listenerAverage: Double
        public var listenerCount: Int
        /// Your stars minus the listener average.
        public var delta: Double { yourStars - listenerAverage }
        public var absDelta: Double { abs(delta) }
        public var id: String { movieId }

        public init(
            movieId: String,
            title: String,
            yourHalfStars: Int,
            listenerAverage: Double,
            listenerCount: Int
        ) {
            self.movieId = movieId
            self.title = title
            self.yourHalfStars = yourHalfStars
            self.listenerAverage = listenerAverage
            self.listenerCount = listenerCount
        }
    }

    public var comparisons: [Comparison]
    /// Closest to the listener average. Ties: more votes, then title.
    public var agreement: Comparison?
    /// Largest absolute difference. Ties: more votes, then title.
    public var hotTake: Comparison?

    public init(comparisons: [Comparison], agreement: Comparison?, hotTake: Comparison?) {
        self.comparisons = comparisons
        self.agreement = agreement
        self.hotTake = hotTake
    }

    /// `nil` when there is no overlapping rating that meets `minVotes`.
    public static func compute(
        ratings: PersonalRatings,
        aggregates: [String: RatingAggregate],
        catalog: MovieCatalog?,
        minVotes: Int = ListenerStats.minimumVotes
    ) -> YouVsListeners? {
        let floor = max(1, minVotes)
        let comparisons: [Comparison] = ratings.entries.compactMap { id, entry in
            guard let half = entry.halfStars else { return nil }
            guard let aggregate = aggregates[id], aggregate.count >= floor,
                  let average = aggregate.average, average.isFinite else { return nil }
            let title = catalog?.movie(withId: id)?.title ?? id
            return Comparison(
                movieId: id,
                title: title,
                yourHalfStars: half,
                listenerAverage: average,
                listenerCount: aggregate.count
            )
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

        guard !comparisons.isEmpty else { return nil }

        let agreement = comparisons.min { a, b in
            if a.absDelta != b.absDelta { return a.absDelta < b.absDelta }
            if a.listenerCount != b.listenerCount { return a.listenerCount > b.listenerCount }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
        let hotTake = comparisons.max { a, b in
            if a.absDelta != b.absDelta { return a.absDelta < b.absDelta }
            if a.listenerCount != b.listenerCount { return a.listenerCount < b.listenerCount }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedDescending
        }
        return YouVsListeners(comparisons: comparisons, agreement: agreement, hotTake: hotTake)
    }
}

/// Copy for the shareable Stats card (pure).
public struct StatsShareFacts: Equatable, Sendable {
    public var topCategoryName: String
    public var favoriteDecade: String
    public var moviesWatched: Int
    public var catalogTotal: Int
    public var averageStars: Double?

    public init(
        topCategoryName: String,
        favoriteDecade: String,
        moviesWatched: Int,
        catalogTotal: Int,
        averageStars: Double?
    ) {
        self.topCategoryName = topCategoryName
        self.favoriteDecade = favoriteDecade
        self.moviesWatched = moviesWatched
        self.catalogTotal = catalogTotal
        self.averageStars = averageStars
    }

    public var averageLabel: String {
        guard let averageStars else { return "—" }
        return HalfStars.label(stars: averageStars)
    }

    public var watchedLabel: String { "\(moviesWatched) / \(catalogTotal)" }

    public static func make(
        catalog: MovieCatalog?,
        ratings: PersonalRatings,
        history: [SpinResult],
        archive: SpinHistoryArchive = .empty
    ) -> StatsShareFacts {
        let snap = StatsCalculator.snapshot(history: history, catalog: catalog, archive: archive)
        let progress = PersonalShowStats.showProgress(ratings: ratings, catalog: catalog)
        let personalIDs = PersonalShowStats.personalMovieIDs(
            ratings: ratings,
            spinStats: SpinStats(history: history, archive: archive),
            catalog: catalog
        )
        let personalDecades = PersonalShowStats.decadeHistogram(movieIDs: personalIDs, catalog: catalog)
        let show = ShowByTheNumbers.compute(catalog: catalog, liveEpisodeCount: 0, dinners: .empty)
        let decade = PersonalShowStats.favoriteDecade(personalDecades)?.decade
            ?? show.mostCoveredDecade?.decade
            ?? "—"
        let categoryID = snap.mostSpunCategory?.id ?? show.mostCoveredCategory?.id
        let categoryName = categoryID.flatMap { catalog?.category(withId: $0)?.displayName } ?? "—"
        let summary = PersonalRatingsSummary(ratings: ratings, catalog: catalog)
        return StatsShareFacts(
            topCategoryName: categoryName,
            favoriteDecade: decade,
            moviesWatched: progress.watched,
            catalogTotal: progress.total,
            averageStars: summary.averageStars
        )
    }
}
