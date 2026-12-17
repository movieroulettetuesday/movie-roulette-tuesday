import Foundation

/// Confidence level for an entry in `enrichment.json`.
/// Only `high` and `medium` entries are shown in the UI or matched by tag
/// filtering and search; `low` entries are hidden cleanly.
public enum EnrichmentConfidence: String, Codable, Equatable, Sendable {
    case high
    case medium
    case low

    public var isVisible: Bool {
        self == .high || self == .medium
    }
}

/// Synopsis and mood/subgenre tags for one catalog movie.
public struct MovieEnrichment: Codable, Equatable, Sendable {
    public let synopsis: String
    public let tags: [String]
    public let confidence: EnrichmentConfidence

    public init(synopsis: String, tags: [String], confidence: EnrichmentConfidence) {
        self.synopsis = synopsis
        self.tags = tags
        self.confidence = confidence
    }

    public var isVisible: Bool {
        confidence.isVisible && !synopsis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Bundled movie enrichment catalog (`enrichment.json`).
public struct EnrichmentCatalog: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let generatedAt: String?
    public let count: Int
    public let enrichment: [String: MovieEnrichment]

    public static let empty = EnrichmentCatalog(
        schemaVersion: 1,
        generatedAt: nil,
        count: 0,
        enrichment: [:]
    )

    public init(
        schemaVersion: Int,
        generatedAt: String? = nil,
        count: Int,
        enrichment: [String: MovieEnrichment]
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.count = count
        self.enrichment = enrichment
    }

    /// Returns the enrichment entry for `id` only when it is visible (`high` or
    /// `medium` confidence with a non-empty synopsis). Returns `nil` for `low`
    /// confidence or missing entries.
    public func visibleEntry(forMovieID id: String) -> MovieEnrichment? {
        guard let entry = enrichment[id], entry.isVisible else { return nil }
        return entry
    }

    /// Visible tags for `id` in `enrichment.json` file order, trimmed and
    /// deduplicated case-insensitively.
    public func visibleTags(forMovieID id: String) -> [String] {
        guard let entry = visibleEntry(forMovieID: id) else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        for raw in entry.tags {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    /// Normalized lookup key for exact case-insensitive tag matching.
    public static func normalizedTag(_ rawTag: String) -> String {
        rawTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Movie IDs whose visible (`high` + `medium`) enrichment contains `rawTag`
    /// by exact case-insensitive match. `low`-confidence entries are always excluded.
    public func movieIDs(matchingTag rawTag: String) -> Set<String> {
        let target = Self.normalizedTag(rawTag)
        guard !target.isEmpty else { return [] }
        var ids = Set<String>()
        for (movieID, entry) in enrichment where entry.isVisible {
            if entry.tags.contains(where: { Self.normalizedTag($0) == target }) {
                ids.insert(movieID)
            }
        }
        return ids
    }

    /// Filters `movies` to those whose visible enrichment contains `rawTag`
    /// (exact case-insensitive match), preserving the input order.
    public func filterMovies(_ movies: [Movie], matchingTag rawTag: String) -> [Movie] {
        let matching = movieIDs(matchingTag: rawTag)
        guard !matching.isEmpty else { return [] }
        return movies.filter { matching.contains($0.id) }
    }

    /// Human-friendly display label for a tag slug from `enrichment.json`.
    /// Examples:
    /// - `"coming-of-age"` -> `"Coming of age"`
    /// - `"80s-nostalgia"` -> `"'80s nostalgia"`
    /// - `"sci-fi-horror"` -> `"Sci-fi horror"`
    /// - `"1970s"` -> `"1970s"`
    public static func displayLabel(forTag rawTag: String) -> String {
        let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        var spaced = trimmed.replacingOccurrences(of: "-", with: " ")
        spaced = spaced.replacingOccurrences(of: "sci fi", with: "sci-fi", options: .caseInsensitive)

        // Two-digit decade prefix like "80s", "80s nostalgia", "90s/2000s" -> "'80s ..."
        let chars = Array(spaced)
        if chars.count >= 3,
           chars[0].isASCII, chars[0].isNumber,
           chars[1].isASCII, chars[1].isNumber,
           chars[2] == "s" || chars[2] == "S",
           chars.count == 3 || chars[3] == " " || chars[3] == "/" {
            return "'" + spaced
        }

        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }
}
