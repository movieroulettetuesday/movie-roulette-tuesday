import Foundation

// MRT shared taste model v2: a line-for-line port of
// /workspace/mrt-shared/personalization/taste.py (spec TASTE-MODEL.md, version 2).
// Pure and deterministic; nothing here leaves the device. The shared case files
// (ranking, related, spin-for-me, episode, rows, reset, letterboxd, offers, why-line)
// are the gate: TasteModelCaseTests asserts every one of them.

// MARK: - Inputs (decoded from the shared fixture or the bundled movies.json; unknown keys ignored)

public struct TasteProvider: Codable, Hashable, Sendable {
    public var name: String
    public init(name: String) { self.name = name }
}

public struct TasteStreaming: Codable, Hashable, Sendable {
    public var updated: String?
    public var stream: [TasteProvider]
    public var free: [TasteProvider]
    public var rent: [TasteProvider]
    public var buy: [TasteProvider]

    public init(updated: String? = nil, stream: [TasteProvider] = [], free: [TasteProvider] = [],
                rent: [TasteProvider] = [], buy: [TasteProvider] = []) {
        self.updated = updated; self.stream = stream; self.free = free; self.rent = rent; self.buy = buy
    }

    enum CodingKeys: String, CodingKey { case updated, stream, free, rent, buy }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updated = (try? c.decodeIfPresent(String.self, forKey: .updated)) ?? nil
        stream = (try? c.decodeIfPresent([TasteProvider].self, forKey: .stream)) ?? []
        free = (try? c.decodeIfPresent([TasteProvider].self, forKey: .free)) ?? []
        rent = (try? c.decodeIfPresent([TasteProvider].self, forKey: .rent)) ?? []
        buy = (try? c.decodeIfPresent([TasteProvider].self, forKey: .buy)) ?? []
    }
}

/// One precomputed "films like X" link: a catalog film (`movieId`) or a TMDB film (`tmdbId`).
public struct TasteRelatedRef: Codable, Hashable, Sendable {
    public var movieId: String?
    public var tmdbId: Int?
}

public struct TasteMovie: Codable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var year: Int
    public var genre: String
    public var categories: [String]
    public var episodeIds: [String]
    public var isInfamous: Bool
    public var streaming: TasteStreaming?
    public var related: [TasteRelatedRef]
    /// Optional show numbering (catalog 1.2 update); only used to order episodes.
    public var season: Int?
    public var episode: Int?

    public init(id: String, title: String, year: Int, genre: String, categories: [String] = [],
                episodeIds: [String] = [], isInfamous: Bool = false, streaming: TasteStreaming? = nil,
                related: [TasteRelatedRef] = []) {
        self.id = id; self.title = title; self.year = year; self.genre = genre; self.categories = categories
        self.episodeIds = episodeIds; self.isInfamous = isInfamous; self.streaming = streaming; self.related = related
    }

    enum CodingKeys: String, CodingKey { case id, title, year, genre, categories, episodeIds, isInfamous, streaming, related, season, episode }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        year = try c.decode(Int.self, forKey: .year)
        genre = try c.decode(String.self, forKey: .genre)
        categories = (try? c.decodeIfPresent([String].self, forKey: .categories)) ?? []
        episodeIds = (try? c.decodeIfPresent([String].self, forKey: .episodeIds)) ?? []
        isInfamous = (try? c.decodeIfPresent(Bool.self, forKey: .isInfamous)) ?? false
        streaming = (try? c.decodeIfPresent(TasteStreaming.self, forKey: .streaming)) ?? nil
        related = (try? c.decodeIfPresent([TasteRelatedRef].self, forKey: .related)) ?? []
        season = (try? c.decodeIfPresent(Int.self, forKey: .season)) ?? nil
        episode = (try? c.decodeIfPresent(Int.self, forKey: .episode)) ?? nil
    }
}

public struct TasteOffCatalogMovie: Codable, Hashable, Sendable {
    public var tmdbId: Int
    public var title: String
    public var year: Int
    public var genre: String
}

public struct TasteCatalog: Codable, Sendable {
    /// Port decision (Dec 1): the show prior's episode order comes from the shared catalog, not the live feed.
    /// Newest first by season then episode when the catalog carries them (`season`/`episode` per movie),
    /// else by the Buzzsprout guid number (Buzzsprout ids increase with publish order).
    public static func catalogEpisodeOrder(_ movies: [TasteMovie]) -> [String] {
        struct Key { let id: String; let season: Int; let episode: Int; let guid: Int }
        var seen = Set<String>(), keys: [Key] = []
        for m in movies {
            for e in m.episodeIds where !seen.contains(e) {
                seen.insert(e)
                let guid = Int(e.split(separator: "-").last ?? "") ?? 0
                keys.append(Key(id: e, season: m.season ?? -1, episode: m.episode ?? -1, guid: guid))
            }
        }
        return keys.sorted {
            if $0.season != $1.season { return $0.season > $1.season }
            if $0.episode != $1.episode { return $0.episode > $1.episode }
            if $0.guid != $1.guid { return $0.guid > $1.guid }
            return $0.id < $1.id
        }.map(\.id)
    }

    /// The bundled or cached movies.json, with the episode order derived from it.
    public static func fromCatalogJSON(_ data: Data) throws -> TasteCatalog {
        var c = try JSONDecoder().decode(TasteCatalog.self, from: data)
        if c.episodeOrder.isEmpty { c.episodeOrder = catalogEpisodeOrder(c.movies) }
        return c
    }

    public var movies: [TasteMovie]
    /// Episode guids, newest first (the feed order). Drives the show prior.
    public var episodeOrder: [String]
    public var offCatalog: [String: TasteOffCatalogMovie]

    public init(movies: [TasteMovie], episodeOrder: [String] = [], offCatalog: [String: TasteOffCatalogMovie] = [:]) {
        self.movies = movies; self.episodeOrder = episodeOrder; self.offCatalog = offCatalog
    }

    enum CodingKeys: String, CodingKey { case movies, episodeOrder, offCatalog }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        movies = try c.decode([TasteMovie].self, forKey: .movies)
        episodeOrder = (try? c.decodeIfPresent([String].self, forKey: .episodeOrder)) ?? []
        offCatalog = (try? c.decodeIfPresent([String: TasteOffCatalogMovie].self, forKey: .offCatalog)) ?? [:]
    }
}

public struct TasteEntry: Codable, Equatable, Sendable {
    public var halfStars: Int?
    /// "watched" or "wantToWatch" (WatchStatus raw values).
    public var status: String?
    public var notInterested: Bool?

    public init(halfStars: Int? = nil, status: String? = nil, notInterested: Bool? = nil) {
        self.halfStars = halfStars; self.status = status; self.notInterested = notInterested
    }
    public var isEmpty: Bool { halfStars == nil && status == nil && notInterested == nil }
    /// Python truthiness of `e.get("halfStars")`.
    var rated: Bool { (halfStars ?? 0) != 0 }
}

public struct TasteSpin: Codable, Equatable, Sendable {
    public var movieId: String
    /// Day number (days since an epoch the caller picks; only differences matter).
    public var day: Double?
    public init(movieId: String, day: Double? = nil) { self.movieId = movieId; self.day = day }
}

public struct TasteState: Codable, Equatable, Sendable {
    public var personal: [String: TasteEntry]?
    public var keptSpins: [TasteSpin]?
    public var lovedMovies: [String]?
    public var recentSpins: [TasteSpin]?
    public var services: [String]?
    public var personalize: Bool?
    public var rewatch: Bool?
    public var onboarded: Bool?
    public var onboardingDismissed: Bool?
    public var existingUser: Bool?
    public var remindersOn: Bool?
    public var lastReminderDay: Double?

    public init(personal: [String: TasteEntry]? = nil, keptSpins: [TasteSpin]? = nil, lovedMovies: [String]? = nil,
                recentSpins: [TasteSpin]? = nil, services: [String]? = nil, personalize: Bool? = nil,
                rewatch: Bool? = nil, onboarded: Bool? = nil, onboardingDismissed: Bool? = nil,
                existingUser: Bool? = nil, remindersOn: Bool? = nil, lastReminderDay: Double? = nil) {
        self.personal = personal; self.keptSpins = keptSpins; self.lovedMovies = lovedMovies
        self.recentSpins = recentSpins; self.services = services; self.personalize = personalize
        self.rewatch = rewatch; self.onboarded = onboarded; self.onboardingDismissed = onboardingDismissed
        self.existingUser = existingUser; self.remindersOn = remindersOn; self.lastReminderDay = lastReminderDay
    }
}

// MARK: - Outputs

public struct TasteReason: Codable, Hashable, Sendable {
    public var kind: String
    public var provider: String?
    public var episodeId: String?
    public var movieId: String?
    public var categoryId: String?
    public var genre: String?
    public var decade: Int?

    public init(kind: String, provider: String? = nil, episodeId: String? = nil, movieId: String? = nil,
                categoryId: String? = nil, genre: String? = nil, decade: Int? = nil) {
        self.kind = kind; self.provider = provider; self.episodeId = episodeId; self.movieId = movieId
        self.categoryId = categoryId; self.genre = genre; self.decade = decade
    }
}

public struct TasteRanked: Codable, Hashable, Sendable {
    public var movieId: String
    public var score: Double
    public var reasons: [TasteReason]
}

public struct TasteRelatedItem: Codable, Hashable, Sendable {
    public var movieId: String?
    public var tmdbId: Int?
    public var title: String?
    public var year: Int?
    public var score: Double
    public var reasons: [TasteReason]
}

public struct TasteRelatedResult: Codable, Hashable, Sendable {
    public var items: [TasteRelatedItem]
    public var showRow: Bool
}

public struct TasteSpinForMe: Codable, Hashable, Sendable {
    public var movieId: String
    public var categoryId: String
    public var poolSize: Int
}

public struct TasteEpisodeRank: Codable, Hashable, Sendable {
    public var episodeId: String
    public var score: Double
    public var reasons: [TasteReason]
}

public struct TasteRow: Codable, Hashable, Sendable {
    public var row: String
    public var movieId: String?
    public var count: Int?
}

public struct TasteUpcoming: Codable, Hashable, Sendable {
    public var movieId: String
    public var episodeDay: Double
}

public struct TasteReminder: Codable, Hashable, Sendable {
    public var movieId: String
    public var episodeDay: Double
    public var because: String
}

public struct LetterboxdRow: Codable, Hashable, Sendable {
    public var Name: String
    public var Year: String
    public var Rating: String?
    public init(Name: String, Year: String, Rating: String? = nil) { self.Name = Name; self.Year = Year; self.Rating = Rating }
}

public struct LetterboxdFiles: Codable, Hashable, Sendable {
    public var ratings: [LetterboxdRow]?
    public var watched: [LetterboxdRow]?
    public var watchlist: [LetterboxdRow]?
    public init(ratings: [LetterboxdRow]? = nil, watched: [LetterboxdRow]? = nil, watchlist: [LetterboxdRow]? = nil) {
        self.ratings = ratings; self.watched = watched; self.watchlist = watchlist
    }
}

public struct LetterboxdImportResult: Codable, Equatable, Sendable {
    public struct Added: Codable, Equatable, Sendable { public var halfStars = 0, watched = 0, wantToWatch = 0 }
    public struct Unmatched: Codable, Equatable, Sendable { public var file: String; public var Name: String; public var Year: Int }
    public struct Skipped: Codable, Equatable, Sendable {
        public var file: String; public var Name: String; public var Year: Int; public var movieId: String; public var reason: String
    }
    public var personal: [String: TasteEntry]
    public var added: Added
    public var unmatched: [Unmatched]
    public var skipped: [Skipped]
}

public struct TasteOfferRow: Codable, Hashable, Sendable {
    /// included | free | stream | rent | buy
    public var type: String
    public var provider: String
    /// yourService | freeWithAds | rentOrBuy | nil (stream rows, or undated data)
    public var badge: String?
    public var offerUrl: String?

    enum CodingKeys: String, CodingKey { case type, provider, badge, offerUrl }
    public init(type: String, provider: String, badge: String?, offerUrl: String? = nil) {
        self.type = type; self.provider = provider; self.badge = badge; self.offerUrl = offerUrl
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type); try c.encode(provider, forKey: .provider)
        try c.encode(badge, forKey: .badge)   // explicit null, as in the reference
        try c.encodeIfPresent(offerUrl, forKey: .offerUrl)
    }
}

public struct TasteOffers: Codable, Hashable, Sendable {
    public var asOf: String?
    public var showAsOf: Bool
    public var badgesHidden: Bool
    public var rows: [TasteOfferRow]

    enum CodingKeys: String, CodingKey { case asOf, showAsOf, badgesHidden, rows }
    public init(asOf: String?, showAsOf: Bool, badgesHidden: Bool, rows: [TasteOfferRow]) {
        self.asOf = asOf; self.showAsOf = showAsOf; self.badgesHidden = badgesHidden; self.rows = rows
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(asOf, forKey: .asOf); try c.encode(showAsOf, forKey: .showAsOf)
        try c.encode(badgesHidden, forKey: .badgesHidden); try c.encode(rows, forKey: .rows)
    }
}

public struct WhyContext: Codable, Hashable, Sendable {
    public struct Film: Codable, Hashable, Sendable { public var title: String; public var year: Int }
    public var movie: Film
    public var anchor: Film?
    public var catalogTitles: [String]
    public var providers: [String]
}

public struct WhyCheck: Codable, Hashable, Sendable {
    public var ok: Bool
    public var rule: String?
    enum CodingKeys: String, CodingKey { case ok, rule }
    public init(ok: Bool, rule: String?) { self.ok = ok; self.rule = rule }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ok, forKey: .ok); try c.encode(rule, forKey: .rule)
    }
}

// MARK: - The model

public enum TasteModel {
    public static let specVersion = 2

    // v1 constants (unchanged)
    public static let halfLifeDays = 90.0
    public static let smoothingK = 1.0
    public static let coldStartSignals = 3.0
    public static let wTaste = 1.5, wAvail = 0.30, wWatchlist = 0.50, wRecent = -0.50, wPrior = 0.15
    public static let recentSpinWindow = 10
    public static let rewatchMinHalfStars = 8
    // v2 constants
    public static let relatedLimit = 6
    public static let relatedMinRow = 3
    public static let wRel = 0.6, wRelTaste = 0.4
    public static let tmdbBoost = 0.5
    public static let spinForMePool = 12
    public static let episodeLimit = 5
    public static let reminderMinGapDays = 7.0
    public static let reminderLeadDays: ClosedRange<Double> = 1...4
    public static let staleAfterDays = 30
    public static let whyMaxChars = 140

    /// Matthew's decisions #4, #5, #6 (Dec 1, 2026: "Go with defaults").
    public struct Decisions: Codable, Equatable, Sendable {
        public var onboardingExistingUsers: String
        public var rewatchDefault: Bool
        public var includeOffCatalog: Bool
        public static let shipped = Decisions(onboardingExistingUsers: "card", rewatchDefault: false, includeOffCatalog: false)
    }

    // MARK: helpers

    /// Python `round(x, 6)`: correctly rounded on the exact binary value, ties to even.
    static func round6(_ x: Double) -> Double {
        let r = Double(String(format: "%.6f", x)) ?? x
        return r == 0 ? 0 : r
    }

    public static func fnv1a(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return h
    }

    /// Python's code-point string order.
    static func pyLess(_ a: String, _ b: String) -> Bool {
        a.unicodeScalars.lexicographicallyPrecedes(b.unicodeScalars)
    }

    static func ratingSignal(_ halfStars: Int) -> Double { (Double(halfStars) - 6) / 4.0 }
    static func implicitWeight(_ ageDays: Double) -> Double { pow(0.5, max(ageDays, 0) / halfLifeDays) }
    static func decadeKey(_ year: Int) -> String { "decade:\(floorDecade(year))" }
    static func floorDecade(_ year: Int) -> Int { Int((Double(year) / 10).rounded(.down)) * 10 }
    static func pyStrip(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func features(_ m: TasteMovie) -> Set<String> {
        var f = Set(m.categories.map { "cat:\($0)" })
        f.insert("genre:\(pyStrip(m.genre).lowercased())")
        f.insert(decadeKey(m.year))
        if m.isInfamous { f.insert("infamous") }
        return f
    }

    static func features(_ o: TasteOffCatalogMovie) -> Set<String> {
        ["genre:\(pyStrip(o.genre).lowercased())", decadeKey(o.year)]
    }

    static let brandSuffixes = [" standard with ads", " free with ads", " with ads", " premium", " essential"]
    public static func brandKey(_ name: String) -> String {
        let k = pyStrip(name).lowercased()
        for s in brandSuffixes where k.hasSuffix(s) { return String(k.dropLast(s.count)) }
        return k
    }

    static func availability(_ m: TasteMovie, _ services: [String]) -> (Double, TasteReason?) {
        let stream = m.streaming?.stream.map(\.name) ?? []
        let free = m.streaming?.free.map(\.name) ?? []
        let owned = Set(services.map(brandKey)), streamBrands = Set(stream.map(brandKey))
        var hit = stream.first { owned.contains(brandKey($0)) }
        if hit == nil { hit = free.first { owned.contains(brandKey($0)) && !streamBrands.contains(brandKey($0)) } }
        if let hit { return (1.0, TasteReason(kind: "onYourServices", provider: hit)) }
        if let f = free.first { return (0.25, TasteReason(kind: "freeOn", provider: f)) }
        return (0.0, nil)
    }

    // MARK: shared context (taste.py `Model`)

    struct Context {
        let catalog: TasteCatalog
        let state: TasteState
        let now: Double
        let decisions: Decisions
        let byId: [String: TasteMovie]
        let episodeRank: [String: Int]
        let personalize: Bool
        let personal: [String: TasteEntry]
        let sigKeys: [String]
        let sig: [String: Double]
        let tv: [String: Double]
        let alpha: Double
        let services: [String]
        let recent: [String]
        let loved: [String]
        let rewatch: Bool

        init(_ catalog: TasteCatalog, _ state: TasteState, _ now: Double, _ decisions: Decisions) {
            self.catalog = catalog; self.state = state; self.now = now; self.decisions = decisions
            var byId: [String: TasteMovie] = [:]
            for m in catalog.movies where byId[m.id] == nil { byId[m.id] = m }
            self.byId = byId
            var er: [String: Int] = [:]
            for (i, e) in catalog.episodeOrder.enumerated() { er[e] = i }
            episodeRank = er
            personalize = state.personalize ?? true
            personal = state.personal ?? [:]
            // signals(): ordered like the reference (personal, kept spins, loved)
            var keys: [String] = [], s: [String: Double] = [:]
            func add(_ k: String, _ v: Double) { if s[k] == nil { keys.append(k) }; s[k, default: 0] += v }
            if personalize {
                for mid in personal.keys.sorted() {
                    let e = personal[mid]!
                    var v = 0.0
                    if e.rated { v += TasteModel.ratingSignal(e.halfStars!) } else if e.status == "watched" { v += 0.2 }
                    if e.status == "wantToWatch" { v += 0.6 }
                    if e.notInterested == true { v -= 1.0 }
                    if v != 0 { add(mid, v) }
                }
                for spin in state.keptSpins ?? [] {
                    add(spin.movieId, 0.15 * TasteModel.implicitWeight(now - (spin.day ?? now)))
                }
                for mid in state.lovedMovies ?? [] { add(mid, 1.0) }
            }
            sigKeys = keys; sig = s
            // taste_vector()
            var t: [String: Double] = [:], total = 0.0
            for k in keys {
                let v = s[k]!
                let feats: Set<String> = k.hasPrefix("seed:") ? ["cat:\(k.dropFirst(5))"] : (byId[k].map(TasteModel.features) ?? [])
                if feats.isEmpty { continue }
                total += abs(v)
                for f in feats { t[f, default: 0] += v }
            }
            tv = t.mapValues { $0 / (total + TasteModel.smoothingK) }
            let nExplicit = Double(keys.filter { !$0.hasPrefix("seed:") }.count)
            alpha = min(1.0, nExplicit / TasteModel.coldStartSignals)
            services = state.services ?? []
            recent = Array((state.recentSpins ?? []).map(\.movieId).suffix(TasteModel.recentSpinWindow))
            loved = state.lovedMovies ?? []
            rewatch = state.rewatch ?? decisions.rewatchDefault
        }

        func entry(_ id: String) -> TasteEntry { personal[id] ?? TasteEntry() }

        func excluded(_ m: TasteMovie) -> Bool {
            let e = entry(m.id)
            if e.notInterested == true || loved.contains(m.id) { return true }
            let watched = e.status == "watched" || e.rated
            return watched && !(rewatch && (e.halfStars ?? 0) >= TasteModel.rewatchMinHalfStars)
        }

        func taste(_ fs: Set<String>) -> Double {
            var sum = 0.0
            for f in fs.sorted() { sum += tv[f] ?? 0 }
            return sum / Double(fs.count).squareRoot()
        }

        func showPrior(_ m: TasteMovie) -> Double {
            let ranks = m.episodeIds.compactMap { episodeRank[$0] }
            guard let r = ranks.min() else { return 0 }
            return max(0.0, 1.0 - Double(r) / 52.0)
        }

        func score(_ m: TasteMovie, withRecent: Bool = true) -> Double {
            let e = entry(m.id)
            let avail = TasteModel.availability(m, services).0
            let prior = showPrior(m)
            let onList = personalize && e.status == "wantToWatch"
            var x = alpha * TasteModel.wTaste * taste(TasteModel.features(m))
            x += TasteModel.wAvail * avail
            x += onList ? TasteModel.wWatchlist : 0.0
            x += (withRecent && recent.contains(m.id)) ? TasteModel.wRecent : 0.0
            x += TasteModel.wPrior * prior * (1.0 - 0.75 * alpha)
            return TasteModel.round6(x)
        }

        func reasons(_ m: TasteMovie, _ availReason: TasteReason?) -> [TasteReason] {
            var r: [TasteReason] = []
            if personalize && entry(m.id).status == "wantToWatch" { r.append(TasteReason(kind: "onWatchlist")) }
            let fm = TasteModel.features(m)
            var best: (score: Double, title: String, id: String)?
            for mid in sigKeys {
                let v = sig[mid]!
                if mid.hasPrefix("seed:") || mid == m.id || v <= 0 { continue }
                guard let other = byId[mid] else { continue }
                if !entry(mid).rated && !loved.contains(mid) { continue }
                let overlap = fm.intersection(TasteModel.features(other)).count
                if overlap < 2 { continue }
                let k = Double(overlap) * v
                if best == nil || k > best!.score || (k == best!.score && TasteModel.pyLess(other.title, best!.title)) {
                    best = (k, other.title, mid)
                }
            }
            if let best { r.append(TasteReason(kind: "becauseYouLiked", movieId: best.id)) }
            if let availReason { r.append(availReason) }
            if let e = m.episodeIds.first { r.append(TasteReason(kind: "fromEpisode", episodeId: e)) }
            return Array(r.prefix(3))
        }

        func ranked(_ seed: Int) -> [(score: Double, hash: UInt64, movie: TasteMovie)] {
            var out: [(score: Double, hash: UInt64, movie: TasteMovie)] = []
            for m in catalog.movies where !excluded(m) {
                out.append((score(m), TasteModel.fnv1a("\(seed):\(m.id)"), m))
            }
            out.sort { $0.score != $1.score ? $0.score > $1.score : $0.hash < $1.hash }
            return out
        }
    }

    // MARK: For you

    public static func rank(_ catalog: TasteCatalog, _ state: TasteState, nowDay: Double, seed: Int = 0,
                            limit: Int = 10, decisions: Decisions = .shipped) -> [TasteRanked] {
        let md = Context(catalog, state, nowDay, decisions)
        return md.ranked(seed).prefix(limit).map {
            TasteRanked(movieId: $0.movie.id, score: $0.score,
                        reasons: md.reasons($0.movie, availability($0.movie, md.services).1))
        }
    }

    // MARK: Gap 1, films like X

    static func likeReason(_ fc: Set<String>, _ x: TasteMovie) -> TasteReason {
        if let c = x.categories.first(where: { fc.contains("cat:\($0)") }) { return TasteReason(kind: "sameCategory", categoryId: c) }
        if fc.contains("genre:\(pyStrip(x.genre).lowercased())") { return TasteReason(kind: "sameGenre", genre: pyStrip(x.genre)) }
        if fc.contains(decadeKey(x.year)) { return TasteReason(kind: "sameDecade", decade: floorDecade(x.year)) }
        return TasteReason(kind: "recommendedWith", movieId: x.id)
    }

    public static func related(_ catalog: TasteCatalog, _ state: TasteState, movieId: String, nowDay: Double,
                               seed: Int = 0, limit: Int = relatedLimit, decisions: Decisions = .shipped) -> TasteRelatedResult {
        let md = Context(catalog, state, nowDay, decisions)
        guard let x = md.byId[movieId] else { return TasteRelatedResult(items: [], showRow: false) }
        let fx = features(x)
        let tmdbIds = Set(x.related.compactMap(\.movieId))
        var out: [(score: Double, hash: UInt64, item: TasteRelatedItem)] = []
        for c in md.catalog.movies {
            if c.id == movieId || md.excluded(c) { continue }
            let fc = features(c)
            let rel = Double(fx.intersection(fc).count) / (Double(fx.count * fc.count)).squareRoot()
                + (tmdbIds.contains(c.id) ? tmdbBoost : 0.0)
            if rel <= 0 { continue }
            let s = md.personalize ? round6(wRel * rel + wRelTaste * md.score(c)) : round6(rel)
            var rs = [likeReason(fc, x)]
            if let a = availability(c, md.services).1 { rs.append(a) }
            if let e = c.episodeIds.first { rs.append(TasteReason(kind: "fromEpisode", episodeId: e)) }
            out.append((s, fnv1a("\(seed):\(c.id)"),
                        TasteRelatedItem(movieId: c.id, score: s, reasons: Array(rs.prefix(3)))))
        }
        if decisions.includeOffCatalog {
            for r in x.related {
                guard let tid = r.tmdbId, let o = md.catalog.offCatalog["tmdb:\(tid)"] else { continue }
                let fo = features(o)
                let rel = Double(fx.intersection(fo).count) / (Double(fx.count * fo.count)).squareRoot() + tmdbBoost
                let s = md.personalize ? round6(wRel * rel + wRelTaste * round6(md.alpha * wTaste * md.taste(fo))) : round6(rel)
                out.append((s, fnv1a("\(seed):tmdb:\(o.tmdbId)"),
                            TasteRelatedItem(tmdbId: o.tmdbId, title: o.title, year: o.year, score: s,
                                             reasons: [TasteReason(kind: "notOnShowYet")])))
            }
        }
        out.sort { $0.score != $1.score ? $0.score > $1.score : $0.hash < $1.hash }
        let items = out.prefix(limit).map(\.item)
        return TasteRelatedResult(items: Array(items), showRow: items.count >= relatedMinRow)
    }

    // MARK: Gap 2, Spin for me (ships in 1.3; ported now so both platforms share one gate)

    public static func spinForMe(_ catalog: TasteCatalog, _ state: TasteState, nowDay: Double, seed: Int,
                                 decisions: Decisions = .shipped) -> TasteSpinForMe? {
        let md = Context(catalog, state, nowDay, decisions)
        guard md.personalize else { return nil }
        let pool = md.ranked(seed).map(\.movie).filter { !md.recent.contains($0.id) }.prefix(spinForMePool)
        guard !pool.isEmpty else { return nil }
        let weights = Array((1...pool.count).reversed())
        var r = fnv1a("spinForMe:\(seed)") % UInt64(weights.reduce(0, +))
        for (m, w) in zip(pool, weights) {
            if r < UInt64(w) {
                return TasteSpinForMe(movieId: m.id, categoryId: m.categories.first ?? "", poolSize: pool.count)
            }
            r -= UInt64(w)
        }
        return nil
    }

    // MARK: Gap 3, episode ranking

    public static func rankEpisodes(_ catalog: TasteCatalog, _ state: TasteState, nowDay: Double,
                                    limit: Int = episodeLimit, decisions: Decisions = .shipped) -> [TasteEpisodeRank] {
        let md = Context(catalog, state, nowDay, decisions)
        var order: [String] = [], best: [String: (score: Double, id: String)] = [:]
        for m in md.catalog.movies {
            if md.entry(m.id).notInterested == true { continue }
            let s = md.score(m, withRecent: false)
            for e in m.episodeIds {
                if let cur = best[e] {
                    if s > cur.score || (s == cur.score && pyLess(m.title, md.byId[cur.id]!.title)) { best[e] = (s, m.id) }
                } else {
                    order.append(e); best[e] = (s, m.id)
                }
            }
        }
        let sorted = order.enumerated().sorted { a, b in
            let x = best[a.element]!, y = best[b.element]!
            if x.score != y.score { return x.score > y.score }
            let rx = md.episodeRank[a.element] ?? 1_000_000, ry = md.episodeRank[b.element] ?? 1_000_000
            if rx != ry { return rx < ry }
            return a.offset < b.offset
        }
        return sorted.prefix(limit).map {
            let b = best[$0.element]!
            return TasteEpisodeRank(episodeId: $0.element, score: b.score, reasons: [TasteReason(kind: "weCovered", movieId: b.id)])
        }
    }

    // MARK: Gap 4, Movies-tab rows and the watch-before reminder (reminder ships in 1.3)

    public static func rows(_ catalog: TasteCatalog, _ state: TasteState, nowDay: Double, seed: Int = 0,
                            decisions: Decisions = .shipped) -> [TasteRow] {
        let md = Context(catalog, state, nowDay, decisions)
        var out: [TasteRow] = []
        if !(state.onboarded ?? false) && !(state.onboardingDismissed ?? false) {
            let mode = (state.existingUser ?? false) ? decisions.onboardingExistingUsers : "sheet"
            if mode == "card" { out.append(TasteRow(row: "onboardingCard")) }
            else if mode == "sheet" { out.append(TasteRow(row: "onboardingSheet")) }
        }
        out.append(TasteRow(row: "forYou"))
        if let a = becauseYouLikedAnchor(md),
           related(catalog, state, movieId: a, nowDay: nowDay, seed: seed, decisions: decisions).showRow {
            out.append(TasteRow(row: "becauseYouLiked", movieId: a))
        }
        if md.personalize {
            let wl = md.catalog.movies.filter { md.entry($0.id).status == "wantToWatch" && availability($0, md.services).0 == 1.0 }
            if !wl.isEmpty { out.append(TasteRow(row: "watchlistOnServices", count: wl.count)) }
        }
        out.append(TasteRow(row: "allMovies"))
        return out
    }

    /// The "Because you liked X" anchor: highest positive signal among films rated 4+ stars or loved (tie: title).
    static func becauseYouLikedAnchor(_ md: Context) -> String? {
        guard md.personalize else { return nil }
        let cands = md.sigKeys.compactMap { mid -> (Double, String, String)? in
            guard let m = md.byId[mid], let v = md.sig[mid], v > 0,
                  (md.entry(mid).halfStars ?? 0) >= rewatchMinHalfStars || md.loved.contains(mid) else { return nil }
            return (v, m.title, mid)
        }
        return cands.min { $0.0 != $1.0 ? $0.0 > $1.0 : pyLess($0.1, $1.1) }?.2
    }

    public static func becauseYouLikedAnchor(_ catalog: TasteCatalog, _ state: TasteState, nowDay: Double,
                                             decisions: Decisions = .shipped) -> String? {
        becauseYouLikedAnchor(Context(catalog, state, nowDay, decisions))
    }

    public static func reminder(_ catalog: TasteCatalog, _ state: TasteState, nowDay: Double, upcoming: [TasteUpcoming],
                                seed: Int = 0, decisions: Decisions = .shipped) -> TasteReminder? {
        let md = Context(catalog, state, nowDay, decisions)
        if !(state.remindersOn ?? true) || !md.personalize { return nil }
        if let last = state.lastReminderDay, nowDay - last < reminderMinGapDays { return nil }
        let top = md.ranked(seed).prefix(spinForMePool).map(\.movie.id)
        var best: (key: (Double, Int, Int), value: TasteReminder)?
        for u in upcoming {
            guard let m = md.byId[u.movieId] else { continue }
            let e = md.entry(u.movieId)
            if e.notInterested == true || e.status == "watched" || e.rated { continue }
            let lead = u.episodeDay - nowDay
            if !reminderLeadDays.contains(lead) { continue }
            let onList = e.status == "wantToWatch"
            let topIndex = top.firstIndex(of: m.id)
            if !onList && topIndex == nil { continue }
            let key = (u.episodeDay, onList ? 0 : 1, topIndex ?? 99)
            if best == nil || key < best!.key {
                best = (key, TasteReminder(movieId: m.id, episodeDay: u.episodeDay, because: onList ? "onWatchlist" : "forYou"))
            }
        }
        return best?.value
    }

    // MARK: Gap 5, reset

    /// Clears what only exists to tune taste. Ratings, watched, watchlist, services and spin history stay.
    public static func resetTaste(_ state: TasteState) -> TasteState {
        var out = state
        out.lovedMovies = nil; out.keptSpins = nil
        if let p = state.personal {
            var personal: [String: TasteEntry] = [:]
            for (mid, e) in p {
                var e2 = e; e2.notInterested = nil
                if !e2.isEmpty { personal[mid] = e2 }
            }
            out.personal = personal
        }
        return out
    }

    // MARK: Gap 6, Letterboxd import

    public static func normTitle(_ title: String) -> String {
        var t = title.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{201C}", with: "\"").replacingOccurrences(of: "\u{201D}", with: "\"")
        t = t.decomposedStringWithCompatibilityMapping
        var scalars = String.UnicodeScalarView()
        for u in t.unicodeScalars where u.properties.canonicalCombiningClass.rawValue == 0 { scalars.append(u) }
        t = String(scalars).lowercased()
        t = t.replacingOccurrences(of: "&", with: " and ")
        t = t.replacingOccurrences(of: "'", with: "")
        t = t.replacingOccurrences(of: "[^a-z0-9 ]+", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        t = pyStrip(t)
        if t.hasPrefix("the ") { t = String(t.dropFirst(4)) }
        return t
    }

    public static func matchMovie(_ catalog: TasteCatalog, name: String, year: Int) -> String? {
        let key = normTitle(name)
        let same = catalog.movies.filter { normTitle($0.title) == key }
        let exact = same.filter { $0.year == year }
        if exact.count == 1 { return exact[0].id }
        let near = same.filter { abs($0.year - year) == 1 }
        return exact.isEmpty && near.count == 1 ? near[0].id : nil
    }

    /// Existing in-app data always wins; the import only fills gaps. Not for me counts as in-app data.
    public static func letterboxdImport(_ catalog: TasteCatalog, _ state: TasteState, files: LetterboxdFiles) -> LetterboxdImportResult {
        var personal = state.personal ?? [:]
        var added = LetterboxdImportResult.Added()
        var unmatched: [LetterboxdImportResult.Unmatched] = [], skipped: [LetterboxdImportResult.Skipped] = []
        func year(_ r: LetterboxdRow) -> Int { Int(pyStrip(r.Year)) ?? 0 }
        func resolve(_ file: String, _ row: LetterboxdRow) -> String? {
            guard let mid = matchMovie(catalog, name: row.Name, year: year(row)) else {
                unmatched.append(.init(file: file, Name: row.Name, Year: year(row))); return nil
            }
            if personal[mid]?.notInterested == true {
                skipped.append(.init(file: file, Name: row.Name, Year: year(row), movieId: mid, reason: "notForMe")); return nil
            }
            return mid
        }
        for row in files.ratings ?? [] {
            guard let mid = resolve("ratings", row) else { continue }
            var e = personal[mid] ?? TasteEntry()
            if !e.rated {
                let hs = ((Double(pyStrip(row.Rating ?? "")) ?? 0) * 2).rounded(.toNearestOrEven)
                e.halfStars = max(1, min(10, Int(hs))); added.halfStars += 1
            }
            if e.status != "watched" { e.status = "watched"; added.watched += 1 }
            personal[mid] = e
        }
        for row in files.watched ?? [] {
            guard let mid = resolve("watched", row) else { continue }
            var e = personal[mid] ?? TasteEntry()
            if e.status != "watched" { e.status = "watched"; added.watched += 1 }
            personal[mid] = e
        }
        for row in files.watchlist ?? [] {
            guard let mid = resolve("watchlist", row) else { continue }
            var e = personal[mid] ?? TasteEntry()
            if e.status == nil && !e.rated { e.status = "wantToWatch"; added.wantToWatch += 1 }
            personal[mid] = e
        }
        return LetterboxdImportResult(personal: personal.filter { !$0.value.isEmpty }, added: added,
                                      unmatched: unmatched, skipped: skipped)
    }

    // MARK: Gap 7, Where to Watch rows and badges (no prices)

    static func isoDay(_ s: String) -> Int? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var c = DateComponents(); c.year = p[0]; c.month = p[1]; c.day = p[2]
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        guard let d = cal.date(from: c) else { return nil }
        return Int((d.timeIntervalSince1970 / 86_400).rounded())
    }

    public static func offers(_ movie: TasteMovie, services: [String], today: String, offerLinks: [String: String]) -> TasteOffers {
        let st = movie.streaming ?? TasteStreaming()
        let updated = (st.updated?.isEmpty == false) ? st.updated : nil
        var rows: [(String, String)] = [], seen = Set<String>()
        func add(_ type: String, _ name: String) {
            let k = "\(type == "buy" ? "rent" : type)|\(brandKey(name))"
            if seen.contains(k) { return }
            seen.insert(k); rows.append((type, name))
        }
        let svc = Set(services.map(brandKey))
        for p in st.stream where svc.contains(brandKey(p.name)) { add("included", p.name) }
        for p in st.free where svc.contains(brandKey(p.name)) { add("included", p.name) }
        for p in st.free where !svc.contains(brandKey(p.name)) { add("free", p.name) }
        for p in st.stream where !svc.contains(brandKey(p.name)) { add("stream", p.name) }
        for p in st.rent { add("rent", p.name) }
        for p in st.buy { add("buy", p.name) }
        let badge: [String: String?] = ["included": "yourService", "free": "freeWithAds", "stream": nil, "rent": "rentOrBuy", "buy": "rentOrBuy"]
        let out = rows.map { type, name in
            TasteOfferRow(type: type, provider: name, badge: updated != nil ? (badge[type] ?? nil) : nil,
                          offerUrl: type == "stream" ? offerLinks[brandKey(name)] : nil)
        }
        var stale = false
        if let u = updated, let a = isoDay(u), let b = isoDay(today) { stale = b - a > staleAfterDays }
        return TasteOffers(asOf: updated, showAsOf: stale, badgesHidden: updated == nil, rows: out)
    }

    // MARK: Gap 8, optional on-device "why" sentence validator

    static let whyExtraBanned = [#"\$"#, #"\bprices?\b"#, #"\bcosts?\b"#, #"\brent(al|ing)?\b"#, #"\bbuy\b"#,
                                 #"\bsubscri(be|ption)\b"#, #"\btrial\b"#, #"\bdeals?\b"#, #"\boffers?\b"#,
                                 #"https?://"#, #"\bwww\."#, #"\bsign ?up\b"#]

    static func search(_ pattern: String, _ text: String, caseInsensitive: Bool = false) -> Bool {
        guard let re = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []) else { return false }
        return re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func findAll(_ pattern: String, _ text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }

    /// The first failing rule wins, in the reference order.
    public static func validateWhy(_ text: String, ctx: WhyContext, bannedPatterns: [String]) -> WhyCheck {
        let t = pyStrip(text)
        if t.isEmpty || t.unicodeScalars.count > whyMaxChars { return WhyCheck(ok: false, rule: "length") }
        if search(#"[.!?]\s+\S"#, t) { return WhyCheck(ok: false, rule: "oneSentence") }
        if t.unicodeScalars.contains(where: { $0.value > 0xFFFF || (0x2600...0x27BF).contains($0.value) }) {
            return WhyCheck(ok: false, rule: "emoji")
        }
        if search(#"\b[A-Z]{4,}\b"#, t) { return WhyCheck(ok: false, rule: "allCaps") }
        let low = t.lowercased()
        for p in bannedPatterns where search(p, low, caseInsensitive: true) { return WhyCheck(ok: false, rule: "bannedPhrase") }
        for p in whyExtraBanned where search(p, low) { return WhyCheck(ok: false, rule: "money") }
        for prov in ctx.providers where search(#"\b"# + NSRegularExpression.escapedPattern(for: prov.lowercased()) + #"\b"#, low) {
            return WhyCheck(ok: false, rule: "provider")
        }
        var allowed: Set<String> = [ctx.movie.title.lowercased()]
        if let a = ctx.anchor { allowed.insert(a.title.lowercased()) }
        for title in ctx.catalogTitles {
            let tl = title.lowercased()
            if allowed.contains(tl) || tl.unicodeScalars.count < 5 { continue }
            if search("(?<![a-z0-9])" + NSRegularExpression.escapedPattern(for: tl) + "(?![a-z0-9])", low) {
                return WhyCheck(ok: false, rule: "otherTitle")
            }
        }
        var years = [ctx.movie.year]
        if let a = ctx.anchor { years.append(a.year) }
        var okNums = Set<String>()
        for y in years { okNums.insert("\(y)"); okNums.insert("\(floorDecade(y))s"); okNums.insert("\((y / 10) % 10)0s") }
        for n in findAll(#"\d+s?"#, low) where !okNums.contains(n) { return WhyCheck(ok: false, rule: "number") }
        return WhyCheck(ok: true, rule: nil)
    }
}
