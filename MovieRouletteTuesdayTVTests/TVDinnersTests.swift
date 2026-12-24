import XCTest
@testable import MovieRouletteTuesdayTV
import MRTCore
import MRTShared

/// 1.3 "What We Had for Dinner" on Apple TV: same bundled `dinners.json` and rules as iOS (#99).
@MainActor
final class TVDinnersTests: XCTestCase {
    private struct RawRecord: Decodable {
        let episode_id: String
        let season: Int
        let episode: Int
        let status: String
    }

    private func bundledData() throws -> Data {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "dinners", withExtension: "json"),
                                "dinners.json must ship in the tvOS app bundle")
        return try Data(contentsOf: url)
    }

    private func bundledCatalog() throws -> DinnerCatalog {
        try DinnerCatalog.decode(bundledData())
    }

    /// dinners.json is in the Apple TV app bundle (Copy Bundle Resources) and all records parse.
    func testDinnersJSONIsBundledInTheTVAppAndParsesAllRecords() throws {
        let data = try bundledData()
        XCTAssertFalse(data.isEmpty)
        let catalog = try bundledCatalog()
        XCTAssertGreaterThanOrEqual(catalog.records.count, 193)
        XCTAssertEqual(TVDinners.shared.records.count, catalog.records.count, "TVDinners loads the bundled file")

        let raw = try JSONDecoder().decode([RawRecord].self, from: data)
        XCTAssertEqual(Set(raw.map(\.episode_id)).count, raw.count, "episode ids are unique")
        for r in raw {
            XCTAssertEqual(r.episode_id, DinnerCatalog.episodeKey(season: r.season, episode: r.episode))
        }
        XCTAssertEqual(Set(raw.map(\.status)), ["found", "not_found"])
        XCTAssertGreaterThanOrEqual(raw.filter { $0.status == "found" }.count, 189)
        XCTAssertEqual(raw.filter { $0.status == "not_found" }.count, 4)
    }

    /// Visible, not_found hidden, and found-but-empty hidden counts stay consistent.
    func testVisibilityCountsVisibleNotFoundAndEmptyHidden() throws {
        let catalog = TVDinners.shared
        XCTAssertGreaterThanOrEqual(catalog.records.count, 193)
        var visible = 0
        var notFoundIDs: [String] = [], emptyIDs: [String] = []
        for record in catalog.records {
            if catalog.visibleDinner(season: record.season, episode: record.episode) != nil {
                visible += 1
            } else if record.status == "not_found" {
                notFoundIDs.append(record.episodeID)
            } else {
                emptyIDs.append(record.episodeID)
            }
        }
        XCTAssertGreaterThanOrEqual(visible, 182)
        XCTAssertEqual(visible + notFoundIDs.count + emptyIDs.count, catalog.records.count)
        XCTAssertEqual(notFoundIDs, ["S01E01", "S01E51", "S02E49", "S03E45"])
        XCTAssertEqual(emptyIDs, ["S01E02", "S01E22", "S01E37", "S01E38", "S02E12", "S02E48", "S03E03"])
        XCTAssertNil(catalog.visibleDinner(season: 9, episode: 1), "unknown episode hides the card")
        XCTAssertNil(catalog.visibleDinner(season: nil, episode: nil))
    }

    /// S1E13 The Grave: all three rows in Main, Sides, Dessert order.
    func testGraveShowsMainSidesDessert() throws {
        let dinner = try XCTUnwrap(TVDinners.shared.visibleDinner(season: 1, episode: 13))
        XCTAssertEqual(dinner.rows.map(\.label), ["Main", "Sides", "Dessert"])
        XCTAssertEqual(dinner.rows.map(\.kind.symbolName), ["fork.knife", "leaf", "birthday.cake"])
        XCTAssertEqual(dinner.rows.map(\.text), ["Roast", "Garlic bread", "Ice cream"])
    }

    /// Empty rows are omitted; multiple items are joined with " · ".
    func testEmptyRowsOmittedAndItemsJoined() throws {
        let outsiders = try XCTUnwrap(TVDinners.shared.visibleDinner(season: 4, episode: 34))
        XCTAssertEqual(outsiders.rows.map(\.kind), [.main, .sides])
        XCTAssertEqual(outsiders.rows[1].text, "Salad and garlic bread · Pumpkin muffins with a caramel drizzle")

        let banshees = try XCTUnwrap(TVDinners.shared.visibleDinner(season: 1, episode: 8))
        XCTAssertEqual(banshees.rows.map(\.kind), [.main])
        XCTAssertEqual(banshees.rows[0].text, "Pasta")

        let scones = try XCTUnwrap(TVDinners.shared.visibleDinner(season: 1, episode: 45))
        XCTAssertEqual(scones.rows.map(\.kind), [.dessert])

        // Every visible dinner has at least one row, and no row is empty.
        for record in TVDinners.shared.records {
            guard let dinner = TVDinners.shared.visibleDinner(season: record.season, episode: record.episode) else { continue }
            XCTAssertFalse(dinner.rows.isEmpty, record.episodeID)
            for row in dinner.rows {
                XCTAssertFalse(row.items.isEmpty, "\(record.episodeID) \(row.label)")
            }
        }
    }


    // MARK: - Live GitHub fetch + cache + bundled fallback

    func testLiveDinnersEnrichmentAndPollsRefreshCacheAndFallbackOnTV() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mrt-tv-live-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        func remote(url: URL, status: Int = 200, body: Data) -> RemoteCatalogSource {
            RemoteCatalogSource(url: url) { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                return (body, response)
            }
        }
        func offline(url: URL) -> RemoteCatalogSource {
            RemoteCatalogSource(url: url) { _ in throw URLError(.notConnectedToInternet) }
        }

        // 1. Dinners store: bundled fallback -> live update -> cache persistence -> offline fallback.
        let dCache = RemoteResourceCache(fileURL: dir.appendingPathComponent(RemoteResourceCache.dinnersFileName), build: "20")
        let dFresh = Data("""
        [{"episode_id":"S09E01","season":9,"episode":1,"title":"TV Live","status":"found","mains":["Steak"],"sides":["Fries"],"dessert":[]}]
        """.utf8)
        let dStore = DinnerCatalogStore(
            cache: dCache,
            refresher: .dinners(remote: remote(url: RemoteCatalog.dinnersURL, body: dFresh), cache: dCache),
            bundle: .main
        )
        XCTAssertGreaterThanOrEqual(dStore.catalog.records.count, 193)
        await dStore.refresh(force: true)
        XCTAssertEqual(dStore.catalog.visibleDinner(season: 9, episode: 1)?.mains, ["Steak"])

        // Next launch offline uses cached live data; failing refresh preserves it.
        let dCachedStore = DinnerCatalogStore(
            cache: dCache,
            refresher: .dinners(remote: offline(url: RemoteCatalog.dinnersURL), cache: dCache),
            bundle: .main
        )
        XCTAssertEqual(dCachedStore.catalog.visibleDinner(season: 9, episode: 1)?.mains, ["Steak"])
        await dCachedStore.refresh(force: true)
        XCTAssertEqual(dCachedStore.catalog.visibleDinner(season: 9, episode: 1)?.mains, ["Steak"])

        // Different build invalidates cache and falls back to bundled dinners.json.
        let dOtherBuild = RemoteResourceCache(fileURL: dir.appendingPathComponent(RemoteResourceCache.dinnersFileName), build: "21")
        let dFallbackStore = DinnerCatalogStore(cache: dOtherBuild, refresher: nil, bundle: .main)
        XCTAssertNil(dFallbackStore.catalog.record(season: 9, episode: 1))
        XCTAssertNotNil(dFallbackStore.catalog.record(season: 4, episode: 34))

        // 2. Enrichment store: bundled fallback -> live update -> bad JSON keeps cache.
        let eCache = RemoteResourceCache(fileURL: dir.appendingPathComponent(RemoteResourceCache.enrichmentFileName), build: "20")
        let eFresh = Data("""
        {"schemaVersion":1,"count":1,"enrichment":{"tv-live-2026":{"synopsis":"Live TV synopsis.","tags":["80s-nostalgia"],"confidence":"high"}}}
        """.utf8)
        let eStore = EnrichmentCatalogStore(
            cache: eCache,
            refresher: .enrichment(remote: remote(url: RemoteCatalog.enrichmentURL, body: eFresh), cache: eCache),
            bundle: .main
        )
        XCTAssertNotNil(eStore.catalog.visibleEntry(forMovieID: "the-outsiders-1983"))
        await eStore.refresh(force: true)
        XCTAssertEqual(eStore.catalog.visibleEntry(forMovieID: "tv-live-2026")?.synopsis, "Live TV synopsis.")

        let eBadStore = EnrichmentCatalogStore(
            cache: eCache,
            refresher: .enrichment(remote: remote(url: RemoteCatalog.enrichmentURL, body: Data("bad".utf8)), cache: eCache),
            bundle: .main
        )
        await eBadStore.refresh(force: true)
        XCTAssertEqual(eBadStore.catalog.visibleEntry(forMovieID: "tv-live-2026")?.synopsis, "Live TV synopsis.")

        // 3. CommunityService live polls.json refresh + cache + fallback.
        let pCache = RemoteResourceCache(fileURL: dir.appendingPathComponent(RemoteResourceCache.pollsFileName), build: "20")
        let pFresh = Data("""
        {"polls":[{"episodeGuid":"Buzzsprout-888","question":"Favorite scene?","options":["Opening","Finale"],"id":"ep888.scene"}]}
        """.utf8)
        let suite = "mrt-tv-polls-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let community = CommunityService(
            store: InMemoryCommunityStore(currentUser: "tv-user"),
            defaults: defaults,
            bundle: .main,
            pollsCache: pCache,
            pollsRefresher: .polls(remote: remote(url: RemoteCatalog.pollsURL, body: pFresh), cache: pCache)
        )
        await community.refreshRemotePolls(force: true)
        XCTAssertEqual(community.poll(forEpisode: "Buzzsprout-888", show: .mrt).question, "Favorite scene?")
    }
}
