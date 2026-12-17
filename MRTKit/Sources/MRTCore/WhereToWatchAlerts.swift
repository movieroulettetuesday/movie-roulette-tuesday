import Foundation

/// 1.3 Where to Watch alerts (plan-1.3/where-to-watch-alerts-spec.md, Android #41).
/// Pure rules: what counts as "newly streaming on your services", the baseline,
/// the weekly cap, held alerts and the notification copy. The app adds storage,
/// scheduling and the notification itself.

/// What the last checked catalog said about one movie: subscription plus free
/// provider ids (rent and buy never count) and the data's `updated` date.
public struct WhereToWatchEntry: Codable, Equatable, Sendable {
    public var updated: String?
    public var providers: [Int]
    public init(updated: String? = nil, providers: [Int] = []) { self.updated = updated; self.providers = providers }
}

/// The remembered catalog state the next refresh is compared with (movie id -> entry).
public struct WhereToWatchBaseline: Codable, Equatable, Sendable {
    public var movies: [String: WhereToWatchEntry]
    public init(movies: [String: WhereToWatchEntry] = [:]) { self.movies = movies }
}

/// One watchlist movie that newly streams on services the user has.
public struct WhereToWatchAlert: Equatable, Sendable {
    public var movieId: String
    public var title: String
    public var year: Int
    public var providerNames: [String]
    public init(movieId: String, title: String, year: Int, providerNames: [String]) {
        self.movieId = movieId; self.title = title; self.year = year; self.providerNames = providerNames
    }
}

public enum WhereToWatchDiff {
    public static let minGapDays = 7

    public static func entry(_ movie: Movie) -> WhereToWatchEntry? {
        guard let s = movie.streaming else { return nil }
        return WhereToWatchEntry(updated: s.updated, providers: Array(Set((s.stream + s.free).map(\.id))).sorted())
    }

    /// Everything in the catalog now: the baseline set on the first run and when alerts are turned on.
    public static func snapshot(_ movies: [Movie]) -> WhereToWatchBaseline {
        var out: [String: WhereToWatchEntry] = [:]
        for m in movies { if let e = entry(m) { out[m.id] = e } }
        return WhereToWatchBaseline(movies: out)
    }

    /// Older data (an earlier `updated` date) is never news and never replaces the baseline.
    static func isOlder(_ new: WhereToWatchEntry, than old: WhereToWatchEntry) -> Bool {
        guard let n = new.updated, let o = old.updated else { return false }
        return n < o
    }

    /// Watchlist movies that gained a provider the user has. Only a provider that is new in
    /// the data counts, so removed services, services added later and movies added to the
    /// watchlist later never alert. No baseline entry, no data now, or older data: no alert.
    public static func newlyAvailable(old: WhereToWatchBaseline, movies: [Movie], watchlist: Set<String>,
                                      services: MyServices) -> [WhereToWatchAlert] {
        guard !services.isEmpty, !watchlist.isEmpty else { return [] }
        return movies.compactMap { m in
            guard watchlist.contains(m.id), let before = old.movies[m.id], let now = entry(m),
                  !isOlder(now, than: before), let s = m.streaming else { return nil }
            let gained = Set(now.providers.filter { !before.providers.contains($0) && services.contains($0) })
            guard !gained.isEmpty else { return nil }
            var seen = Set<Int>()
            let names = (s.stream + s.free).filter { gained.contains($0.id) && seen.insert($0.id).inserted }.map(\.name)
            return WhereToWatchAlert(movieId: m.id, title: m.title, year: m.year, providerNames: names)
        }
    }

    /// The baseline after a check: the catalog's state, except held movies (not delivered yet)
    /// and movies with no data or only older data keep their old entry.
    public static func next(old: WhereToWatchBaseline, movies: [Movie], hold: Set<String> = []) -> WhereToWatchBaseline {
        var out: [String: WhereToWatchEntry] = [:]
        for m in movies {
            let before = old.movies[m.id]
            let now = entry(m)
            let keep: Bool
            if let before { keep = hold.contains(m.id) || now == nil || isOlder(now!, than: before) } else { keep = false }
            if let e = keep ? before : now { out[m.id] = e }
        }
        return WhereToWatchBaseline(movies: out)
    }

    /// At most one alert per `minGapDays`. A clock moved back never blocks forever.
    public static func isCapped(lastAlertDay: Int?, today: Int) -> Bool {
        guard let last = lastAlertDay else { return false }
        return last <= today && today - last < minGapDays
    }

    public struct Text: Equatable, Sendable {
        public var title: String
        public var body: String
    }

    /// One movie: "Now streaming on Hulu" / "Tremors (1990) from your watchlist is now on Hulu."
    /// Several share one notification.
    public static func text(for alerts: [WhereToWatchAlert]) -> Text? {
        guard let first = alerts.first else { return nil }
        if alerts.count == 1 {
            let on = joinNames(first.providerNames)
            return Text(title: "Now streaming on \(on)", body: "\(first.title) (\(first.year)) from your watchlist is now on \(on).")
        }
        let shown = alerts.prefix(2).map { "\($0.title) on \(joinNames($0.providerNames))" }.joined(separator: ", ")
        let rest = alerts.count - 2
        return Text(title: "\(alerts.count) watchlist movies are now streaming on your services",
                    body: rest > 0 ? "\(shown) and \(rest) more." : "\(shown).")
    }

    static func joinNames(_ names: [String]) -> String {
        switch names.count {
        case 0: return "your services"
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default: return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
    }

    /// Where a tap goes: one movie opens its Where to Watch section, several open the Watchlist.
    public static func tapLink(movieIds: [String]) -> DeepLink {
        movieIds.count == 1 ? .whereToWatch(id: movieIds[0]) : .watchlist
    }

    /// One check after an applied catalog refresh (or a background refresh).
    public struct Outcome: Equatable, Sendable {
        public var baseline: WhereToWatchBaseline
        public var lastAlertDay: Int?
        /// What was posted (empty when nothing was, including when held).
        public var delivered: [WhereToWatchAlert]
    }

    /// No baseline: record one, alert about nothing. Otherwise find alerts; deliver unless capped;
    /// a capped or undeliverable alert keeps that movie's old baseline so it goes out later if
    /// it still applies. `deliver` returns false when nothing was posted (notifications off).
    public static func check(old: WhereToWatchBaseline?, movies: [Movie], watchlist: Set<String>, services: MyServices,
                             today: Int, lastAlertDay: Int?,
                             deliver: ([WhereToWatchAlert]) async -> Bool) async -> Outcome {
        guard let old else { return Outcome(baseline: snapshot(movies), lastAlertDay: lastAlertDay, delivered: []) }
        let alerts = newlyAvailable(old: old, movies: movies, watchlist: watchlist, services: services)
        var hold = Set<String>()
        var last = lastAlertDay
        var delivered: [WhereToWatchAlert] = []
        if !alerts.isEmpty {
            if !isCapped(lastAlertDay: lastAlertDay, today: today), await deliver(alerts) {
                last = today
                delivered = alerts
            } else {
                hold = Set(alerts.map(\.movieId))
            }
        }
        return Outcome(baseline: next(old: old, movies: movies, hold: hold), lastAlertDay: last, delivered: delivered)
    }
}
