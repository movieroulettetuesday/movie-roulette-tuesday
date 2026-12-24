import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Remote movie list: GitHub copy validated, cached, and falling back cleanly.
final class RemoteCatalogTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("mrt-remote-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Fixtures

    private var bundledURL: URL {
        if let url = Bundle.main.url(forResource: "movies", withExtension: "json") { return url }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("MovieRouletteTuesday/Resources/movies.json")
    }

    private func bundled() throws -> MovieCatalog {
        guard FileManager.default.fileExists(atPath: bundledURL.path) else { throw XCTSkip("no movies.json") }
        return try MovieCatalog.decode(from: Data(contentsOf: bundledURL))
    }

    private static let newGuid = "Buzzsprout-99999999"

    /// The bundled list plus one new episode's movie, added the CATALOG.md way.
    private func remoteWithNewMovie() throws -> MovieCatalog {
        var catalog = try bundled()
        let movie = Movie(id: "test-new-movie-2026", title: "Test New Movie", year: 2026, genre: "Horror",
                          categories: ["cat-horror"], episodeIds: [Self.newGuid], episodeTitle: "Test New Movie")
        catalog.movies.append(movie)
        let i = try XCTUnwrap(catalog.categories.firstIndex { $0.id == "cat-horror" })
        catalog.categories[i].movieIds.append(movie.id)
        return catalog
    }

    private func cache(build: String = "7") -> CatalogCache {
        CatalogCache(fileURL: dir.appendingPathComponent(CatalogCache.fileName), build: build)
    }

    private func remote(status: Int = 200, body: Data) -> RemoteCatalogSource {
        RemoteCatalogSource(url: RemoteCatalog.url) { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (body, response)
        }
    }

    private func offline() -> RemoteCatalogSource {
        RemoteCatalogSource(url: RemoteCatalog.url) { _ in throw URLError(.notConnectedToInternet) }
    }

    private var bundledSource: FileCatalogSource { FileCatalogSource(fileURL: bundledURL) }

    // MARK: Tests

    func testRawURLPointsAtRepoMoviesJSON() {
        XCTAssertEqual(RemoteCatalog.url.absoluteString,
            "https://raw.githubusercontent.com/movieroulettetuesday/movie-roulette-tuesday/main/MovieRouletteTuesday/Resources/movies.json")
        XCTAssertLessThanOrEqual(RemoteCatalog.timeout, 10)
    }

    func testBundledCatalogPassesValidation() throws {
        let catalog = try bundled()
        XCTAssertNoThrow(try CatalogValidator.validate(catalog))
    }

    func testRemoteSuccessReplacesAndCaches() async throws {
        let fresh = try remoteWithNewMovie()
        let cache = cache()
        let refresher = CatalogRefresher(remote: remote(body: try JSONEncoder().encode(fresh)), cache: cache)

        let got = try await refresher.refresh(now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(got, fresh)
        XCTAssertEqual(cache.fetchedAt, Date(timeIntervalSince1970: 1_000))
        // Next launch (no network) shows the cached remote list, not the bundle.
        let local = try await LocalCatalog.source(cache: cache, bundled: bundledSource).loadCatalog()
        XCTAssertNotNil(local.movie(withId: "test-new-movie-2026"))
        XCTAssertNotNil(LocalCatalog.loadSync(cache: cache, bundle: Bundle(for: Self.self))?.movie(withId: "test-new-movie-2026"))
    }

    func testBadRemoteNeverReplacesCache() async throws {
        let good = try remoteWithNewMovie()
        let cache = cache()
        try cache.save(JSONEncoder().encode(good))

        var futureSchema = good; futureSchema.schemaVersion = 99
        var empty = good; empty.movies = []; empty.categories = []
        var broken = good; broken.movies.removeLast() // cat-horror now names an unknown movie
        let bodies: [(String, Int, Data)] = [
            ("not json", 200, Data("<html>rate limited</html>".utf8)),
            ("truncated", 200, try JSONEncoder().encode(good).prefix(500)),
            ("future schema", 200, try JSONEncoder().encode(futureSchema)),
            ("empty", 200, try JSONEncoder().encode(empty)),
            ("inconsistent", 200, try JSONEncoder().encode(broken)),
            ("http 404", 404, try JSONEncoder().encode(good)),
        ]
        for (label, status, body) in bodies {
            do {
                _ = try await CatalogRefresher(remote: remote(status: status, body: body), cache: cache).refresh()
                XCTFail("\(label): should be rejected")
            } catch {}
            XCTAssertEqual(cache.loadCatalog(), good, "\(label): cache must be untouched")
        }
        // Without any cache a bad remote leaves the app on the bundled list.
        let empty2 = CatalogCache(fileURL: dir.appendingPathComponent("none.json"), build: "7")
        _ = try? await CatalogRefresher(remote: remote(body: Data("nope".utf8)), cache: empty2).refresh()
        let local = try await LocalCatalog.source(cache: empty2, bundled: bundledSource).loadCatalog()
        XCTAssertEqual(local, try bundled())
    }

    func testOfflineUsesCacheThenBundle() async throws {
        let cached = try remoteWithNewMovie()
        let cache = cache()
        try cache.save(JSONEncoder().encode(cached))

        do {
            _ = try await CatalogRefresher(remote: offline(), cache: cache).refresh()
            XCTFail("offline should throw")
        } catch {}
        // 1) Offline with a cache: cached remote copy.
        var local = try await LocalCatalog.source(cache: cache, bundled: bundledSource).loadCatalog()
        XCTAssertEqual(local, cached)
        // 2) Cache from another app build (after an update): ignored, bundle wins.
        local = try await LocalCatalog.source(cache: self.cache(build: "8"), bundled: bundledSource).loadCatalog()
        XCTAssertEqual(local, try bundled())
        // 3) Corrupt cache: bundle.
        try Data("garbage".utf8).write(to: cache.fileURL)
        local = try await LocalCatalog.source(cache: cache, bundled: bundledSource).loadCatalog()
        XCTAssertEqual(local, try bundled())
        // 4) No cache at all: bundle.
        cache.clear()
        local = try await LocalCatalog.source(cache: cache, bundled: bundledSource).loadCatalog()
        XCTAssertEqual(local, try bundled())
        local = try await LocalCatalog.source(cache: nil, bundled: bundledSource).loadCatalog()
        XCTAssertEqual(local, try bundled())
    }

    func testMovieIdsStayStableAcrossRemoteUpdate() throws {
        let old = try bundled().deduplicated()
        let new = try remoteWithNewMovie().deduplicated()
        // Spin history and ratings are keyed by movie id: every old id still resolves to the same film.
        for movie in old.movies {
            let same = try XCTUnwrap(new.movie(withId: movie.id), movie.id)
            XCTAssertEqual(same, movie)
        }
        let history = old.movies.prefix(5).map { SpinResult(movieId: $0.id, categoryId: $0.categories.first ?? "") }
        XCTAssertTrue(history.allSatisfy { new.movie(withId: $0.movieId) != nil })
        // Ids are unique, so dictionaries keyed by id never trap.
        XCTAssertEqual(Set(new.movies.map(\.id)).count, new.movies.count)
    }

    func testNewEpisodeFindsItsMovieOnlyInRefreshedCatalog() throws {
        let old = try bundled(), new = try remoteWithNewMovie()
        XCTAssertNil(old.movie(forEpisodeGuid: Self.newGuid))
        let movie = try XCTUnwrap(new.movie(forEpisodeGuid: Self.newGuid))
        XCTAssertEqual(movie.id, "test-new-movie-2026")
        XCTAssertEqual(EpisodeLabel.discussedText(for: movie).isEmpty, false)
    }

    func testCatalogJSONIgnoresUnknownKeysLikeNote() throws {
        let json = ##"{"_note":"x","schemaVersion":2,"categories":[{"id":"c","name":"C","colorHex":"#123456","movieIds":["m"]}],"movies":[{"id":"m","title":"M","year":1999,"genre":"Drama","categories":["c"],"futureField":1}]}"##
        XCTAssertNoThrow(try CatalogValidator.decodeValidated(Data(json.utf8)))
    }
}


// MARK: - Live Dinners, Enrichment & Polls

/// Remote auxiliary catalogs (`dinners.json`, `enrichment.json`, `polls.json`):
/// GitHub live fetch, validation, on-device cache, build invalidation, and bundled fallback.
final class RemoteResourcesTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("mrt-remote-res-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func resourceCache(_ fileName: String, build: String = "24") -> RemoteResourceCache {
        RemoteResourceCache(fileURL: dir.appendingPathComponent(fileName), build: build)
    }

    private func remoteSource(url: URL, status: Int = 200, body: Data) -> RemoteCatalogSource {
        RemoteCatalogSource(url: url) { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (body, response)
        }
    }

    private func offlineSource(url: URL) -> RemoteCatalogSource {
        RemoteCatalogSource(url: url) { _ in throw URLError(.notConnectedToInternet) }
    }

    func testRawURLsPointAtRepoResources() {
        let base = "https://raw.githubusercontent.com/movieroulettetuesday/movie-roulette-tuesday/main/MovieRouletteTuesday/Resources/"
        XCTAssertEqual(RemoteCatalog.dinnersURL.absoluteString, base + "dinners.json")
        XCTAssertEqual(RemoteCatalog.enrichmentURL.absoluteString, base + "enrichment.json")
        XCTAssertEqual(RemoteCatalog.pollsURL.absoluteString, base + "polls.json")
    }

    func testBundledAuxiliaryResourcesPassValidation() throws {
        let dinners = try XCTUnwrap(LocalRemoteResource.loadSync(
            cache: nil, bundle: .main, resourceName: "dinners", decode: DinnersValidator.decodeValidated))
        XCTAssertGreaterThanOrEqual(dinners.records.count, 193)

        let enrichment = try XCTUnwrap(LocalRemoteResource.loadSync(
            cache: nil, bundle: .main, resourceName: "enrichment", decode: EnrichmentValidator.decodeValidated))
        XCTAssertEqual(enrichment.schemaVersion, 1)
        XCTAssertGreaterThanOrEqual(enrichment.enrichment.count, 188)

        let polls = try XCTUnwrap(LocalRemoteResource.loadSync(
            cache: nil, bundle: .main, resourceName: "polls", decode: PollOverridesValidator.decodeValidated))
        XCTAssertNotNil(polls.polls)
    }

    func testDinnersLiveFetchCachesAndFallsBackOnFailure() async throws {
        let cache = resourceCache(RemoteResourceCache.dinnersFileName)
        let freshJSON = Data("""
        [{"episode_id":"S09E99","season":9,"episode":99,"title":"Live Episode","status":"found","mains":["Tacos"],"sides":["Chips"],"dessert":["Churros"]}]
        """.utf8)
        let refresher = RemoteResourceRefresher.dinners(
            remote: remoteSource(url: RemoteCatalog.dinnersURL, body: freshJSON),
            cache: cache
        )

        let got = try await refresher.refresh(now: Date(timeIntervalSince1970: 2_000))
        XCTAssertEqual(got.visibleDinner(season: 9, episode: 99)?.mains, ["Tacos"])
        XCTAssertEqual(cache.fetchedAt, Date(timeIntervalSince1970: 2_000))

        // Offline local load prefers cached remote data over bundled fallback.
        let cached = try XCTUnwrap(LocalRemoteResource.loadSync(
            cache: cache, bundle: .main, resourceName: "dinners", decode: DinnersValidator.decodeValidated))
        XCTAssertEqual(cached.visibleDinner(season: 9, episode: 99)?.mains, ["Tacos"])

        // Offline / HTTP 500 / malformed / empty payload all throw and leave cache intact.
        for bad in [
            offlineSource(url: RemoteCatalog.dinnersURL),
            remoteSource(url: RemoteCatalog.dinnersURL, status: 500, body: freshJSON),
            remoteSource(url: RemoteCatalog.dinnersURL, body: Data("not-json".utf8)),
            remoteSource(url: RemoteCatalog.dinnersURL, body: Data("[]".utf8))
        ] {
            do {
                _ = try await RemoteResourceRefresher.dinners(remote: bad, cache: cache).refresh()
                XCTFail("Expected refresh failure")
            } catch {
                // expected
            }
            let stillCached = try XCTUnwrap(LocalRemoteResource.loadSync(
                cache: cache, bundle: .main, resourceName: "dinners", decode: DinnersValidator.decodeValidated))
            XCTAssertEqual(stillCached.visibleDinner(season: 9, episode: 99)?.mains, ["Tacos"])
        }

        // Cache from a different app build is ignored and falls back to bundled dinners.json.
        let otherBuild = resourceCache(RemoteResourceCache.dinnersFileName, build: "25")
        let fallback = try XCTUnwrap(LocalRemoteResource.loadSync(
            cache: otherBuild, bundle: .main, resourceName: "dinners", decode: DinnersValidator.decodeValidated))
        XCTAssertNil(fallback.record(season: 9, episode: 99))
        XCTAssertNotNil(fallback.record(season: 4, episode: 34))
    }

    func testEnrichmentLiveFetchCachesAndRejectsUnsupportedSchema() async throws {
        let cache = resourceCache(RemoteResourceCache.enrichmentFileName)
        let freshJSON = Data("""
        {"schemaVersion":1,"count":1,"enrichment":{"live-movie-2026":{"synopsis":"Live synopsis.","tags":["cult-classic"],"confidence":"high"}}}
        """.utf8)
        let refresher = RemoteResourceRefresher.enrichment(
            remote: remoteSource(url: RemoteCatalog.enrichmentURL, body: freshJSON),
            cache: cache
        )

        let got = try await refresher.refresh()
        XCTAssertEqual(got.visibleEntry(forMovieID: "live-movie-2026")?.synopsis, "Live synopsis.")

        let cached = try XCTUnwrap(LocalRemoteResource.loadSync(
            cache: cache, bundle: .main, resourceName: "enrichment", decode: EnrichmentValidator.decodeValidated))
        XCTAssertEqual(cached.visibleTags(forMovieID: "live-movie-2026"), ["cult-classic"])

        // Unsupported schema version and empty map are rejected without clobbering cache.
        let badSchema = Data(#"{"schemaVersion":99,"count":1,"enrichment":{"a":{"synopsis":"x","tags":[],"confidence":"high"}}}"#.utf8)
        let emptyMap = Data(#"{"schemaVersion":1,"count":0,"enrichment":{}}"#.utf8)
        for body in [badSchema, emptyMap] {
            do {
                _ = try await RemoteResourceRefresher.enrichment(
                    remote: remoteSource(url: RemoteCatalog.enrichmentURL, body: body),
                    cache: cache
                ).refresh()
                XCTFail("Expected validation failure")
            } catch {
                // expected
            }
        }
        let stillCached = try XCTUnwrap(LocalRemoteResource.loadSync(
            cache: cache, bundle: .main, resourceName: "enrichment", decode: EnrichmentValidator.decodeValidated))
        XCTAssertNotNil(stillCached.visibleEntry(forMovieID: "live-movie-2026"))
    }

    @MainActor
    func testDinnerAndEnrichmentStoresUpdateReactivelyAndFallbackGracefully() async throws {
        let dCache = resourceCache(RemoteResourceCache.dinnersFileName)
        let dFresh = Data("""
        [{"episode_id":"S08E01","season":8,"episode":1,"title":"Fresh","status":"found","mains":["Pizza"],"sides":[],"dessert":[]}]
        """.utf8)
        let dStore = DinnerCatalogStore(
            cache: dCache,
            refresher: .dinners(remote: remoteSource(url: RemoteCatalog.dinnersURL, body: dFresh), cache: dCache),
            bundle: .main
        )
        // Starts with bundled fallback.
        XCTAssertNotNil(dStore.catalog.record(season: 4, episode: 34))
        XCTAssertNil(dStore.catalog.record(season: 8, episode: 1))

        await dStore.refresh(force: true)
        XCTAssertEqual(dStore.catalog.visibleDinner(season: 8, episode: 1)?.mains, ["Pizza"])

        // Failing store keeps bundled data without blanking.
        let offlineDStore = DinnerCatalogStore(
            cache: nil,
            refresher: .dinners(remote: offlineSource(url: RemoteCatalog.dinnersURL), cache: nil),
            bundle: .main
        )
        let initialCount = offlineDStore.catalog.records.count
        await offlineDStore.refresh(force: true)
        XCTAssertEqual(offlineDStore.catalog.records.count, initialCount)

        let eCache = resourceCache(RemoteResourceCache.enrichmentFileName)
        let eFresh = Data("""
        {"schemaVersion":1,"count":1,"enrichment":{"fresh-film-2026":{"synopsis":"Brand new.","tags":["noir"],"confidence":"high"}}}
        """.utf8)
        let eStore = EnrichmentCatalogStore(
            cache: eCache,
            refresher: .enrichment(remote: remoteSource(url: RemoteCatalog.enrichmentURL, body: eFresh), cache: eCache),
            bundle: .main
        )
        XCTAssertNotNil(eStore.catalog.visibleEntry(forMovieID: "the-outsiders-1983"))
        await eStore.refresh(force: true)
        XCTAssertEqual(eStore.catalog.visibleEntry(forMovieID: "fresh-film-2026")?.synopsis, "Brand new.")
    }

    @MainActor
    func testCommunityServiceRefreshesLivePollsAndFallsBack() async throws {
        let pCache = resourceCache(RemoteResourceCache.pollsFileName)
        let pFresh = Data("""
        {"polls":[{"episodeGuid":"Buzzsprout-777","question":"Best snack?","options":["Popcorn","Nachos"],"id":"ep777.snack"}]}
        """.utf8)
        let suite = "mrt-polls-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let service = CommunityService(
            store: InMemoryCommunityStore(currentUser: "test-user"),
            defaults: defaults,
            bundle: .main,
            pollsCache: pCache,
            pollsRefresher: .polls(remote: remoteSource(url: RemoteCatalog.pollsURL, body: pFresh), cache: pCache)
        )
        XCTAssertNil(service.pollOverrides?.entry(forEpisode: "Buzzsprout-777"))

        await service.refreshRemotePolls(force: true)
        XCTAssertEqual(service.pollOverrides?.entry(forEpisode: "Buzzsprout-777")?.question, "Best snack?")
        XCTAssertEqual(service.poll(forEpisode: "Buzzsprout-777", show: .mrt).question, "Best snack?")

        // Next launch offline reads the cached polls override.
        let reloaded = CommunityService(
            store: InMemoryCommunityStore(currentUser: "test-user"),
            defaults: defaults,
            bundle: .main,
            pollsCache: pCache,
            pollsRefresher: .polls(remote: offlineSource(url: RemoteCatalog.pollsURL), cache: pCache)
        )
        XCTAssertEqual(reloaded.poll(forEpisode: "Buzzsprout-777", show: .mrt).question, "Best snack?")
        await reloaded.refreshRemotePolls(force: true)
        XCTAssertEqual(reloaded.poll(forEpisode: "Buzzsprout-777", show: .mrt).question, "Best snack?")
    }
}
