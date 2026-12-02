import Foundation

/// 1.2 Where to Watch rows from the shared `offers()` rule: your services first, then free with ads,
/// other subscriptions, then rent or buy; one tile per brand per row; badges only when the data is dated;
/// an official offer page only on subscription rows you don't have. No prices.
public struct WhereToWatchRows: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case yours, free, stream, rentOrBuy
        public var title: String {
            switch self {
            case .yours: return "On Your Services"
            case .free: return "Free"
            case .stream: return "Stream"
            case .rentOrBuy: return "Rent or Buy"
            }
        }
        /// Shared rule (Android matches): your services (including an owned free-only brand) and Free open
        /// the provider ("Watch on X", app then web). Stream links only its official offer page. Rent or Buy: no link.
        public var opensProvider: Bool { self == .yours || self == .free }

        /// Badge copy (Title Case; badges are labels).
        public var badge: String? {
            switch self {
            case .yours: return "Your Service"
            case .free: return "Free with Ads"
            case .stream: return nil
            case .rentOrBuy: return "Rent or Buy"
            }
        }
    }

    public struct Tile: Equatable, Sendable {
        public var provider: StreamingInfo.Provider
        public var offerURL: URL?
    }

    public struct Row: Equatable, Sendable {
        public var kind: Kind
        public var tiles: [Tile]
        /// nil when the badge is hidden (undated data, or a plain stream row).
        public var badge: String?
    }

    public var rows: [Row]
    /// "as of" date to show next to the badges (data older than 30 days), else nil.
    public var staleAsOf: String?

    public init(movie: Movie, services: MyServices, offerLinks: [String: String], today: Date = Date()) {
        let s = movie.streaming ?? StreamingInfo()
        let all = s.stream + s.free + s.rent + s.buy
        var names: [Int: String] = [:]
        for p in all { names[p.id] = p.name }
        let serviceNames = services.ids.compactMap { names[$0] }
        // Owned brands also match by brand key, so "Netflix Standard with Ads" counts as Netflix.
        let tm = TasteMovie(id: movie.id, title: movie.title, year: movie.year, genre: movie.genre,
                            streaming: TasteStreaming(updated: s.updated, stream: s.stream.map { TasteProvider(name: $0.name) },
                                                      free: s.free.map { TasteProvider(name: $0.name) },
                                                      rent: s.rent.map { TasteProvider(name: $0.name) },
                                                      buy: s.buy.map { TasteProvider(name: $0.name) }))
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"
        let offers = TasteModel.offers(tm, services: serviceNames, today: f.string(from: today), offerLinks: offerLinks)
        func provider(_ name: String, in list: [StreamingInfo.Provider]) -> StreamingInfo.Provider? {
            list.first { $0.name == name } ?? all.first { $0.name == name }
        }
        var built: [Kind: [Tile]] = [:]
        for r in offers.rows {
            let kind: Kind
            let pool: [StreamingInfo.Provider]
            switch r.type {
            case "included": kind = .yours; pool = s.stream + s.free
            case "free": kind = .free; pool = s.free
            case "stream": kind = .stream; pool = s.stream
            default: kind = .rentOrBuy; pool = s.rent + s.buy
            }
            guard let p = provider(r.provider, in: pool) else { continue }
            built[kind, default: []].append(Tile(provider: p, offerURL: r.offerUrl.flatMap(URL.init(string:))))
        }
        rows = Kind.allCases.compactMap { k in
            guard let tiles = built[k], !tiles.isEmpty else { return nil }
            return Row(kind: k, tiles: tiles, badge: offers.badgesHidden ? nil : k.badge)
        }
        staleAsOf = offers.showAsOf ? StreamingCatalog.updatedLabel(offers.asOf) ?? offers.asOf : nil
    }
}
