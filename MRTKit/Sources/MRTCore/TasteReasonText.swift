import Foundation

/// Fixed app copy for the model's reasons (sentence case, no emoji). Shared by iOS and tvOS.
public enum TasteReasonText {
    public struct Lookup: Sendable {
        public var movieTitle: @Sendable (String) -> String?
        public var halfStars: @Sendable (String) -> Int?
        public var categoryName: @Sendable (String) -> String?
        public var episodeTitle: @Sendable (String) -> String?
        public init(movieTitle: @escaping @Sendable (String) -> String?, halfStars: @escaping @Sendable (String) -> Int?,
                    categoryName: @escaping @Sendable (String) -> String?, episodeTitle: @escaping @Sendable (String) -> String?) {
            self.movieTitle = movieTitle; self.halfStars = halfStars; self.categoryName = categoryName; self.episodeTitle = episodeTitle
        }
    }

    /// "4½" for 9 half-stars, "4" for 8.
    public static func stars(_ halfStars: Int) -> String {
        halfStars % 2 == 0 ? "\(halfStars / 2)" : "\(halfStars / 2)½"
    }

    public static func text(_ r: TasteReason, _ look: Lookup) -> String? {
        switch r.kind {
        case "becauseYouLiked":
            guard let id = r.movieId, let t = look.movieTitle(id) else { return nil }
            if let h = look.halfStars(id) { return "Because you rated \(t) \(stars(h)) stars" }
            return "Because you love \(t)"
        case "onYourServices": return r.provider.map { "Streaming on \($0)" }
        case "freeOn": return r.provider.map { "Free on \($0)" }
        case "onWatchlist": return "On your watchlist"
        case "fromEpisode":
            if let e = r.episodeId, let t = look.episodeTitle(e) { return "From the episode “\(t)”" }
            return "From an episode of the show"
        case "sameCategory":
            return r.categoryId.flatMap(look.categoryName).map { "Also in \($0)" }
        case "sameGenre": return r.genre.map { "Also \($0.lowercased())" }
        case "sameDecade": return r.decade.map { "Also from the \($0)s" }
        case "recommendedWith":
            return r.movieId.flatMap(look.movieTitle).map { "Often recommended with \($0)" }
        case "weCovered":
            return r.movieId.flatMap(look.movieTitle).map { "We covered \($0)" }
        case "notOnShowYet": return "Not on the show yet"
        default: return nil
        }
    }

    /// The tile caption: the first reason with copy.
    public static func first(_ reasons: [TasteReason], _ look: Lookup) -> String? {
        reasons.lazy.compactMap { text($0, look) }.first
    }
}
