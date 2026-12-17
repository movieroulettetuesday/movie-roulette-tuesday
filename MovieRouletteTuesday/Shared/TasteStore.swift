import Foundation
import Observation
import MRTCore
import MRTShared

/// App-side owner of `TasteLocalState` (UserDefaults JSON) and the For you shelf inputs.
/// Ranking runs on device from the shared taste model; nothing is sent anywhere.
@MainActor
@Observable
final class TasteStore {
    private(set) var local: TasteLocalState
    @ObservationIgnored private var tracker = KeptSpinTracker()
    private let defaults: UserDefaults?

    /// Pass `nil` for an in-memory store (previews, UI tests).
    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: TasteLocalState.storageKey),
           let s = try? JSONDecoder().decode(TasteLocalState.self, from: data) {
            local = s
        } else {
            local = TasteLocalState()
        }
    }

    static let shared = TasteStore(defaults: ProcessInfo.processInfo.arguments.contains("-MRTUITest") ? nil : .standard)

    /// UI tests and debug launches (any `-MRT…` hook) skip onboarding unless `-MRTOnboarding` asks for it.
    static var onboardingAllowed: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-MRTOnboarding") || !args.contains { $0.hasPrefix("-MRT") }
    }

    func edit(_ body: (inout TasteLocalState) -> Void) {
        var s = local
        body(&s)
        guard s != local else { return }
        local = s
        if let data = try? JSONEncoder().encode(s) { defaults?.set(data, forKey: TasteLocalState.storageKey) }
    }

    /// Port decision 3, called once the stores have loaded on launch.
    func markExistingUserIfUnset(ratings: PersonalRatings, spinCount: Int, services: MyServices) {
        edit { $0.markExistingUserIfUnset(ratings: ratings, spinCount: spinCount, services: services) }
    }

    func isNotForMe(_ id: String) -> Bool { local.notForMe.contains(id) }
    func toggleNotForMe(_ id: String) { edit { $0.toggleNotForMe(id) } }

    // MARK: Kept spins (port decision 2)

    func spinRevealed(movieId: String, at date: Date = Date()) {
        commitPending()
        tracker.revealed(movieId: movieId, day: TasteInputs.dayNumber(date))
    }
    func spinRespun() { tracker.respun() }
    /// Leaving the wheel (or a fresh spin) keeps the pending pick.
    func commitPending() {
        guard let kept = tracker.keep() else { return }
        edit {
            $0.keptSpins.append(kept)
            if $0.keptSpins.count > TasteInputs.maxKeptSpins { $0.keptSpins.removeFirst($0.keptSpins.count - TasteInputs.maxKeptSpins) }
        }
    }

    // MARK: Shelf

    struct Shelf: Equatable {
        var forYou: [TasteRanked] = []
        var anchorId: String?
        var related: [String] = []
    }

    @ObservationIgnored private var cacheKey: String?
    @ObservationIgnored private var cached = Shelf()

    func shelf(catalog: MovieCatalog, ratings: PersonalRatings, recentSpins: [SpinResult], services: MyServices,
               now: Date = Date()) -> Shelf {
        let day = TasteInputs.dayNumber(now)
        let key = "\(catalog.movies.count)|\(ratings.entries.count)|\(ratings.entries.values.map(\.updatedAt).max()?.timeIntervalSince1970 ?? 0)|\(recentSpins.last?.id.uuidString ?? "")|\(services.ids.sorted())|\(local.hashKey)|\(day)"
        if key == cacheKey { return cached }
        let tc = TasteInputs.catalog(catalog)
        let st = TasteInputs.state(local: local, ratings: ratings, recentSpins: recentSpins,
                                   serviceNames: TasteInputs.serviceNames(services, catalog: catalog), now: now)
        var shelf = Shelf(forYou: TasteModel.rank(tc, st, nowDay: day))
        if let a = TasteModel.becauseYouLikedAnchor(tc, st, nowDay: day) {
            let rel = TasteModel.related(tc, st, movieId: a, nowDay: day)
            if rel.showRow {
                shelf.anchorId = a
                shelf.related = rel.items.compactMap(\.movieId)
            }
        }
        cacheKey = key
        cached = shelf
        return shelf
    }

    // MARK: For You page and If You Like This (1.2 parity)

    @ObservationIgnored private var pageKey: String?
    @ObservationIgnored private var cachedPage = ForYouPage()
    @ObservationIgnored private var relatedKey: String?
    @ObservationIgnored private var cachedRelated: [String: [IfYouLikeThis.Item]] = [:]

    private func inputsKey(_ catalog: MovieCatalog, _ ratings: PersonalRatings, _ services: MyServices, _ day: Double) -> String {
        "\(catalog.movies.count)|\(ratings.entries.count)|\(ratings.entries.values.map(\.updatedAt).max()?.timeIntervalSince1970 ?? 0)|\(services.ids.sorted())|\(local.hashKey)|\(day)"
    }

    /// The full For You page: New to Me (up to 40) and Rewatch Favorites.
    func page(catalog: MovieCatalog, ratings: PersonalRatings, recentSpins: [SpinResult], services: MyServices,
              now: Date = Date()) -> ForYouPage {
        let day = TasteInputs.dayNumber(now)
        let key = inputsKey(catalog, ratings, services, day) + "|\(recentSpins.last?.id.uuidString ?? "")"
        if key == pageKey { return cachedPage }
        let st = TasteInputs.state(local: local, ratings: ratings, recentSpins: recentSpins,
                                   serviceNames: TasteInputs.serviceNames(services, catalog: catalog), now: now)
        cachedPage = ForYouPage.build(TasteInputs.catalog(catalog), st, ratings: ratings, nowDay: day)
        pageKey = key
        return cachedPage
    }

    /// Letterboxd import (1.2): the shared fill-only match against the catalog,
    /// with Not for Me respected. Nothing is written here; the caller applies
    /// the result to `PersonalRatingsStore` in one save.
    func letterboxdImport(catalog: MovieCatalog, ratings: PersonalRatings, files: LetterboxdFiles) -> LetterboxdImportResult {
        let st = TasteInputs.state(local: local, ratings: ratings, recentSpins: [], serviceNames: [], now: Date())
        return TasteModel.letterboxdImport(TasteInputs.catalog(catalog), st, files: files)
    }

    /// "If You Like This" for one movie: up to 6 tiles (catalog movies and off-catalog films mixed by
    /// relatedness), shown with 1 or more.
    func related(to movieId: String, catalog: MovieCatalog, ratings: PersonalRatings, services: MyServices,
                 now: Date = Date()) -> [IfYouLikeThis.Item] {
        let day = TasteInputs.dayNumber(now)
        let key = inputsKey(catalog, ratings, services, day) + "|off\(catalog.offCatalog.count)|rel\(catalog.movies.reduce(0) { $0 + ($1.related?.count ?? 0) })"
        if key != relatedKey { cachedRelated = [:]; relatedKey = key }
        if let hit = cachedRelated[movieId] { return hit }
        let st = TasteInputs.state(local: local, ratings: ratings, recentSpins: [],
                                   serviceNames: TasteInputs.serviceNames(services, catalog: catalog), now: now)
        let ids = IfYouLikeThis.items(TasteInputs.catalog(catalog), st, movieId: movieId, nowDay: day)
        cachedRelated[movieId] = ids
        return ids
    }
}

private extension TasteLocalState {
    var hashKey: String {
        (try? String(decoding: JSONEncoder().encode(self), as: UTF8.self)) ?? ""
    }
}
