import XCTest
import MRTCore
@testable import MovieRouletteTuesday

final class EpisodePlaybackRateTests: XCTestCase {
    func testCycleOrderAndLabels() {
        XCTAssertEqual(EpisodePlaybackRate.next(after: 1.0), 1.25)
        XCTAssertEqual(EpisodePlaybackRate.next(after: 1.25), 1.5)
        XCTAssertEqual(EpisodePlaybackRate.next(after: 1.5), 2.0)
        XCTAssertEqual(EpisodePlaybackRate.next(after: 2.0), 1.0)
        XCTAssertEqual(EpisodePlaybackRate.label(for: 1.0), "1×")
        XCTAssertEqual(EpisodePlaybackRate.label(for: 1.25), "1.25×")
        XCTAssertEqual(EpisodePlaybackRate.label(for: 1.5), "1.5×")
        XCTAssertEqual(EpisodePlaybackRate.label(for: 2.0), "2×")
    }

    func testNormalizedFallsBackToDefaultForUnknownRates() {
        XCTAssertEqual(EpisodePlaybackRate.normalized(1.25), 1.25)
        XCTAssertEqual(EpisodePlaybackRate.normalized(3.0), 1.0)
        XCTAssertEqual(EpisodePlaybackRate.normalized(.nan), 1.0)
        XCTAssertEqual(EpisodePlaybackRate.normalized(0), 1.0)
    }

    func testNowPlayingRateIsZeroWhenPausedAndSpeedWhenPlaying() {
        XCTAssertEqual(EpisodePlaybackRate.nowPlayingRate(isPlaying: false, speed: 1.5), 0)
        XCTAssertEqual(EpisodePlaybackRate.nowPlayingRate(isPlaying: true, speed: 1.5), 1.5)
        XCTAssertEqual(EpisodePlaybackRate.nowPlayingRate(isPlaying: true, speed: 9), 1.0)
    }

    func testPersistenceAcrossUserDefaultsInstances() throws {
        let suite = "mrt.episode.rate.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)

        XCTAssertEqual(EpisodePlaybackRate.load(from: defaults), 1.0)
        EpisodePlaybackRate.save(1.5, to: defaults)

        let reloaded = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(EpisodePlaybackRate.load(from: reloaded), 1.5)
        defaults.removePersistentDomain(forName: suite)
    }
}

final class EpisodeResumeStoreTests: XCTestCase {
    private func makeStore() throws -> (EpisodeResumeStore, UserDefaults, String) {
        let suite = "mrt.episode.resume.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return (EpisodeResumeStore(defaults: defaults), defaults, suite)
    }

    func testSaveLookupAndClear() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertNil(store.resumePosition(for: "ep-1", duration: 1800))
        XCTAssertTrue(store.save(episodeID: "ep-1", position: 240, duration: 1800, force: true))
        XCTAssertEqual(store.resumePosition(for: "ep-1", duration: 1800), 240)

        store.clear(episodeID: "ep-1")
        XCTAssertNil(store.resumePosition(for: "ep-1", duration: 1800))
        XCTAssertEqual(store.storedCount(), 0)
    }

    func testPersistenceAcrossStoreInstances() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        store.save(episodeID: "ep-keep", position: 90, duration: 600, force: true)
        let reloaded = EpisodeResumeStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        XCTAssertEqual(reloaded.resumePosition(for: "ep-keep", duration: 600), 90)
    }

    func testThrottledWritesSkipUntilIntervalUnlessForced() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(store.save(episodeID: "ep-1", position: 10, duration: 600, now: start, force: false))
        XCTAssertFalse(store.save(episodeID: "ep-1", position: 12, duration: 600, now: start.addingTimeInterval(2), force: false))
        XCTAssertEqual(store.position(for: "ep-1"), 10)

        XCTAssertTrue(store.save(episodeID: "ep-1", position: 12, duration: 600, now: start.addingTimeInterval(2), force: true))
        XCTAssertEqual(store.position(for: "ep-1"), 12)

        XCTAssertTrue(store.save(episodeID: "ep-1", position: 20, duration: 600, now: start.addingTimeInterval(8), force: false))
        XCTAssertEqual(store.position(for: "ep-1"), 20)
    }

    func testResumeClampsInsideDuration() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        store.save(episodeID: "ep-1", position: 50, duration: 200, force: true)
        XCTAssertEqual(store.resumePosition(for: "ep-1", duration: 120), 50)
        XCTAssertEqual(EpisodeResumeStore.clampedResumePosition(-8, duration: 100), 0)
        XCTAssertEqual(EpisodeResumeStore.clampedResumePosition(150, duration: 100), 99.999, accuracy: 0.0001)
    }

    func testFinishedAtNinetyFivePercentOrLastThirtySecondsIsCleared() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertTrue(EpisodeResumeStore.isFinished(position: 950, duration: 1000))
        XCTAssertTrue(EpisodeResumeStore.isFinished(position: 975, duration: 1000))
        XCTAssertFalse(EpisodeResumeStore.isFinished(position: 100, duration: 1000))
        XCTAssertFalse(EpisodeResumeStore.isFinished(position: 10, duration: 20), "Short episodes should not finish just because they are under 30s")

        store.save(episodeID: "ep-long", position: 200, duration: 1000, force: true)
        store.save(episodeID: "ep-long", position: 960, duration: 1000, force: true)
        XCTAssertNil(store.resumePosition(for: "ep-long", duration: 1000))

        store.save(episodeID: "ep-tail", position: 200, duration: 1000, force: true)
        store.save(episodeID: "ep-tail", position: 975, duration: 1000, force: true)
        XCTAssertNil(store.position(for: "ep-tail"))
    }

    func testStoreStaysBoundedByDroppingOldestEntries() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        let start = Date(timeIntervalSince1970: 5_000)
        for index in 0..<(EpisodeResumeStore.maxEntries + 5) {
            store.save(
                episodeID: "ep-\(index)",
                position: 30,
                duration: 600,
                now: start.addingTimeInterval(TimeInterval(index)),
                force: true
            )
        }
        XCTAssertEqual(store.storedCount(), EpisodeResumeStore.maxEntries)
        XCTAssertNil(store.position(for: "ep-0"))
        XCTAssertEqual(store.position(for: "ep-\(EpisodeResumeStore.maxEntries + 4)"), 30)
    }
}

final class MovieEpisodePlaybackTests: XCTestCase {
    private let audio = URL(string: "https://www.buzzsprout.com/2117292/1.mp3")

    func testPrimaryPlayableEpisodeUsesFirstCatalogIdWithAudio() {
        let movie = Movie(
            id: "m1",
            title: "Double Feature",
            year: 1999,
            genre: "Drama",
            episodeIds: ["missing", "no-audio", "ep-primary", "ep-second"]
        )
        let episodes: [String: PodcastEpisode] = [
            "no-audio": PodcastEpisode(guid: "no-audio", title: "No Audio"),
            "ep-primary": PodcastEpisode(guid: "ep-primary", title: "Primary", audioURL: audio, duration: 1200),
            "ep-second": PodcastEpisode(guid: "ep-second", title: "Second", audioURL: audio, duration: 900),
        ]

        let playable = MovieEpisodePlayback.playableEpisodes(for: movie, episodesByGUID: episodes)
        XCTAssertEqual(playable.map(\.guid), ["ep-primary", "ep-second"])
        XCTAssertEqual(MovieEpisodePlayback.primaryPlayableEpisode(for: movie, episodesByGUID: episodes)?.guid, "ep-primary")
    }

    func testMovieWithoutPlayableEpisodeReturnsNil() {
        let movie = Movie(id: "m2", title: "Unplayed", year: 2001, genre: "Drama", episodeIds: ["ghost"])
        XCTAssertNil(MovieEpisodePlayback.primaryPlayableEpisode(for: movie, episodesByGUID: [:]))
        XCTAssertTrue(MovieEpisodePlayback.playableEpisodes(for: movie, episodesByGUID: [:]).isEmpty)
    }
}

@MainActor
final class EpisodeAudioPlayerEnhancementTests: XCTestCase {
    private let ep1 = PodcastEpisode(
        guid: "Buzzsprout-2001",
        title: "Episode One",
        audioURL: URL(string: "https://www.buzzsprout.com/2117292/2001.mp3"),
        duration: 1800
    )
    private let ep2 = PodcastEpisode(
        guid: "Buzzsprout-2002",
        title: "Episode Two",
        audioURL: URL(string: "https://www.buzzsprout.com/2117292/2002.mp3"),
        duration: 2400
    )

    private func makeDefaults() throws -> UserDefaults {
        let suite = "mrt.episode.player.enhancement.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testCyclePlaybackRatePersistsAndSyncsNowPlaying() throws {
        let defaults = try makeDefaults()
        let engine = MockEpisodeAudioEngine()
        let player = EpisodeAudioPlayer(engine: engine, defaults: defaults)

        XCTAssertEqual(player.playbackRate, 1.0)
        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)
        XCTAssertEqual(engine.lastNowPlayingRate, 1.0)

        player.cyclePlaybackRate()
        XCTAssertEqual(player.playbackRate, 1.25)
        XCTAssertEqual(engine.lastSetRate, 1.25)
        XCTAssertEqual(engine.lastResumeRate, 1.25)
        XCTAssertEqual(engine.lastNowPlayingRate, 1.25)
        XCTAssertEqual(EpisodePlaybackRate.load(from: defaults), 1.25)

        player.pause()
        XCTAssertEqual(engine.lastNowPlayingRate, 0)

        let restarted = EpisodeAudioPlayer(engine: MockEpisodeAudioEngine(), defaults: defaults)
        XCTAssertEqual(restarted.playbackRate, 1.25)
    }

    func testPlayAndResumeApplyChosenRate() throws {
        let defaults = try makeDefaults()
        EpisodePlaybackRate.save(1.5, to: defaults)
        let engine = MockEpisodeAudioEngine()
        let player = EpisodeAudioPlayer(engine: engine, defaults: defaults)

        player.play(ep1)
        XCTAssertEqual(engine.loadedRequests.last?.rate, 1.5)

        engine.delegate?.audioEngineDidChangeState(.playing)
        player.pause()
        player.resume()
        XCTAssertEqual(engine.lastResumeRate, 1.5)
        XCTAssertEqual(player.nowPlayingRate, 1.5)
    }

    func testResumePositionIsAppliedOnPlayAndSavedOnPauseStopAndSwitch() throws {
        let defaults = try makeDefaults()
        let store = EpisodeResumeStore(defaults: defaults)
        store.save(episodeID: ep1.guid, position: 321, duration: 1800, force: true)

        let engine = MockEpisodeAudioEngine()
        let clock = Date(timeIntervalSince1970: 10_000)
        let player = EpisodeAudioPlayer(engine: engine, defaults: defaults, resumeStore: store, now: { clock })

        player.play(ep1)
        XCTAssertEqual(player.currentTime, 321)
        XCTAssertEqual(engine.loadedRequests.last?.startAt, 321)

        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(400, duration: 1800)
        player.pause()
        XCTAssertEqual(store.resumePosition(for: ep1.guid, duration: 1800), 400)

        player.resume()
        engine.delegate?.audioEngineDidUpdateTime(450, duration: 1800)
        player.play(ep2)
        XCTAssertEqual(store.resumePosition(for: ep1.guid, duration: 1800), 450)
        XCTAssertEqual(engine.loadedRequests.last?.startAt, 0)

        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(80, duration: 2400)
        player.stop()
        XCTAssertEqual(store.resumePosition(for: ep2.guid, duration: 2400), 80)
    }

    func testThrottledTimeUpdatesDoNotWriteEveryTick() throws {
        let defaults = try makeDefaults()
        let store = EpisodeResumeStore(defaults: defaults)
        let engine = MockEpisodeAudioEngine()
        var clock = Date(timeIntervalSince1970: 20_000)
        let player = EpisodeAudioPlayer(engine: engine, defaults: defaults, resumeStore: store, now: { clock })

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(30, duration: 1800)
        XCTAssertEqual(store.position(for: ep1.guid), 30)

        clock = clock.addingTimeInterval(2)
        engine.delegate?.audioEngineDidUpdateTime(32, duration: 1800)
        XCTAssertEqual(store.position(for: ep1.guid), 30)

        clock = clock.addingTimeInterval(4)
        engine.delegate?.audioEngineDidUpdateTime(36, duration: 1800)
        XCTAssertEqual(store.position(for: ep1.guid), 36)
    }

    func testFinishedPlaybackClearsSavedPosition() throws {
        let defaults = try makeDefaults()
        let store = EpisodeResumeStore(defaults: defaults)
        let engine = MockEpisodeAudioEngine()
        let player = EpisodeAudioPlayer(engine: engine, defaults: defaults, resumeStore: store)

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(400, duration: 1800)
        player.pause()
        XCTAssertEqual(store.resumePosition(for: ep1.guid, duration: 1800), 400)

        player.resume()
        engine.delegate?.audioEngineDidFinishPlaying()
        XCTAssertNil(store.resumePosition(for: ep1.guid, duration: 1800))

        player.play(ep1)
        XCTAssertEqual(engine.loadedRequests.last?.startAt, 0)
        XCTAssertEqual(player.currentTime, 0)
    }

    func testBackgroundPersistForcesAWrite() throws {
        let defaults = try makeDefaults()
        let store = EpisodeResumeStore(defaults: defaults)
        let engine = MockEpisodeAudioEngine()
        var clock = Date(timeIntervalSince1970: 30_000)
        let player = EpisodeAudioPlayer(engine: engine, defaults: defaults, resumeStore: store, now: { clock })

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(50, duration: 1800)
        clock = clock.addingTimeInterval(1)
        engine.delegate?.audioEngineDidUpdateTime(51, duration: 1800)
        XCTAssertEqual(store.position(for: ep1.guid), 50)

        player.persistPlaybackPosition()
        XCTAssertEqual(store.position(for: ep1.guid), 51)
    }
}
