import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore

/// Entities, queries, intent decisions, and the Siri-spin handoff.
/// No Siri session and no network: stores are in memory or a temp file.
@MainActor
final class AppIntentsTests: XCTestCase {
    private var catalog: MovieCatalog!
    private var devil: Movie!
    private var plain: Movie!

    override func setUp() {
        super.setUp()
        let loaded = Self.makeCatalog()
        catalog = loaded
        devil = loaded.movie(withId: "the-devils-rain-1975")
        plain = loaded.movie(withId: "no-stream")
        IntentRuntime.reset()
        IntentRuntime.opensApp = false
        IntentRuntime.catalog = { loaded }
        AppRouter.shared.pendingURL = nil
        AppRouter.shared.pendingSpin = nil
    }

    override func tearDown() {
        IntentRuntime.reset()
        AppRouter.shared.pendingURL = nil
        AppRouter.shared.pendingSpin = nil
        super.tearDown()
    }

    // MARK: Entities and queries

    func testQueryResolvesByTitleYearAndGenreAndFailsCleanly() async throws {
        // Don't read the on-disk episode cache; this test stubs episodes later.
        IntentRuntime.episodes = { [] }
        let query = MovieEntityQuery()
        let rain = try await query.entities(matching: "devils rain")
        XCTAssertEqual(rain.map(\.id), ["the-devils-rain-1975"])
        XCTAssertEqual(rain.first?.subtitle, "1975 · Horror")

        let both = try await query.entities(matching: "The Thing")
        XCTAssertEqual(Set(both.map(\.id)), ["the-thing-1982", "the-thing-2011"])
        let one = try await query.entities(matching: "The Thing 1982")
        XCTAssertEqual(one.map(\.id), ["the-thing-1982"])

        let drama = try await query.entities(matching: "Drama")
        XCTAssertEqual(drama.map(\.id), ["no-stream"])
        let cult = try await query.entities(matching: "Cult")
        XCTAssertTrue(cult.map(\.id).contains("the-devils-rain-1975"))

        let missing = try await query.entities(for: ["no-such-movie", "the-thing-1982"])
        XCTAssertEqual(missing.map(\.id), ["the-thing-1982"])
        let none = try await query.entities(matching: "zzzz-not-a-movie")
        XCTAssertTrue(none.isEmpty)

        let episodes = [
            PodcastEpisode(guid: "Buzzsprout-1", title: "The Devil's Rain", pubDate: Date(timeIntervalSince1970: 10), season: 4, episode: 39),
            PodcastEpisode(guid: "other", title: "Something Else"),
        ]
        IntentRuntime.episodes = { episodes }
        let episodeQuery = EpisodeEntityQuery()
        let found = try await episodeQuery.entities(matching: "devil")
        XCTAssertEqual(found.map(\.id), ["Buzzsprout-1"])
        let missingEpisodes = try await episodeQuery.entities(for: ["missing-guid"])
        XCTAssertTrue(missingEpisodes.isEmpty)
        let withLabel = MovieEntity(movie: devil, catalog: catalog, episodesByGUID: ["Buzzsprout-20099500": episodes[0]])
        XCTAssertEqual(withLabel.subtitle, "1975 · Horror · S4E39")
    }

    func testSpotlightRecordsAreThePublicCatalogOnly() {
        var ratings = PersonalRatings()
        ratings.setStatus(.wantToWatch, for: devil.id)
        ratings.setHalfStars(9, for: devil.id)
        XCTAssertEqual(ratings.status(for: devil.id), .watched, "rating implies watched; the index must ignore that")
        XCTAssertEqual(ratings.halfStars(for: devil.id), 9)

        let records = SpotlightDonation.movieRecords(catalog: catalog, episodes: [])
        XCTAssertEqual(Set(records.map(\.id)), Set(catalog.movies.map(\.id)))
        for record in records {
            let blob = record.indexedText.lowercased()
            XCTAssertFalse(blob.contains("want to watch"), record.indexedText)
            XCTAssertFalse(blob.contains("watched"), record.indexedText)
            XCTAssertFalse(blob.contains("halfstar"), record.indexedText)
            XCTAssertFalse(blob.contains("your rating"), record.indexedText)
            XCTAssertFalse(record.keywords.contains("9"))
        }
        let episode = PodcastEpisode(
            guid: "Buzzsprout-20099500", title: "The Devil's Rain",
            season: 4, episode: 39,
            summary: "A private-sounding summary that is still public RSS, and not a rating."
        )
        let episodeRecord = SpotlightDonation.episodeRecords([episode])[0]
        XCTAssertEqual(episodeRecord.title, "The Devil's Rain")
        XCTAssertFalse(episodeRecord.indexedText.contains("private-sounding"))
        XCTAssertEqual(episodeRecord.keywords.first, "S4E39")
    }

    // MARK: Watchlist

    func testWatchlistAddAndMarkWatchedDoNotInventARating() {
        var ratings = PersonalRatings()
        ratings.setStatus(.wantToWatch, for: devil.id)
        ratings.setStatus(.watched, for: "the-thing-1982")
        ratings.setHalfStars(8, for: "the-thing-2011")
        let listed = WatchlistReading.wantToWatch(in: ratings, catalog: catalog)
        XCTAssertEqual(listed.map(\.id), [devil.id])
        XCTAssertTrue(WatchlistReading.speech(for: listed).contains(devil.title))
        XCTAssertEqual(WatchlistReading.speech(for: []), "Your watchlist is empty.")

        let stars = ratings.halfStars(for: "the-thing-2011")
        WatchlistEditing.add(movieID: "the-thing-2011", ratings: &ratings)
        XCTAssertEqual(ratings.status(for: "the-thing-2011"), .wantToWatch)
        XCTAssertEqual(ratings.halfStars(for: "the-thing-2011"), stars)

        WatchlistEditing.markWatched(movieID: devil.id, ratings: &ratings)
        XCTAssertEqual(ratings.status(for: devil.id), .watched)
        XCTAssertNil(ratings.halfStars(for: devil.id))
        XCTAssertNil(ratings.rating(for: devil.id))
        // the-thing-2011 was added to the watchlist above and stays there.
        XCTAssertEqual(WatchlistReading.wantToWatch(in: ratings, catalog: catalog).map(\.id), ["the-thing-2011"])
    }

    func testAddAndMarkWatchedPerformWriteTheStore() async throws {
        let store = makeRatingsStore()
        IntentRuntime.ratings = { store }
        store.setHalfStars(7, for: devil.id)
        let add = AddToWatchlistIntent()
        add.movie = MovieEntity(movie: devil, catalog: catalog)
        _ = try await add.perform()
        XCTAssertEqual(store.status(for: devil.id), .wantToWatch)
        XCTAssertEqual(store.halfStars(for: devil.id), 7)

        let mark = MarkWatchedIntent()
        mark.movie = MovieEntity(movie: plain, catalog: catalog)
        _ = try await mark.perform()
        XCTAssertEqual(store.status(for: plain.id), .watched)
        XCTAssertNil(store.halfStars(for: plain.id))

        store.setStatus(.watched, for: "the-thing-1982")
        let shown = ShowWatchlistIntent()
        _ = try await shown.perform()
        XCTAssertEqual(store.status(for: devil.id), .wantToWatch)
        XCTAssertEqual(store.status(for: "the-thing-1982"), .watched)
    }

    // MARK: Where to watch and providers

    func testWhereToWatchMatchesDisplayAndFavorsMyServices() {
        let empty = WhereToWatchSpeech.line(for: plain, services: MyServices())
        XCTAssertTrue(empty.spoken.contains(WhereToWatchDisplay.emptyMessage))
        XCTAssertTrue(empty.providerNames.isEmpty)
        XCTAssertTrue(WhereToWatchDisplay(movie: plain).showsEmptyMessage)

        let all = WhereToWatchSpeech.line(for: devil, services: MyServices())
        XCTAssertEqual(all.providerNames, ["Shudder", "Netflix"])
        XCTAssertTrue(all.spoken.contains("Shudder"))

        let mine = WhereToWatchSpeech.line(for: devil, services: MyServices(ids: [99]))
        XCTAssertEqual(mine.providerNames.first, "Shudder")
        XCTAssertTrue(mine.providerNames.contains("Netflix"))
        XCTAssertTrue(mine.spoken.contains("your service"))
    }

    func testWhereToWatchPerformDoesNotNavigate() async throws {
        let defaults = UserDefaults(suiteName: "mrt.intent.tests.\(UUID().uuidString)")!
        defaults.set("99", forKey: MyServices.storageKey)
        IntentRuntime.defaults = { defaults }
        let intent = WhereToWatchIntent()
        intent.movie = MovieEntity(movie: devil, catalog: catalog)
        _ = try await intent.perform()
        XCTAssertNil(AppRouter.shared.pendingURL)
    }

    func testOpenOnProviderUsesProviderLaunchingURLs() async throws {
        var opened: [URL] = []
        IntentRuntime.canOpenURL = { _ in false }
        IntentRuntime.openURL = { url in
            opened.append(url)
            return true
        }
        let intent = OpenOnProviderIntent()
        intent.movie = MovieEntity(movie: devil, catalog: catalog)
        intent.provider = .netflix
        _ = try await intent.perform()

        let expected = ProviderLaunching.destination(
            for: StreamingInfo.Provider(id: 8, name: "Netflix"), movie: devil
        ).attempts { _ in false }
        XCTAssertEqual(opened, [try XCTUnwrap(expected.first)])
        XCTAssertEqual(opened.first?.scheme, "https")

        opened.removeAll()
        IntentRuntime.canOpenURL = { $0.scheme == "nflx" }
        intent.movie = MovieEntity(movie: plain, catalog: catalog)
        _ = try await intent.perform()
        let emptyProviders = ProviderOpenPlan.choice(for: .netflix, movie: plain, canOpen: { $0.scheme == "nflx" })
        XCTAssertEqual(opened.first, emptyProviders.urls.first)
        XCTAssertEqual(opened.first?.scheme, "nflx")
        XCTAssertFalse(emptyProviders.urls.isEmpty, "a mapped provider still has a URL when the movie lists none")
    }

    func testOpenMovieRoutesAndRejectsAnUnknownId() async throws {
        let intent = OpenMovieIntent()
        intent.movie = MovieEntity(movie: devil, catalog: catalog)
        _ = try await intent.perform()
        XCTAssertEqual(AppRouter.shared.pendingURL, DeepLink.movie(id: devil.id).url)

        let missing = OpenMovieIntent()
        missing.movie = MovieEntity(id: "nope", title: "Nope", year: 1999, genre: "G", categoryNames: [], episodeLabel: nil)
        do {
            _ = try await missing.perform()
            XCTFail("unknown id should fail")
        } catch let error as IntentError {
            XCTAssertEqual(error, .unknownMovie)
        }
    }

    // MARK: Latest episode

    func testLatestEpisodeEmptyCacheIsATypedErrorAndOffersToOpen() async throws {
        IntentRuntime.episodes = { [] }
        do {
            _ = try LatestEpisodeLogic.pick(episodes: [], trackIDs: [:])
            XCTFail("empty cache")
        } catch let error as LatestEpisodeFailure {
            XCTAssertEqual(error, .emptyCache)
        }
        _ = try await LatestEpisodeIntent().perform()
        XCTAssertNil(AppRouter.shared.pendingURL, "empty cache does not navigate; the snippet offers to open")
    }

    func testLatestEpisodeOpensThePageAndListenUsesAppleLinks() async throws {
        let episode = PodcastEpisode(
            guid: "Buzzsprout-20099500", title: "The Devil's Rain",
            pubDate: Date(timeIntervalSince1970: 1_700_000_000), season: 4, episode: 39
        )
        IntentRuntime.episodes = { [episode] }
        IntentRuntime.appleTrackIDs = { ["Buzzsprout-20099500": 55] }
        _ = try await LatestEpisodeIntent().perform()
        XCTAssertEqual(AppRouter.shared.pendingURL, DeepLink.episode(guid: episode.guid).url)

        let exact = try LatestEpisodeLogic.pick(episodes: [episode], trackIDs: ["Buzzsprout-20099500": 55])
        XCTAssertTrue(exact.isExactEpisode)
        XCTAssertEqual(exact.listenURL?.absoluteString, "https://podcasts.apple.com/us/podcast/id1666123849?i=55")
        XCTAssertTrue(exact.speech.contains("The Devil's Rain"))
        XCTAssertTrue(exact.speech.contains("S4E39"))
        let show = try LatestEpisodeLogic.pick(episodes: [episode], trackIDs: [:])
        XCTAssertFalse(show.isExactEpisode)
        XCTAssertEqual(show.listenURL, ShowInfo.mrt.applePodcastsURL)

        var opened: [URL] = []
        IntentRuntime.openURL = { url in
            opened.append(url)
            return true
        }
        _ = try await ListenInPodcastsIntent(episodeGUID: episode.guid).perform()
        XCTAssertEqual(opened, [try XCTUnwrap(exact.listenURL)])
    }

    // MARK: Find (1.1 search)

    func testFindQueriesUseTheSharedMatcher() async throws {
        let episode = PodcastEpisode(
            guid: "Buzzsprout-20099500", title: "Satan in the Desert",
            pubDate: Date(timeIntervalSince1970: 1_700_000_000), season: 4, episode: 39
        )
        IntentRuntime.episodes = { [episode] }
        let movies = MovieEntityQuery()
        let bySE = try await movies.entities(matching: "S4E39")
        XCTAssertEqual(bySE.map(\.id), [devil.id])
        let spoken = try await movies.entities(matching: "season 4 episode 39")
        XCTAssertEqual(spoken.map(\.id), [devil.id])
        let curly = try await movies.entities(matching: "DEVIL’S RAIN 1975")
        XCTAssertEqual(curly.map(\.id), [devil.id])
        let things = try await movies.entities(matching: "thing")
        XCTAssertEqual(things.map(\.id), ["the-thing-1982", "the-thing-2011"])
        let provider = try await movies.entities(matching: "shudder")
        XCTAssertEqual(provider.map(\.id), [devil.id], "provider names are a secondary match")
        let blank = try await movies.entities(matching: "   ")
        XCTAssertTrue(blank.isEmpty)

        let episodes = EpisodeEntityQuery()
        let episodeBySE = try await episodes.entities(matching: "s4e39")
        XCTAssertEqual(episodeBySE.map(\.id), [episode.guid])
        let byMovie = try await episodes.entities(matching: "devils rain")
        XCTAssertEqual(byMovie.map(\.id), [episode.guid], "the linked movie title finds the episode")
        let none = try await episodes.entities(matching: "S1E1")
        XCTAssertTrue(none.isEmpty)
    }


    func testFindMovieKeepsOnlyBestRankedHits() {
        let horror = RouletteCategory(
            id: "cat-horror", name: "Horror", colorHex: "#C25B5E",
            movieIds: ["the-thing-1982", "the-thing-2011", "the-fly-1958"]
        )
        let thingflix = StreamingInfo.Provider(id: 1, name: "Thingflix")
        let catalog = MovieCatalog(categories: [horror], movies: [
            Movie(id: "the-thing-1982", title: "The Thing", year: 1982, genre: "Horror", categories: ["cat-horror"]),
            Movie(id: "the-thing-2011", title: "The Thing", year: 2011, genre: "Horror", categories: ["cat-horror"]),
            Movie(id: "the-fly-1958", title: "The Fly", year: 1958, genre: "Horror", categories: ["cat-horror"]),
            Movie(id: "a-curious-thing-1990", title: "A Curious Thing", year: 1990, genre: "Drama", categories: []),
            Movie(id: "other-1999", title: "Other Film", year: 1999, genre: "Drama", categories: [],
                  streaming: StreamingInfo(stream: [thingflix])),
        ])
        let ids = MovieEntityLookup.matching("the thing", in: catalog).map(\.id)
        XCTAssertEqual(ids, ["the-thing-1982", "the-thing-2011"],
                       "Find keeps only the best rank; weaker title-word and provider hits stay out")
        XCTAssertEqual(
            CatalogSearch.movies(catalog.movies, matching: "the thing", catalog: catalog).map(\.movie.id),
            ["the-thing-1982", "the-thing-2011", "a-curious-thing-1990", "other-1999"],
            "the list matcher still returns weaker ranks"
        )
    }

    func testFindMovieShowsTheResultWithoutNavigating() async throws {
        let episode = PodcastEpisode(
            guid: "Buzzsprout-20099500", title: "The Devil's Rain",
            pubDate: Date(timeIntervalSince1970: 1_700_000_000), season: 4, episode: 39
        )
        IntentRuntime.episodes = { [episode] }
        let intent = FindMovieIntent()
        intent.movie = MovieEntity(movie: devil, catalog: catalog)
        _ = try await intent.perform()
        XCTAssertNil(AppRouter.shared.pendingURL, "Find shows the result in Siri; it does not open the app")
        XCTAssertFalse(FindMovieIntent.openAppWhenRun)

        let found = FindResult.movie(devil, catalog: catalog, episodes: [episode])
        XCTAssertEqual(found.speech, "Found The Devil's Rain, from 1975, Horror. Discussed in S4E39.")
        XCTAssertEqual(found.movieID, devil.id)
        XCTAssertEqual(found.episodeGUID, episode.guid)
        let uncached = FindResult.movie(plain, catalog: catalog, episodes: [])
        XCTAssertEqual(uncached.speech, "Found Quiet Title, from 1999, Drama.")
        XCTAssertNil(uncached.episodeGUID)

        let missing = FindMovieIntent()
        missing.movie = MovieEntity(id: "nope", title: "Nope", year: 1999, genre: "G", categoryNames: [], episodeLabel: nil)
        do {
            _ = try await missing.perform()
            XCTFail("unknown id should fail")
        } catch let error as IntentError {
            XCTAssertEqual(error, .unknownMovie)
        }
    }

    func testFindEpisodeSpeaksAndItsOpenButtonRoutes() async throws {
        let episode = PodcastEpisode(guid: "Buzzsprout-20099500", title: "Satan in the Desert", season: 4, episode: 39)
        IntentRuntime.episodes = { [episode] }
        let intent = FindEpisodeIntent()
        intent.episode = EpisodeEntity(episode: episode)
        _ = try await intent.perform()
        XCTAssertNil(AppRouter.shared.pendingURL)
        XCTAssertFalse(FindEpisodeIntent.openAppWhenRun)

        let found = FindResult.episode(episode, catalog: catalog)
        XCTAssertEqual(found.speech, "Found Satan in the Desert, S4E39. It covers The Devil's Rain.")
        XCTAssertEqual(found.movieID, devil.id)
        XCTAssertEqual(found.episodeGUID, episode.guid)

        _ = try await OpenFoundEpisodeIntent(episodeGUID: episode.guid).perform()
        XCTAssertEqual(AppRouter.shared.pendingURL, DeepLink.episode(guid: episode.guid).url)

        IntentRuntime.episodes = { [] }
        do {
            _ = try await intent.perform()
            XCTFail("an episode that left the cache is a typed error")
        } catch let error as IntentError {
            XCTAssertEqual(error, .noEpisodes)
        }
    }

    // MARK: Spin handoff

    func testSpinRecordsHistoryOnceAndHandsOffTheSameResult() async throws {
        let history = SpinHistoryStore(fileStore: nil)
        IntentRuntime.history = { history }
        let router = AppRouter.shared
        IntentRuntime.router = { router }
        _ = try await SpinMovieRouletteIntent().perform()
        XCTAssertEqual(history.results.count, 1)
        let saved = try XCTUnwrap(history.results.first)
        let pending = try XCTUnwrap(router.pendingSpin)
        XCTAssertEqual(pending.movieID, saved.movieId)
        XCTAssertEqual(pending.creditedCategoryID, saved.categoryId)
        XCTAssertEqual(pending.resultID, saved.id)
        XCTAssertEqual(router.pendingURL, DeepLink.spin.url)
        XCTAssertFalse(SpinMovieRouletteIntent.openAppWhenRun)

        let data = try JSONEncoder().encode(catalog)
        let model = RouletteViewModel(catalogSource: DataCatalogSource(data: data), history: history)
        await model.load()
        XCTAssertTrue(model.installHandedOffReveal(pending))
        XCTAssertEqual(history.results.count, 1, "the wheel must not record the Siri spin again")
        XCTAssertEqual(model.reveal?.movie.id, pending.movieID)
        XCTAssertEqual(model.reveal?.id, pending.resultID)
        XCTAssertEqual(model.reveal?.isJackpot, pending.isJackpot)
    }

    /// The Control Center "Spin" control: opens the app, hidden from Shortcuts, and spins exactly
    /// like "Spin Movie Roulette" (one history row, the same result handed to the wheel).
    func testSpinControlIntentOpensTheAppAndSpinsOnce() async throws {
        XCTAssertTrue(SpinControlIntent.openAppWhenRun)
        XCTAssertFalse(SpinControlIntent.isDiscoverable)
        XCTAssertEqual(String(localized: SpinControlIntent.title), "Spin Control")
        XCTAssertNotEqual(String(localized: SpinControlIntent.title), String(localized: SpinMovieRouletteIntent.title))
        let history = SpinHistoryStore(fileStore: nil)
        IntentRuntime.history = { history }
        let router = AppRouter.shared
        IntentRuntime.router = { router }
        _ = try await SpinControlIntent().perform()
        XCTAssertEqual(history.results.count, 1)
        let saved = try XCTUnwrap(history.results.first)
        let pending = try XCTUnwrap(router.pendingSpin)
        XCTAssertEqual(pending.movieID, saved.movieId)
        XCTAssertEqual(pending.resultID, saved.id)
        XCTAssertEqual(router.pendingURL, DeepLink.spin.url)
    }

    func testHandedOffWheelLandsOnTheRequestedSegment() throws {
        let even = WheelGeometry(segmentCount: 4)
        for index in 0..<4 {
            let target = try XCTUnwrap(even.targetRotation(landingOn: index, from: 20, fullTurns: 5))
            XCTAssertEqual(even.segmentIndex(forRotation: target), index)
            XCTAssertGreaterThan(target, 20)
        }
        let weighted = WheelGeometry(weights: [1, 3])
        for index in 0..<2 {
            let target = try XCTUnwrap(weighted.targetRotation(landingOn: index, from: -15, fullTurns: 3))
            XCTAssertEqual(weighted.segmentIndex(forRotation: target), index)
        }
        XCTAssertNil(even.targetRotation(landingOn: 9, from: 0, fullTurns: 2))
        XCTAssertNil(even.targetRotation(landingOn: 0, from: .nan, fullTurns: 2))
    }

    func testSpinAndEpisodeRoutes() throws {
        XCTAssertEqual(DeepLink(url: try XCTUnwrap(URL(string: "mrt://spin"))), .spin)
        XCTAssertEqual(DeepLink(url: DeepLink.episodes.url), .episodes)
        XCTAssertNil(DeepLink(url: try XCTUnwrap(URL(string: "mrt://nope"))))
    }

    func testShowWatchlistPerformSpeaksTheListWithoutNavigating() async throws {
        let store = makeRatingsStore()
        IntentRuntime.ratings = { store }
        store.edit { ratings in
            WatchlistEditing.add(movieID: devil.id, ratings: &ratings)
        }
        _ = try await ShowWatchlistIntent().perform()
        XCTAssertNil(AppRouter.shared.pendingURL)
        XCTAssertFalse(ShowWatchlistIntent.openAppWhenRun)
        XCTAssertTrue(WatchlistReading.speech(for: [devil]).contains(devil.title))
    }

    func testOpenSpunMovieAndEpisodesTabRouteIntoTheApp() async throws {
        _ = try await OpenSpunMovieIntent(movieID: devil.id).perform()
        XCTAssertEqual(AppRouter.shared.pendingURL, DeepLink.movie(id: devil.id).url)
        XCTAssertTrue(OpenSpunMovieIntent.openAppWhenRun)

        AppRouter.shared.pendingURL = nil
        _ = try await OpenEpisodesTabIntent().perform()
        XCTAssertEqual(AppRouter.shared.pendingURL, DeepLink.episodes.url)
        XCTAssertTrue(OpenEpisodesTabIntent.openAppWhenRun)
        XCTAssertFalse(OpenEpisodesTabIntent.isDiscoverable)
    }

    // MARK: Fixtures

    private func makeRatingsStore() -> PersonalRatingsStore {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrt-intent-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("personal-ratings.json")
        return PersonalRatingsStore(fileStore: PersonalRatingsFileStore(fileURL: url))
    }

    private static func makeCatalog() -> MovieCatalog {
        let horror = RouletteCategory(
            id: "cat-horror", name: "Horror", colorHex: "#C25B5E",
            movieIds: ["the-devils-rain-1975", "the-thing-1982", "the-thing-2011"]
        )
        let cult = RouletteCategory(
            id: "cat-cult", name: "Cult", colorHex: "#8670AE",
            movieIds: ["the-devils-rain-1975", "no-stream"]
        )
        let shudder = StreamingInfo.Provider(id: 99, name: "Shudder")
        let netflix = StreamingInfo.Provider(id: 8, name: "Netflix")
        let devil = Movie(
            id: "the-devils-rain-1975", title: "The Devil's Rain", year: 1975, genre: "Horror",
            categories: ["cat-horror", "cat-cult"], episodeIds: ["Buzzsprout-20099500"],
            episodeTitle: "The Devil's Rain",
            streaming: StreamingInfo(stream: [shudder, netflix])
        )
        let thing82 = Movie(id: "the-thing-1982", title: "The Thing", year: 1982, genre: "Horror", categories: ["cat-horror"])
        let thing11 = Movie(id: "the-thing-2011", title: "The Thing", year: 2011, genre: "Horror", categories: ["cat-horror"])
        let plain = Movie(id: "no-stream", title: "Quiet Title", year: 1999, genre: "Drama", categories: ["cat-cult"])
        return MovieCatalog(categories: [horror, cult], movies: [devil, thing82, thing11, plain])
    }
}
