import Foundation

/// On-device taste data that exists only to tune the model (1.2). Ratings, watched and watchlist stay in
/// `PersonalRatings`; services stay in `MyServices`; spins stay in the spin log. Nothing here leaves the device.
public struct TasteLocalState: Codable, Equatable, Sendable {
    public static let storageKey = "taste.local.v1"

    /// Onboarding picks ("Pick 3 movies you love").
    public var lovedMovies: [String] = []
    /// "Not for Me", in the order they were hidden (Settings lists them).
    public var notForMe: [String] = []
    /// Kept spins (port decision 2): revealed picks the user kept.
    public var keptSpins: [TasteSpin] = []
    /// Settings > Personalize for Me (default on).
    public var personalize = true
    /// For you > Rewatch Favorites (decision #5: off by default).
    public var rewatch = false
    public var onboarded = false
    public var onboardingDismissed = false
    /// Port decision 3: set once on the first 1.2 launch, never recomputed. nil until then.
    public var existingUser: Bool?

    public init() {}

    enum CodingKeys: String, CodingKey { case lovedMovies, notForMe, keptSpins, personalize, rewatch, onboarded, onboardingDismissed, existingUser }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lovedMovies = (try? c.decodeIfPresent([String].self, forKey: .lovedMovies)) ?? []
        notForMe = (try? c.decodeIfPresent([String].self, forKey: .notForMe)) ?? []
        keptSpins = (try? c.decodeIfPresent([TasteSpin].self, forKey: .keptSpins)) ?? []
        personalize = (try? c.decodeIfPresent(Bool.self, forKey: .personalize)) ?? true
        rewatch = (try? c.decodeIfPresent(Bool.self, forKey: .rewatch)) ?? false
        onboarded = (try? c.decodeIfPresent(Bool.self, forKey: .onboarded)) ?? false
        onboardingDismissed = (try? c.decodeIfPresent(Bool.self, forKey: .onboardingDismissed)) ?? false
        existingUser = (try? c.decodeIfPresent(Bool.self, forKey: .existingUser)) ?? nil
    }

    /// Port decision 3: on the first 1.2 launch, an install with any ratings, watched, watchlist, spins or
    /// chosen services is an existing user. Sets the flag once; later calls change nothing.
    public mutating func markExistingUserIfUnset(ratings: PersonalRatings, spinCount: Int, services: MyServices) {
        guard existingUser == nil else { return }
        existingUser = !ratings.entries.values.allSatisfy(\.isEmpty) || spinCount > 0 || !services.ids.isEmpty
    }

    public mutating func toggleNotForMe(_ movieId: String) {
        if let i = notForMe.firstIndex(of: movieId) { notForMe.remove(at: i) } else { notForMe.append(movieId) }
    }

    /// Reset My Taste: the reference `reset_taste` applied to the app's own records.
    public mutating func resetTaste() {
        lovedMovies = []; keptSpins = []; notForMe = []
    }
}

/// Port decision 2: a kept spin is a revealed pick the user didn't re-spin. The pick is pending once revealed;
/// "Spin Again" from the reveal discards it; leaving the wheel or starting a fresh spin later keeps it.
public struct KeptSpinTracker: Equatable, Sendable {
    public private(set) var pending: TasteSpin?
    public init() {}

    public mutating func revealed(movieId: String, day: Double) { pending = TasteSpin(movieId: movieId, day: day) }
    /// "Spin Again" on the reveal: the user rejected the pick.
    public mutating func respun() { pending = nil }
    /// The user left the wheel (or started a fresh spin later): returns the kept pick, if any.
    public mutating func keep() -> TasteSpin? { defer { pending = nil }; return pending }
}

public enum TasteInputs {
    public static let maxKeptSpins = 200

    /// Whole days since 1970-01-01 in the given calendar's time zone (only differences matter).
    public static func dayNumber(_ date: Date, calendar: Calendar = .current) -> Double {
        let start = calendar.startOfDay(for: date)
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month, .day], from: start)
        let d = utc.date(from: c) ?? start
        return (d.timeIntervalSince1970 / 86_400).rounded()
    }

    /// Onboarding "Pick 3 movies you love" grid: newest episode first (Buzzsprout number, the same rule as
    /// the episode order), then movies not on an episode yet, by title.
    public static func onboardingOrder(_ movies: [Movie]) -> [Movie] {
        func newest(_ m: Movie) -> Int {
            m.episodeIds.map { $0.hasPrefix("Buzzsprout-") ? Int($0.dropFirst("Buzzsprout-".count)) ?? -1 : -1 }.max() ?? -1
        }
        return movies.sorted { a, b in
            let na = newest(a), nb = newest(b)
            if na != nb { return na > nb }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }

    /// Whether the full-screen welcome shows (new users only, once); existing users get the Movies card.
    public static func showsOnboardingSheet(_ local: TasteLocalState) -> Bool {
        local.existingUser == false && !local.onboarded && !local.onboardingDismissed
    }
    public static func showsOnboardingCard(_ local: TasteLocalState) -> Bool {
        local.existingUser == true && !local.onboarded && !local.onboardingDismissed
    }

    /// Provider names for the user's chosen service ids, from the catalog's own provider lists.
    public static func serviceNames(_ services: MyServices, catalog: MovieCatalog) -> [String] {
        var names: [Int: String] = [:]
        for m in catalog.movies {
            guard let s = m.streaming else { continue }
            for p in s.stream + s.free + s.rent + s.buy where names[p.id] == nil { names[p.id] = p.name }
        }
        return services.ids.sorted().compactMap { names[$0] }
    }

    /// The model's state from the app's stores. Not for me lives in `local` and wins over ratings.
    public static func state(local: TasteLocalState, ratings: PersonalRatings, recentSpins: [SpinResult],
                             serviceNames: [String], now: Date, calendar: Calendar = .current) -> TasteState {
        var personal: [String: TasteEntry] = [:]
        for (id, e) in ratings.entries where !e.isEmpty {
            personal[id] = TasteEntry(halfStars: e.halfStars, status: e.status?.rawValue)
        }
        for id in local.notForMe { personal[id, default: TasteEntry()].notInterested = true }
        let recent = recentSpins.suffix(TasteModel.recentSpinWindow).map {
            TasteSpin(movieId: $0.movieId, day: dayNumber($0.timestamp, calendar: calendar))
        }
        return TasteState(personal: personal, keptSpins: local.keptSpins, lovedMovies: local.lovedMovies,
                          recentSpins: Array(recent), services: serviceNames, personalize: local.personalize,
                          rewatch: local.rewatch, onboarded: local.onboarded, onboardingDismissed: local.onboardingDismissed,
                          existingUser: local.existingUser ?? false)
    }

    /// The taste catalog from the live movie list (cache or bundle), so a refreshed catalog updates the shelf.
    public static func catalog(_ movies: MovieCatalog) -> TasteCatalog {
        let tm = movies.movies.map { m in
            TasteMovie(id: m.id, title: m.title, year: m.year, genre: m.genre, categories: m.categories,
                       episodeIds: m.episodeIds,
                       streaming: m.streaming.map { s in
                           TasteStreaming(updated: s.updated, stream: s.stream.map { TasteProvider(name: $0.name) },
                                          free: s.free.map { TasteProvider(name: $0.name) },
                                          rent: s.rent.map { TasteProvider(name: $0.name) },
                                          buy: s.buy.map { TasteProvider(name: $0.name) })
                       },
                       related: (m.related ?? []).map { TasteRelatedRef(movieId: $0.movieId, tmdbId: $0.tmdbId) })
        }
        let off = movies.offCatalog.mapValues {
            TasteOffCatalogMovie(tmdbId: $0.tmdbId, title: $0.title, year: $0.year, genre: $0.genre, posterPath: $0.posterPath)
        }
        return TasteCatalog(movies: tm, episodeOrder: TasteCatalog.catalogEpisodeOrder(tm), offCatalog: off)
    }
}

/// 1.2 "rate after watching": ask for a rating when a movie becomes watched and has none yet.
public enum RateAfterWatching {
    public static func shouldPrompt(from old: WatchStatus?, to new: WatchStatus?, halfStars: Int?) -> Bool {
        new == .watched && old != .watched && halfStars == nil
    }
}
