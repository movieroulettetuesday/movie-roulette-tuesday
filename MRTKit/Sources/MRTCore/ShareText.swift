import Foundation

/// 1.2 "share with episode": the share sheet message names the episode that covered the movie and links
/// its public page, so a friend can listen. Plain text, no tracking parameters.
public enum ShareText {
    /// The episode to share: the newest of the movie's episodes the feed knows, else nil.
    public static func episode(for movie: Movie, episodesByGUID: [String: PodcastEpisode]) -> PodcastEpisode? {
        movie.episodeIds.compactMap { episodesByGUID[$0] }
            .max { ($0.pubDate ?? .distantPast) < ($1.pubDate ?? .distantPast) }
    }

    public static func spin(movie: Movie, episodesByGUID: [String: PodcastEpisode]) -> String {
        var text = "Tonight’s Movie Roulette Tuesday spin: \(TextNits.clean(movie.title)) (\(movie.year))."
        let ep = episode(for: movie, episodesByGUID: episodesByGUID)
        if let title = (ep?.title ?? movie.episodeTitle).map(TextNits.clean), !title.isEmpty {
            text += " We covered it in “\(title)”."
        }
        if let link = ep?.link.flatMap(stripTracking) {
            text += " Listen: \(link.absoluteString)"
        }
        return text
    }

    /// Drops utm_* and other tracking query items from a link.
    public static func stripTracking(_ url: URL) -> URL? {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let kept = (c.queryItems ?? []).filter { !$0.name.lowercased().hasPrefix("utm_") && !["fbclid", "gclid", "ref"].contains($0.name.lowercased()) }
        c.queryItems = kept.isEmpty ? nil : kept
        return c.url
    }
}

/// Data nits shared with Android: collapse runs of spaces and trim, so catalog or feed text never shows
/// double spaces.
public enum TextNits {
    public static func clean(_ s: String) -> String {
        s.split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" }).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
