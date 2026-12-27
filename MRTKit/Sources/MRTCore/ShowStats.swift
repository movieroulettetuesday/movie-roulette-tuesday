import Foundation

/// Read-only aggregations for the Apple TV Stats tab (and any other surface
/// that wants the same numbers). Pure Foundation; no SwiftUI.
public enum ShowStats {
    // MARK: - Show progress ring

    /// Catalog movies marked watched on this device, over the catalog size.
    public struct Progress: Equatable, Sendable {
        public var watched: Int
        public var total: Int

        public init(watched: Int, total: Int) {
            self.watched = max(0, watched)
            self.total = max(0, total)
        }

        /// 0 when the catalog is empty; otherwise watched / total, clamped to 0...1.
        public var fraction: Double {
            guard total > 0 else { return 0 }
            return min(1, Double(watched) / Double(total))
        }

        /// `"12 / 188"`.
        public var label: String { "\(watched) / \(total)" }
    }

    /// Counts catalog movies whose personal status is `.watched`.
    /// Ratings write `.watched`, so a rated catalog movie is included.
    public static func showProgress(catalog: MovieCatalog?, ratings: PersonalRatings) -> Progress {
        let movies = catalog?.movies ?? []
        let ids = Set(movies.map(\.id))
        let watched = ratings.watched.intersection(ids).count
        return Progress(watched: watched, total: movies.count)
    }

    // MARK: - Rating histogram (0.5★ … 5★)

    public struct HistogramBucket: Equatable, Sendable, Identifiable {
        /// Half-stars 1...10.
        public var halfStars: Int
        public var count: Int

        public var id: Int { halfStars }
        public var stars: Double { HalfStars.stars(halfStars) }
        /// `"0.5"` … `"5"`.
        public var label: String { HalfStars.label(halfStars) }

        public init(halfStars: Int, count: Int) {
            self.halfStars = halfStars
            self.count = count
        }
    }

    /// Always ten buckets, half-star 1 through 10, even when nothing is rated.
    public static func ratingHistogram(ratings: PersonalRatings) -> [HistogramBucket] {
        var counts = [Int](repeating: 0, count: 10)
        for entry in ratings.entries.values {
            guard let half = entry.halfStars, HalfStars.range.contains(half) else { continue }
            counts[half - 1] += 1
        }
        return (1...10).map { HistogramBucket(halfStars: $0, count: counts[$0 - 1]) }
    }

    // MARK: - Decades

    public struct DecadeCount: Equatable, Sendable, Identifiable {
        /// First year of the decade, e.g. 1980.
        public var decade: Int
        public var count: Int

        public var id: Int { decade }
        public var label: String { "\(decade)s" }

        public init(decade: Int, count: Int) {
            self.decade = decade
            self.count = count
        }
    }

    public static func decade(forYear year: Int) -> Int { (year / 10) * 10 }

    /// Catalog decades for movies this device has watched, spun, or rated.
    /// Sorted by decade ascending. Empty when none of those movies are in the catalog.
    public static func decades(
        catalog: MovieCatalog?,
        ratings: PersonalRatings,
        stats: SpinStats
    ) -> [DecadeCount] {
        guard let catalog else { return [] }
        var ids = stats.spunMovieIDs
        ids.formUnion(ratings.watched)
        ids.formUnion(ratings.entries.compactMap { $0.value.halfStars == nil ? nil : $0.key })
        var counts: [Int: Int] = [:]
        for id in ids {
            guard let movie = catalog.movie(withId: id) else { continue }
            counts[decade(forYear: movie.year), default: 0] += 1
        }
        return counts.keys.sorted().map { DecadeCount(decade: $0, count: counts[$0] ?? 0) }
    }

    /// Every catalog movie, grouped by decade. Used by "The Show by the Numbers".
    public static func catalogDecades(_ catalog: MovieCatalog?) -> [DecadeCount] {
        guard let catalog else { return [] }
        var counts: [Int: Int] = [:]
        for movie in catalog.movies {
            counts[decade(forYear: movie.year), default: 0] += 1
        }
        return counts.keys.sorted().map { DecadeCount(decade: $0, count: counts[$0] ?? 0) }
    }

    /// Highest count; ties go to the earlier decade.
    public static func mostCoveredDecade(_ decades: [DecadeCount]) -> DecadeCount? {
        decades.max { a, b in
            if a.count != b.count { return a.count < b.count }
            return a.decade > b.decade
        }
    }

    // MARK: - Category slices (wheel colors)

    public struct CategorySlice: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var count: Int
        /// Wheel / Clean Pro hex (`RouletteCategory.displayHex`).
        public var colorHex: String

        public init(id: String, name: String, count: Int, colorHex: String) {
            self.id = id
            self.name = name
            self.count = count
            self.colorHex = colorHex
        }
    }

    /// Spin-history category slices, keeping the incoming ranked order.
    public static func categorySlices(breakdown: [CountedID], catalog: MovieCatalog?) -> [CategorySlice] {
        breakdown.map { row in
            let category = catalog?.category(withId: row.id)
            return CategorySlice(
                id: row.id,
                name: category?.displayName ?? row.id,
                count: row.count,
                colorHex: category?.displayHex ?? "#8E8E93"
            )
        }
    }

    /// How many catalog movies sit in each category. A movie in two categories counts twice.
    public static func catalogCategoryCoverage(_ catalog: MovieCatalog?) -> [CategorySlice] {
        guard let catalog else { return [] }
        var counts: [String: Int] = [:]
        for movie in catalog.movies {
            for id in movie.categories {
                counts[id, default: 0] += 1
            }
        }
        return StatsCalculator.ranked(counts).map { row in
            let category = catalog.category(withId: row.key)
            return CategorySlice(
                id: row.key,
                name: category?.displayName ?? row.key,
                count: row.count,
                colorHex: category?.displayHex ?? "#8E8E93"
            )
        }
    }

    // MARK: - Ranked movie rows

    public struct RankedMovie: Equatable, Sendable, Identifiable {
        public var movieId: String
        public var title: String
        public var count: Int?
        public var halfStars: Int?
        public var listenerAverage: Double?
        public var listenerCount: Int?

        public var id: String { movieId }

        public init(
            movieId: String,
            title: String,
            count: Int? = nil,
            halfStars: Int? = nil,
            listenerAverage: Double? = nil,
            listenerCount: Int? = nil
        ) {
            self.movieId = movieId
            self.title = title
            self.count = count
            self.halfStars = halfStars
            self.listenerAverage = listenerAverage
            self.listenerCount = listenerCount
        }
    }

    public static func mostSpunMovies(
        stats: SpinStats,
        catalog: MovieCatalog?,
        limit: Int = 8
    ) -> [RankedMovie] {
        stats.rankedMovies(limit: limit).compactMap { row in
            guard let movie = catalog?.movie(withId: row.id) else { return nil }
            return RankedMovie(movieId: movie.id, title: movie.title, count: row.count)
        }
    }

    // MARK: - The Show by the Numbers

    public struct ShowNumbers: Equatable, Sendable {
        public var episodeCount: Int
        public var movieCount: Int
        public var mostCoveredDecade: DecadeCount?
        public var mostCoveredCategory: CategorySlice?
        public var topListenerMovies: [RankedMovie]

        public init(
            episodeCount: Int,
            movieCount: Int,
            mostCoveredDecade: DecadeCount?,
            mostCoveredCategory: CategorySlice?,
            topListenerMovies: [RankedMovie]
        ) {
            self.episodeCount = episodeCount
            self.movieCount = movieCount
            self.mostCoveredDecade = mostCoveredDecade
            self.mostCoveredCategory = mostCoveredCategory
            self.topListenerMovies = topListenerMovies
        }
    }

    /// Live episode list when it has loaded; otherwise unique episode ids on catalog movies.
    public static func episodeCount(liveCount: Int, catalog: MovieCatalog?) -> Int {
        if liveCount > 0 { return liveCount }
        let ids = Set((catalog?.movies ?? []).flatMap(\.episodeIds))
        return ids.count
    }

    /// Catalog facts that stay visible at 0 spins and 0 ratings.
    /// `listenerAverages` / `listenerCounts` come from Cloudflare community ratings.
    public static func showNumbers(
        catalog: MovieCatalog?,
        liveEpisodeCount: Int,
        listenerAverages: [String: Double],
        listenerCounts: [String: Int],
        topListenerLimit: Int = 5
    ) -> ShowNumbers {
        let movies = catalog?.movies ?? []
        let top = topListenerRated(
            catalog: catalog,
            averages: listenerAverages,
            counts: listenerCounts,
            limit: topListenerLimit
        )
        return ShowNumbers(
            episodeCount: episodeCount(liveCount: liveEpisodeCount, catalog: catalog),
            movieCount: movies.count,
            mostCoveredDecade: mostCoveredDecade(catalogDecades(catalog)),
            mostCoveredCategory: catalogCategoryCoverage(catalog).first,
            topListenerMovies: top
        )
    }

    /// Highest listener average first; ties by rating count, then title.
    public static func topListenerRated(
        catalog: MovieCatalog?,
        averages: [String: Double],
        counts: [String: Int],
        limit: Int = 5
    ) -> [RankedMovie] {
        let rows: [RankedMovie] = averages.compactMap { id, average in
            guard average.isFinite, average > 0 else { return nil }
            let count = counts[id, default: 0]
            guard count > 0 else { return nil }
            guard let movie = catalog?.movie(withId: id) else { return nil }
            return RankedMovie(
                movieId: movie.id,
                title: movie.title,
                listenerAverage: average,
                listenerCount: count
            )
        }
        let ranked = rows.sorted { a, b in
            let aa = a.listenerAverage ?? 0, ba = b.listenerAverage ?? 0
            if aa != ba { return aa > ba }
            let ac = a.listenerCount ?? 0, bc = b.listenerCount ?? 0
            if ac != bc { return ac > bc }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
        return Array(ranked.prefix(max(0, limit)))
    }

    // MARK: - Dinner stats (from dinners.json)

    public struct DinnerStats: Equatable, Sendable {
        public var episodeRecords: Int
        public var visibleDinners: Int
        public var dinnersWithDessert: Int
        public var dinnersWithSides: Int
        public var uniqueDishes: Int
        public var mostCommonMain: String?
        public var mostCommonMainCount: Int
        public var mostCommonSide: String?
        public var mostCommonSideCount: Int
        public var mostCommonDessert: String?
        public var mostCommonDessertCount: Int
        public var chickenDinners: Int
        public var pastaDinners: Int
        /// Ready-to-show lines. Empty when the catalog has no records.
        public var facts: [String]

        public init(
            episodeRecords: Int,
            visibleDinners: Int,
            dinnersWithDessert: Int,
            dinnersWithSides: Int,
            uniqueDishes: Int,
            mostCommonMain: String?,
            mostCommonMainCount: Int,
            mostCommonSide: String?,
            mostCommonSideCount: Int,
            mostCommonDessert: String?,
            mostCommonDessertCount: Int,
            chickenDinners: Int,
            pastaDinners: Int,
            facts: [String]
        ) {
            self.episodeRecords = episodeRecords
            self.visibleDinners = visibleDinners
            self.dinnersWithDessert = dinnersWithDessert
            self.dinnersWithSides = dinnersWithSides
            self.uniqueDishes = uniqueDishes
            self.mostCommonMain = mostCommonMain
            self.mostCommonMainCount = mostCommonMainCount
            self.mostCommonSide = mostCommonSide
            self.mostCommonSideCount = mostCommonSideCount
            self.mostCommonDessert = mostCommonDessert
            self.mostCommonDessertCount = mostCommonDessertCount
            self.chickenDinners = chickenDinners
            self.pastaDinners = pastaDinners
            self.facts = facts
        }
    }

    /// Facts computed only from `DinnerCatalog` records (bundled or refreshed `dinners.json`).
    public static func dinnerStats(_ catalog: DinnerCatalog) -> DinnerStats {
        let records = catalog.records
        var mains: [String] = []
        var sides: [String] = []
        var desserts: [String] = []
        var visible = 0
        var withDessert = 0
        var withSides = 0
        var chicken = 0
        var pasta = 0
        var unique = Set<String>()

        for record in records {
            guard let dinner = record.visibleDinner else { continue }
            visible += 1
            if !dinner.dessert.isEmpty { withDessert += 1 }
            if !dinner.sides.isEmpty { withSides += 1 }
            mains.append(contentsOf: dinner.mains)
            sides.append(contentsOf: dinner.sides)
            desserts.append(contentsOf: dinner.dessert)
            let dishes = dinner.mains + dinner.sides + dinner.dessert
            for dish in dishes { unique.insert(normalizedDish(dish)) }
            let blob = dishes.joined(separator: " ").lowercased()
            if blob.contains("chicken") { chicken += 1 }
            if blob.contains("pasta") { pasta += 1 }
        }

        let topMain = mostCommonDish(mains)
        let topSide = mostCommonDish(sides)
        let topDessert = mostCommonDish(desserts)

        var facts: [String] = []
        if !records.isEmpty {
            facts.append("\(visible) dinners recorded across \(records.count) episodes")
        }
        if let topMain {
            facts.append("\(topMain.name) is the most common main (\(topMain.count)×)")
        }
        if let topSide {
            facts.append("\(topSide.name) is the most common side (\(topSide.count)×)")
        }
        if let topDessert {
            facts.append("\(topDessert.name) is the most common dessert (\(topDessert.count)×)")
        }
        if withDessert > 0 {
            facts.append("\(withDessert) dinners included dessert")
        }
        if chicken > 0 {
            facts.append("Chicken showed up in \(chicken) dinners")
        }
        if pasta > 0 {
            facts.append("Pasta showed up in \(pasta) dinners")
        }
        if unique.count > 0 {
            facts.append("\(unique.count) distinct dishes named on the show")
        }

        return DinnerStats(
            episodeRecords: records.count,
            visibleDinners: visible,
            dinnersWithDessert: withDessert,
            dinnersWithSides: withSides,
            uniqueDishes: unique.count,
            mostCommonMain: topMain?.name,
            mostCommonMainCount: topMain?.count ?? 0,
            mostCommonSide: topSide?.name,
            mostCommonSideCount: topSide?.count ?? 0,
            mostCommonDessert: topDessert?.name,
            mostCommonDessertCount: topDessert?.count ?? 0,
            chickenDinners: chicken,
            pastaDinners: pasta,
            facts: facts
        )
    }

    static func normalizedDish(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    /// Highest count; ties broken by normalized name ascending. Display uses the first-seen spelling.
    static func mostCommonDish(_ items: [String]) -> (name: String, count: Int)? {
        var counts: [String: Int] = [:]
        var display: [String: String] = [:]
        for item in items {
            let key = normalizedDish(item)
            guard !key.isEmpty else { continue }
            counts[key, default: 0] += 1
            if display[key] == nil { display[key] = item.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        guard let winner = counts.max(by: { a, b in
            if a.value != b.value { return a.value < b.value }
            return a.key > b.key
        }) else { return nil }
        return (display[winner.key] ?? winner.key, winner.value)
    }

    // MARK: - You vs. Listeners

    public struct ListenerComparison: Equatable, Sendable, Identifiable {
        public var movieId: String
        public var title: String
        public var yourHalfStars: Int
        public var listenerAverage: Double
        public var listenerCount: Int

        public var id: String { movieId }
        public var yourStars: Double { HalfStars.stars(yourHalfStars) }
        /// Your stars minus the listener average. Positive: you rated higher.
        public var delta: Double { yourStars - listenerAverage }

        /// `"You rated The Gate 5★ · listeners average 3.8★"`
        public var headline: String {
            let yours = HalfStars.label(yourHalfStars)
            let listeners = String(format: "%.1f", listenerAverage)
            return "You rated \(title) \(yours)★ · listeners average \(listeners)★"
        }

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

    public struct YouVsListeners: Equatable, Sendable {
        public var overlapCount: Int
        public var agreement: ListenerComparison?
        public var hotTake: ListenerComparison?

        public var isEmpty: Bool { overlapCount == 0 }
        /// True when agreement and hot take are the same movie (only one overlap).
        public var isSingleOverlap: Bool {
            guard let agreement, let hotTake else { return overlapCount <= 1 }
            return agreement.movieId == hotTake.movieId
        }

        public init(overlapCount: Int, agreement: ListenerComparison?, hotTake: ListenerComparison?) {
            self.overlapCount = overlapCount
            self.agreement = agreement
            self.hotTake = hotTake
        }
    }

    /// Personal ratings that also have a Cloudflare listener average.
    /// Agreement = smallest absolute gap; hot take = largest. Nil sides when there is no overlap.
    public static func youVsListeners(
        ratings: PersonalRatings,
        catalog: MovieCatalog?,
        listenerAverages: [String: Double],
        listenerCounts: [String: Int]
    ) -> YouVsListeners {
        var rows: [ListenerComparison] = []
        for (id, entry) in ratings.entries {
            guard let half = entry.halfStars else { continue }
            guard let average = listenerAverages[id], average.isFinite else { continue }
            let count = listenerCounts[id, default: 0]
            guard count > 0 else { continue }
            let title = catalog?.movie(withId: id)?.title ?? id
            rows.append(ListenerComparison(
                movieId: id,
                title: title,
                yourHalfStars: half,
                listenerAverage: average,
                listenerCount: count
            ))
        }
        guard !rows.isEmpty else {
            return YouVsListeners(overlapCount: 0, agreement: nil, hotTake: nil)
        }
        let agreement = rows.min { a, b in
            let da = abs(a.delta), db = abs(b.delta)
            if da != db { return da < db }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
        let hotTake = rows.max { a, b in
            let da = abs(a.delta), db = abs(b.delta)
            if da != db { return da < db }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedDescending
        }
        return YouVsListeners(overlapCount: rows.count, agreement: agreement, hotTake: hotTake)
    }
}
