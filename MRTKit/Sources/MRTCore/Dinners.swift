import Foundation

/// One record in the bundled `dinners.json` (a JSON array, one record per episode).
///
/// Records with `status == "not_found"` carry only the identifying fields plus
/// `reason`; their dish arrays are absent (decoded as empty).
public struct DinnerRecord: Codable, Equatable, Sendable {
    /// `"SxxEyy"`, zero-padded, e.g. `"S04E34"`.
    public let episodeID: String
    public let season: Int
    public let episode: Int
    public let title: String?
    /// `"found"` or `"not_found"`.
    public let status: String
    public let mains: [String]
    public let sides: [String]
    public let dessert: [String]

    enum CodingKeys: String, CodingKey {
        case episodeID = "episode_id"
        case season, episode, title, status, mains, sides, dessert
    }

    public init(
        episodeID: String,
        season: Int,
        episode: Int,
        title: String? = nil,
        status: String,
        mains: [String] = [],
        sides: [String] = [],
        dessert: [String] = []
    ) {
        self.episodeID = episodeID
        self.season = season
        self.episode = episode
        self.title = title
        self.status = status
        self.mains = mains
        self.sides = sides
        self.dessert = dessert
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        season = try c.decode(Int.self, forKey: .season)
        episode = try c.decode(Int.self, forKey: .episode)
        episodeID = try c.decodeIfPresent(String.self, forKey: .episodeID)
            ?? DinnerCatalog.episodeKey(season: season, episode: episode)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? ""
        mains = try c.decodeIfPresent([String].self, forKey: .mains) ?? []
        sides = try c.decodeIfPresent([String].self, forKey: .sides) ?? []
        dessert = try c.decodeIfPresent([String].self, forKey: .dessert) ?? []
    }

    /// The dinner shown on the episode page, or `nil` when the card is hidden:
    /// hidden when `status == "not_found"` or when `mains`, `sides` and
    /// `dessert` are all empty after trimming and dropping blank items.
    public var visibleDinner: EpisodeDinner? {
        guard status != "not_found" else { return nil }
        let dinner = EpisodeDinner(
            mains: Self.cleaned(mains),
            sides: Self.cleaned(sides),
            dessert: Self.cleaned(dessert)
        )
        return dinner.rows.isEmpty ? nil : dinner
    }

    static func cleaned(_ items: [String]) -> [String] {
        items.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

/// One labeled row of the "What We Had for Dinner" card.
public struct DinnerRow: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        case main, sides, dessert

        /// Row label, shown uppercased by the UI ("MAIN", "SIDES", "DESSERT").
        public var label: String {
            switch self {
            case .main: return "Main"
            case .sides: return "Sides"
            case .dessert: return "Dessert"
            }
        }

        /// SF Symbol drawn in the row's icon tile.
        public var symbolName: String {
            switch self {
            case .main: return "fork.knife"
            case .sides: return "leaf"
            case .dessert: return "birthday.cake"
            }
        }
    }

    public let kind: Kind
    public let items: [String]

    public var id: String { kind.rawValue }
    public var label: String { kind.label }

    /// Items joined with " · " (space, middle dot U+00B7, space).
    public var text: String { items.joined(separator: DinnerRow.itemSeparator) }

    public static let itemSeparator = " · "

    public init(kind: Kind, items: [String]) {
        self.kind = kind
        self.items = items
    }
}

/// A visible dinner: the non-empty dish lists for one episode.
public struct EpisodeDinner: Equatable, Sendable {
    public let mains: [String]
    public let sides: [String]
    public let dessert: [String]

    public init(mains: [String], sides: [String], dessert: [String]) {
        self.mains = mains
        self.sides = sides
        self.dessert = dessert
    }

    /// Rows in Main, Sides, Dessert order, omitting any list that is empty.
    public var rows: [DinnerRow] {
        var rows: [DinnerRow] = []
        if !mains.isEmpty { rows.append(DinnerRow(kind: .main, items: mains)) }
        if !sides.isEmpty { rows.append(DinnerRow(kind: .sides, items: sides)) }
        if !dessert.isEmpty { rows.append(DinnerRow(kind: .dessert, items: dessert)) }
        return rows
    }
}

/// Bundled dinner catalog (`dinners.json`), matched to episodes by season and episode.
public struct DinnerCatalog: Equatable, Sendable {
    public let records: [DinnerRecord]
    private let byKey: [String: DinnerRecord]

    public static let empty = DinnerCatalog(records: [])

    public init(records: [DinnerRecord]) {
        self.records = records
        var map: [String: DinnerRecord] = [:]
        for record in records {
            let key = Self.episodeKey(season: record.season, episode: record.episode)
            if map[key] == nil { map[key] = record }
        }
        byKey = map
    }

    /// Decodes the top-level JSON array in `dinners.json`.
    public static func decode(_ data: Data) throws -> DinnerCatalog {
        DinnerCatalog(records: try JSONDecoder().decode([DinnerRecord].self, from: data))
    }

    /// `"SxxEyy"` with both numbers zero-padded to two digits, e.g. `"S04E34"`.
    public static func episodeKey(season: Int, episode: Int) -> String {
        String(format: "S%02dE%02d", season, episode)
    }

    /// The record for an episode, matched on `season` and `episode`.
    public func record(season: Int?, episode: Int?) -> DinnerRecord? {
        guard let season, let episode else { return nil }
        return byKey[Self.episodeKey(season: season, episode: episode)]
    }

    /// The dinner to show for an episode, or `nil` when the card is hidden
    /// (no record, unknown season/episode, `not_found`, or all lists empty).
    public func visibleDinner(season: Int?, episode: Int?) -> EpisodeDinner? {
        record(season: season, episode: episode)?.visibleDinner
    }
}
