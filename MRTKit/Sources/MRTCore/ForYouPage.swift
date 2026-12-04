import Foundation

/// The full For You page (1.2): "New to Me" is the normal ranking; "Rewatch
/// Favorites" ranks with rewatch on and keeps only watched movies you rated
/// 4 stars or more (8+ half-stars), the shared rule. Same as Android.
public struct ForYouPage: Equatable, Sendable {
    public static let pageLimit = 40

    public var newToMe: [TasteRanked]
    public var rewatch: [TasteRanked]

    public init(newToMe: [TasteRanked] = [], rewatch: [TasteRanked] = []) {
        self.newToMe = newToMe
        self.rewatch = rewatch
    }

    public static func build(_ catalog: TasteCatalog, _ state: TasteState, ratings: PersonalRatings,
                             nowDay: Double, seed: Int = 0) -> ForYouPage {
        var rewatchState = state
        rewatchState.rewatch = true
        // Onboarding picks ("we won't suggest them back") are excluded from suggestions, not from
        // Rewatch Favorites: once watched and rated 4 stars or more they belong here like any other.
        rewatchState.lovedMovies = nil
        let rewatch = TasteModel.rank(catalog, rewatchState, nowDay: nowDay, seed: seed, limit: max(catalog.movies.count, 1))
            .filter { isRewatchFavorite($0.movieId, ratings: ratings) }
        return ForYouPage(newToMe: TasteModel.rank(catalog, state, nowDay: nowDay, seed: seed, limit: pageLimit),
                          rewatch: rewatch)
    }

    /// Watched and rated 4 stars or more.
    public static func isRewatchFavorite(_ movieId: String, ratings: PersonalRatings) -> Bool {
        ratings.status(for: movieId) == .watched && (ratings.halfStars(for: movieId) ?? 0) >= TasteModel.rewatchMinHalfStars
    }

    /// "Streaming on Hulu" / "Free on Kanopy" under a rewatch tile: your
    /// services first, no prices. `services` are provider names.
    public static func whereLine(_ movie: Movie, services: [String]) -> String? {
        guard let s = movie.streaming else { return nil }
        let owned = Set(services.map(TasteModel.brandKey))
        func mine(_ p: StreamingInfo.Provider) -> Bool { owned.contains(TasteModel.brandKey(p.name)) }
        if let p = s.stream.first(where: mine) { return "Streaming on \(p.name)" }
        if let p = s.free.first(where: mine) { return "Free on \(p.name)" }
        if let p = s.free.first { return "Free on \(p.name)" }
        return s.stream.first.map { "Streaming on \($0.name)" }
    }
}

/// "If you like this" (1.2) on movie and episode pages.
public enum IfYouLikeThis {
    public static let title = "If You Like This"
    public static let subtitle = "Similar genre, era and themes"

    /// Catalog movies from the shared related rule, up to `TasteModel.relatedLimit`.
    /// Shown whenever there is at least one (Android parity), not only at the
    /// Because-You-Liked row minimum.
    public static func movieIds(_ catalog: TasteCatalog, _ state: TasteState, movieId: String, nowDay: Double) -> [String] {
        visible(TasteModel.related(catalog, state, movieId: movieId, nowDay: nowDay).items.map(\.movieId))
    }

    /// Off-catalog items (no movieId) can't open a page, so they're dropped.
    public static func visible(_ movieIds: [String?]) -> [String] {
        Array(movieIds.compactMap { $0 }.prefix(TasteModel.relatedLimit))
    }
}
