import Foundation

/// 1.3 Spin options (matches Android #40, spec plan-1.3/spin-options-spec.md).
/// Three switches, all off by default, stored on this device only under their own
/// key, so Reset My Taste (which rewrites `TasteLocalState`) never touches them.
public struct SpinOptions: Equatable, Sendable {
    public static let storageKey = "spinOptions.v1"

    public var spinForMe = false
    public var includeRewatches = false
    public var onlyMyServices = false

    public init(spinForMe: Bool = false, includeRewatches: Bool = false, onlyMyServices: Bool = false) {
        self.spinForMe = spinForMe; self.includeRewatches = includeRewatches; self.onlyMyServices = onlyMyServices
    }

    /// Stored as a comma list of the switches that are on ("spinForMe,includeRewatches,onlyMyServices").
    public init(serialized: String) {
        let on = Set(serialized.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        spinForMe = on.contains("spinForMe")
        includeRewatches = on.contains("includeRewatches")
        onlyMyServices = on.contains("onlyMyServices")
    }

    public var serialized: String {
        [spinForMe ? "spinForMe" : nil, includeRewatches ? "includeRewatches" : nil, onlyMyServices ? "onlyMyServices" : nil]
            .compactMap { $0 }.joined(separator: ",")
    }

    /// What actually applies to a spin. Spin for me needs Personalize; rewatches need Spin for me;
    /// Only my services needs at least one service picked (otherwise it is disabled and shown off).
    public struct Effective: Equatable, Sendable {
        public let spinForMe: Bool
        public let includeRewatches: Bool
        public let onlyMyServices: Bool
        public static let classic = Effective(spinForMe: false, includeRewatches: false, onlyMyServices: false)
        public init(spinForMe: Bool, includeRewatches: Bool, onlyMyServices: Bool) {
            self.spinForMe = spinForMe; self.includeRewatches = includeRewatches; self.onlyMyServices = onlyMyServices
        }
        public var isClassic: Bool { self == .classic }
    }

    public func effective(personalize: Bool, hasServices: Bool) -> Effective {
        let sfm = spinForMe && personalize
        return Effective(spinForMe: sfm, includeRewatches: sfm && includeRewatches, onlyMyServices: onlyMyServices && hasServices)
    }

    // MARK: Copy (shared with Android)

    public enum Copy {
        public static let title = "Spin options"
        public static let done = "Done"
        public static let entryLabel = "Spin options"
        public static let spinForMe = "Spin for me"
        public static let spinForMeSubtitle = "Lands on categories you like"
        public static let includeRewatches = "Include rewatches"
        public static let includeRewatchesSubtitle = "Adds your 4- and 5-star movies"
        public static let onlyMyServices = "Only my services"
        public static let onlyMyServicesSubtitle = "Only movies on the services you picked"
        public static let onlyMyServicesNoServices = "Pick your services in Settings › My services first"
        public static let personalizeOff = "Turn on Personalize for me in Settings to use Spin for me."
        public static let footer = "A classic spin stays the default and stays fair. These options are remembered until you turn them off."
        public static let hintClassic = "Tap to spin: the wheel picks at random."
        public static let hintSpinForMe = "Tap to spin: Spin for me leans toward your taste."
        public static let pickedForYou = "Picked for you"
        public static let rewatchPick = "Rewatch pick"
        public static func youRated(halfStars: Int) -> String {
            let whole = halfStars / 2
            return "You rated \(whole)\(halfStars % 2 == 1 ? "½" : "")★"
        }
        public static func emptyCategory(_ name: String, servicesOnly: Bool) -> String {
            servicesOnly ? "No movies on your services in \(name) yet. Spin again!" : "No movies in \(name) yet. Spin again!"
        }
    }
}

/// Pure spin decisions, so a classic spin is provably unchanged: with every switch
/// off these make exactly the random draws the 1.2 spin made, in the same order.
public enum SpinPlanner {
    /// A Spin for me pick, decided before the wheel turns; the wheel is aimed at its category.
    public struct Aim: Equatable, Sendable {
        public let movieId: String
        public let categoryIndex: Int
        public init(movieId: String, categoryIndex: Int) { self.movieId = movieId; self.categoryIndex = categoryIndex }
    }

    public enum Pick: Equatable {
        case movie(Movie, RouletteCategory, isJackpot: Bool, pickedForYou: Bool)
        case empty(notice: String)
    }

    /// Candidate filter for Only my services (streaming or free on My services), or nil when off.
    public static func filter(_ options: SpinOptions.Effective, services: MyServices) -> (@Sendable (Movie) -> Bool)? {
        guard options.onlyMyServices else { return nil }
        return { StreamingCatalog.isOnMyServices($0, services: services) }
    }

    /// The Spin for me pick from the shared model, after the services filter. Nil when the
    /// option is off or the model has nothing to offer (the spin is then classic).
    /// Draws one `UInt64` for the seed, only when Spin for me applies.
    public static func aim<G: RandomNumberGenerator>(
        options: SpinOptions.Effective, catalog: MovieCatalog, state: TasteState, services: MyServices,
        nowDay: Double, using rng: inout G
    ) -> Aim? {
        guard options.spinForMe else { return nil }
        let seed = Int(truncatingIfNeeded: rng.next() >> 33)
        var pool = catalog
        if let keep = filter(options, services: services) { pool.movies = catalog.movies.filter(keep) }
        var st = state
        st.rewatch = options.includeRewatches
        guard let pick = TasteModel.spinForMe(TasteInputs.catalog(pool), st, nowDay: nowDay, seed: seed),
              let movie = catalog.movie(withId: pick.movieId) else { return nil }
        let ids = ([pick.categoryId] + movie.categories).filter { !$0.isEmpty }
        guard let index = ids.lazy.compactMap({ id in catalog.categories.firstIndex { $0.id == id } }).first else { return nil }
        return Aim(movieId: movie.id, categoryIndex: index)
    }

    /// The spin's target rotation: aimed at the pick's category, or the classic uniform target.
    public static func target<G: RandomNumberGenerator>(
        geometry: WheelGeometry, from start: Double, turns: ClosedRange<Int>, aim: Aim?, using rng: inout G
    ) -> Double {
        if let aim, let t = geometry.targetRotation(landingOn: aim.categoryIndex, from: start,
                                                    fullTurns: Int.random(in: turns, using: &rng)) {
            return t
        }
        return geometry.randomTargetRotation(from: start, fullTurns: turns, using: &rng)
    }

    /// Tap to stop with Spin for me: a new target in the aimed category, at least
    /// `SpinStopPlan.minimumTravel` past the current angle (no random draw).
    public static func stopTarget(from current: Double, geometry: WheelGeometry, aim: Aim) -> Double? {
        geometry.targetRotation(landingOn: aim.categoryIndex, from: current + SpinStopPlan.minimumTravel - 360, fullTurns: 1)
    }

    /// The movie for a spin that landed on `landed` (after the rare-outcome roll).
    /// Jackpot still applies; with Only my services an off-service jackpot falls back to a normal pick.
    public static func pick<G: RandomNumberGenerator>(
        landed: RouletteCategory, catalog: MovieCatalog, history: [SpinResult], selector: MovieSelector,
        jackpot: Bool, aim: Aim?, options: SpinOptions.Effective, services: MyServices,
        listenerAverages: [String: Double], using rng: inout G
    ) -> Pick {
        let keep = filter(options, services: services)
        if jackpot, let j = RareOutcomeRoller.jackpotPick(in: catalog, landed: landed, listenerAverages: listenerAverages, using: &rng),
           keep?(j.movie) ?? true {
            return .movie(j.movie, j.category, isJackpot: true, pickedForYou: false)
        }
        if let aim, catalog.categories.indices.contains(aim.categoryIndex), catalog.categories[aim.categoryIndex].id == landed.id,
           let movie = catalog.movie(withId: aim.movieId) {
            return .movie(movie, landed, isJackpot: false, pickedForYou: true)
        }
        let picked: Movie?
        if let keep {
            picked = selector.selectMovie(from: landed, in: catalog, history: history, using: &rng, where: keep)
        } else {
            picked = selector.selectMovie(from: landed, in: catalog, history: history, using: &rng)
        }
        guard let movie = picked else { return .empty(notice: SpinOptions.Copy.emptyCategory(landed.name, servicesOnly: keep != nil)) }
        return .movie(movie, landed, isJackpot: false, pickedForYou: false)
    }
}

extension MovieSelector {
    /// `selectMovie` over the candidates that pass `keep` (filtered before weighting). Same single draw.
    public func selectMovie<G: RandomNumberGenerator>(
        from category: RouletteCategory, in catalog: MovieCatalog, history: [SpinResult],
        using rng: inout G, where keep: (Movie) -> Bool
    ) -> Movie? {
        let weighted = weightedCandidates(for: category, in: catalog, history: history).filter { keep($0.movie) }
        let unit = Double.random(in: 0..<1, using: &rng)
        guard let index = Self.pickIndex(weights: weighted.map(\.weight), unitValue: unit) else { return nil }
        return weighted[index].movie
    }
}
