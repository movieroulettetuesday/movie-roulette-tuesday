import XCTest
import MRTCore
@testable import MovieRouletteTuesdayTV

// MARK: - Core URL, Duration, Time Formatting, and RSS Audio Extraction Tests

final class EpisodePlaybackCoreTests: XCTestCase {
    func testValidatedAudioURLAcceptsHTTPAndHTTPS() {
        let https = URL(string: "https://www.buzzsprout.com/2117292/19913482-episode.mp3")
        let http = URL(string: "http://cdn.example.com/audio.m4a")
        XCTAssertEqual(EpisodePlaybackCore.validatedAudioURL(https), https)
        XCTAssertEqual(EpisodePlaybackCore.validatedAudioURL(http), http)
        XCTAssertEqual(
            EpisodePlaybackCore.validatedAudioURL(string: "  https://www.buzzsprout.com/2117292/19913482.mp3  "),
            URL(string: "https://www.buzzsprout.com/2117292/19913482.mp3")
        )
    }

    func testValidatedAudioURLRejectsInvalidSchemesAndEmptyHosts() {
        XCTAssertNil(EpisodePlaybackCore.validatedAudioURL(nil))
        XCTAssertNil(EpisodePlaybackCore.validatedAudioURL(URL(string: "file:///tmp/ep.mp3")))
        XCTAssertNil(EpisodePlaybackCore.validatedAudioURL(URL(string: "javascript:alert(1)")))
        XCTAssertNil(EpisodePlaybackCore.validatedAudioURL(URL(string: "https://")))
        XCTAssertNil(EpisodePlaybackCore.validatedAudioURL(string: ""))
        XCTAssertNil(EpisodePlaybackCore.validatedAudioURL(string: "   "))
    }

    func testAudioEnclosureTypeFiltering() {
        XCTAssertTrue(EpisodePlaybackCore.isAudioEnclosureType("audio/mpeg"))
        XCTAssertTrue(EpisodePlaybackCore.isAudioEnclosureType("AUDIO/MP4"))
        XCTAssertTrue(EpisodePlaybackCore.isAudioEnclosureType(nil))
        XCTAssertTrue(EpisodePlaybackCore.isAudioEnclosureType(""))
        XCTAssertFalse(EpisodePlaybackCore.isAudioEnclosureType("image/jpeg"))
        XCTAssertFalse(EpisodePlaybackCore.isAudioEnclosureType("video/mp4"))
    }

    func testParseDurationFormats() {
        XCTAssertEqual(EpisodePlaybackCore.parseDuration("3612"), 3612)
        XCTAssertEqual(EpisodePlaybackCore.parseDuration("3612.5"), 3612.5)
        XCTAssertEqual(EpisodePlaybackCore.parseDuration("54:12"), 54 * 60 + 12)
        XCTAssertEqual(EpisodePlaybackCore.parseDuration("1:02:15"), 3600 + 2 * 60 + 15)
        XCTAssertEqual(EpisodePlaybackCore.parseDuration("  00:45  "), 45)
        XCTAssertNil(EpisodePlaybackCore.parseDuration(""))
        XCTAssertNil(EpisodePlaybackCore.parseDuration("0"))
        XCTAssertNil(EpisodePlaybackCore.parseDuration("00:00"))
        XCTAssertNil(EpisodePlaybackCore.parseDuration("-10"))
        XCTAssertNil(EpisodePlaybackCore.parseDuration("not-a-duration"))
        XCTAssertNil(EpisodePlaybackCore.parseDuration("1:2:3:4"))
    }

    func testFormatTime() {
        XCTAssertEqual(EpisodePlaybackCore.formatTime(0), "0:00")
        XCTAssertEqual(EpisodePlaybackCore.formatTime(-5), "0:00")
        XCTAssertEqual(EpisodePlaybackCore.formatTime(.nan), "0:00")
        XCTAssertEqual(EpisodePlaybackCore.formatTime(59), "0:59")
        XCTAssertEqual(EpisodePlaybackCore.formatTime(60), "1:00")
        XCTAssertEqual(EpisodePlaybackCore.formatTime(754), "12:34")
        XCTAssertEqual(EpisodePlaybackCore.formatTime(3665), "1:01:05")
    }

    func testClampedSeekTime() {
        XCTAssertEqual(EpisodePlaybackCore.clampedSeekTime(-15, duration: 120), 0)
        XCTAssertEqual(EpisodePlaybackCore.clampedSeekTime(45, duration: 120), 45)
        XCTAssertEqual(EpisodePlaybackCore.clampedSeekTime(200, duration: 120), 120)
        XCTAssertEqual(EpisodePlaybackCore.clampedSeekTime(.nan, duration: 120), 0)
        XCTAssertEqual(EpisodePlaybackCore.clampedSeekTime(90, duration: nil), 90)
        XCTAssertEqual(EpisodePlaybackCore.clampedSeekTime(-5, duration: nil), 0)
    }

    func testPlaybackRateHelpers() {
        XCTAssertEqual(EpisodePlaybackCore.playbackRates, [1.0, 1.25, 1.5, 2.0])
        XCTAssertEqual(EpisodePlaybackCore.sanitizedPlaybackRate(1.25), 1.25)
        XCTAssertEqual(EpisodePlaybackCore.sanitizedPlaybackRate(3.0), 1.0)
        XCTAssertEqual(EpisodePlaybackCore.nextPlaybackRate(after: 1.0), 1.25)
        XCTAssertEqual(EpisodePlaybackCore.nextPlaybackRate(after: 1.25), 1.5)
        XCTAssertEqual(EpisodePlaybackCore.nextPlaybackRate(after: 1.5), 2.0)
        XCTAssertEqual(EpisodePlaybackCore.nextPlaybackRate(after: 2.0), 1.0)
        XCTAssertEqual(EpisodePlaybackCore.playbackRateLabel(1.0), "1×")
        XCTAssertEqual(EpisodePlaybackCore.playbackRateLabel(1.25), "1.25×")
        XCTAssertEqual(EpisodePlaybackCore.playbackRateLabel(1.5), "1.5×")
        XCTAssertEqual(EpisodePlaybackCore.playbackRateLabel(2.0), "2×")
        XCTAssertEqual(EpisodePlaybackCore.nowPlayingPlaybackRate(isPlaying: true, rate: 1.5), 1.5)
        XCTAssertEqual(EpisodePlaybackCore.nowPlayingPlaybackRate(isPlaying: false, rate: 1.5), 0)
    }

    func testResumeClampAndFinishClearingRules() {
        XCTAssertEqual(EpisodePlaybackCore.clampedResumeTime(nil, duration: 1800), 0)
        XCTAssertEqual(EpisodePlaybackCore.clampedResumeTime(-10, duration: 1800), 0)
        XCTAssertEqual(EpisodePlaybackCore.clampedResumeTime(.nan, duration: 1800), 0)
        XCTAssertEqual(EpisodePlaybackCore.clampedResumeTime(120, duration: 1800), 120)
        XCTAssertEqual(EpisodePlaybackCore.clampedResumeTime(1800, duration: 1800), 0, "duration is outside [0, duration)")
        XCTAssertEqual(EpisodePlaybackCore.clampedResumeTime(2000, duration: 1800), 0)
        XCTAssertEqual(EpisodePlaybackCore.clampedResumeTime(90, duration: nil), 90)

        XCTAssertFalse(EpisodePlaybackCore.shouldClearResumePosition(currentTime: 100, duration: 1800))
        XCTAssertTrue(EpisodePlaybackCore.shouldClearResumePosition(currentTime: 1710, duration: 1800), "≥95%")
        XCTAssertTrue(EpisodePlaybackCore.shouldClearResumePosition(currentTime: 1775, duration: 1800), "last 30 seconds")
        XCTAssertFalse(EpisodePlaybackCore.shouldClearResumePosition(currentTime: 50, duration: nil))
        XCTAssertEqual(EpisodePlaybackCore.clampedResumeTime(1710, duration: 1800), 0)
        XCTAssertEqual(EpisodePlaybackCore.clampedResumeTime(1775, duration: 1800), 0)
    }

    func testRSSParserExtractsAudioEnclosureAndDuration() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
          <channel>
            <title>Movie Roulette Tuesday: The Podcast</title>
            <item>
              <title>S4E10: The Matrix</title>
              <guid>Buzzsprout-19913482</guid>
              <enclosure url="https://www.buzzsprout.com/2117292/19913482-the-matrix.mp3" length="51234567" type="audio/mpeg" />
              <itunes:duration>3725</itunes:duration>
            </item>
            <item>
              <title>S4E09: Non-audio enclosure ignored</title>
              <guid>Buzzsprout-19913481</guid>
              <enclosure url="https://example.com/poster.jpg" length="12345" type="image/jpeg" />
              <enclosure url="https://www.buzzsprout.com/2117292/19913481-ep.mp3" length="40000000" type="audio/mpeg" />
              <itunes:duration>58:30</itunes:duration>
            </item>
            <item>
              <title>Trailer without audio</title>
              <guid>Buzzsprout-19913480</guid>
              <enclosure url="file:///local/invalid.mp3" type="audio/mpeg" />
            </item>
          </channel>
        </rss>
        """
        let feed = try RSSFeedParser.parse(string: xml)
        XCTAssertEqual(feed.episodes.count, 3)

        XCTAssertEqual(
            feed.episodes[0].audioURL?.absoluteString,
            "https://www.buzzsprout.com/2117292/19913482-the-matrix.mp3"
        )
        XCTAssertEqual(feed.episodes[0].duration, 3725)

        XCTAssertEqual(
            feed.episodes[1].audioURL?.absoluteString,
            "https://www.buzzsprout.com/2117292/19913481-ep.mp3"
        )
        XCTAssertEqual(feed.episodes[1].duration, 58 * 60 + 30)

        XCTAssertNil(feed.episodes[2].audioURL)
        XCTAssertNil(feed.episodes[2].duration)
    }

    func testOldCacheWithoutAudioURLAndDurationDecodes() throws {
        let json = #"{"guid":"Buzzsprout-1","title":"Old Episode","summary":"Notes"}"#
        let ep = try JSONDecoder().decode(PodcastEpisode.self, from: Data(json.utf8))
        XCTAssertNil(ep.audioURL)
        XCTAssertNil(ep.duration)
    }
}

// MARK: - TVEpisodeAudioPlayer State Machine Tests

@MainActor
private final class MockTVEpisodeAudioEngine: TVEpisodeAudioEngine {
    weak var delegate: (any TVEpisodeAudioEngineDelegate)?

    struct LoadedRequest: Equatable {
        let url: URL
        let title: String
        let duration: TimeInterval?
    }

    private(set) var loadedRequests: [LoadedRequest] = []
    private(set) var loadedStartTimes: [TimeInterval] = []
    private(set) var loadedRates: [Float] = []
    private(set) var pauseCount = 0
    private(set) var resumeCount = 0
    private(set) var resumeRates: [Float] = []
    private(set) var appliedRates: [Float] = []
    private(set) var stopCount = 0
    private(set) var seekTargets: [TimeInterval] = []
    private(set) var lastNowPlayingTitle: String?
    private(set) var lastNowPlayingIsPlaying: Bool?
    private(set) var lastNowPlayingRate: Float?

    func loadAndPlay(url: URL, title: String, duration: TimeInterval?, startAt: TimeInterval, rate: Float) {
        loadedRequests.append(LoadedRequest(url: url, title: title, duration: duration))
        loadedStartTimes.append(startAt)
        loadedRates.append(rate)
    }

    func pause() { pauseCount += 1 }
    func resume(atRate rate: Float) {
        resumeCount += 1
        resumeRates.append(rate)
    }
    func stop() { stopCount += 1 }
    func seek(to seconds: TimeInterval) { seekTargets.append(seconds) }
    func setPlaybackRate(_ rate: Float) { appliedRates.append(rate) }

    func updateNowPlaying(title: String, currentTime: TimeInterval, duration: TimeInterval, playbackRate: Float) {
        lastNowPlayingTitle = title
        lastNowPlayingIsPlaying = playbackRate > 0
        lastNowPlayingRate = playbackRate
    }
}

@MainActor
private final class InMemoryTVEpisodePlaybackStore: TVEpisodePlaybackStoring {
    var rate: Float = EpisodePlaybackCore.defaultPlaybackRate
    var positions: [String: TimeInterval] = [:]

    func playbackRate() -> Float { rate }
    func setPlaybackRate(_ rate: Float) { self.rate = rate }
    func resumePosition(forEpisodeID id: String) -> TimeInterval? { positions[id] }
    func setResumePosition(_ time: TimeInterval, forEpisodeID id: String) { positions[id] = time }
    func clearResumePosition(forEpisodeID id: String) { positions.removeValue(forKey: id) }
}

@MainActor
final class TVEpisodeAudioPlayerTests: XCTestCase {
    private let ep1 = PodcastEpisode(
        guid: "Buzzsprout-1001",
        title: "Episode One",
        audioURL: URL(string: "https://www.buzzsprout.com/2117292/1001.mp3"),
        duration: 1800
    )
    private let ep2 = PodcastEpisode(
        guid: "Buzzsprout-1002",
        title: "Episode Two",
        audioURL: URL(string: "https://www.buzzsprout.com/2117292/1002.mp3"),
        duration: 2400
    )
    private let epNoAudio = PodcastEpisode(
        guid: "Buzzsprout-1003",
        title: "No Audio Episode",
        audioURL: nil
    )

    private func makePlayer(
        engine: MockTVEpisodeAudioEngine,
        store: InMemoryTVEpisodePlaybackStore? = nil,
        now: @escaping () -> TimeInterval = { 0 }
    ) -> TVEpisodeAudioPlayer {
        TVEpisodeAudioPlayer(engine: engine, store: store ?? InMemoryTVEpisodePlaybackStore(), now: now)
    }

    func testInitialStateIsIdle() {
        let engine = MockTVEpisodeAudioEngine()
        let player = makePlayer(engine: engine)
        XCTAssertEqual(player.state, .idle)
        XCTAssertFalse(player.isActive)
        XCTAssertNil(player.currentEpisode)
        XCTAssertEqual(player.progress, 0)
    }

    func testPlayPauseResumeAndStopLifecycle() {
        let engine = MockTVEpisodeAudioEngine()
        let player = makePlayer(engine: engine)

        player.play(ep1)
        XCTAssertEqual(player.state, .loading)
        XCTAssertTrue(player.isActive)
        XCTAssertTrue(player.isCurrent(ep1))
        XCTAssertTrue(player.isLoading(ep1))
        XCTAssertEqual(player.duration, 1800)
        XCTAssertEqual(engine.loadedRequests.count, 1)
        XCTAssertEqual(engine.loadedRequests[0].url, ep1.audioURL)

        engine.delegate?.audioEngineDidChangeState(.playing)
        XCTAssertEqual(player.state, .playing)
        XCTAssertTrue(player.isPlaying(ep1))
        XCTAssertEqual(engine.lastNowPlayingTitle, "Episode One")
        XCTAssertEqual(engine.lastNowPlayingIsPlaying, true)

        player.togglePlayPause(for: ep1)
        XCTAssertEqual(player.state, .paused)
        XCTAssertEqual(engine.pauseCount, 1)
        XCTAssertEqual(engine.lastNowPlayingIsPlaying, false)

        player.togglePlayPause(for: ep1)
        XCTAssertEqual(player.state, .playing)
        XCTAssertEqual(engine.resumeCount, 1)

        player.stop()
        XCTAssertEqual(player.state, .idle)
        XCTAssertFalse(player.isActive)
        XCTAssertNil(player.currentEpisode)
        XCTAssertEqual(player.currentTime, 0)
        XCTAssertEqual(player.duration, 0)
        XCTAssertGreaterThanOrEqual(engine.stopCount, 2)
    }

    func testSwitchingEpisodesStopsPreviousAndLoadsNext() {
        let engine = MockTVEpisodeAudioEngine()
        let player = makePlayer(engine: engine)

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(120, duration: 1800)
        XCTAssertEqual(player.currentTime, 120)

        let stopsBeforeSwitch = engine.stopCount
        player.togglePlayPause(for: ep2)

        XCTAssertEqual(engine.stopCount, stopsBeforeSwitch + 1)
        XCTAssertEqual(player.currentEpisode?.guid, ep2.guid)
        XCTAssertEqual(player.state, .loading)
        XCTAssertEqual(player.currentTime, 0)
        XCTAssertEqual(player.duration, 2400)
        XCTAssertEqual(engine.loadedRequests.count, 2)
        XCTAssertEqual(engine.loadedRequests[1].url, ep2.audioURL)
    }

    func testEpisodeWithoutAudioURLSetsFailedStateAndStopsPrevious() {
        let engine = MockTVEpisodeAudioEngine()
        let player = makePlayer(engine: engine)

        player.play(ep1)
        let stopsBefore = engine.stopCount

        player.play(epNoAudio)
        XCTAssertEqual(engine.stopCount, stopsBefore + 1)
        XCTAssertEqual(engine.loadedRequests.count, 1)
        XCTAssertEqual(player.currentEpisode?.guid, epNoAudio.guid)
        XCTAssertNotNil(player.errorMessage)
        if case .failed = player.state {
            // expected
        } else {
            XCTFail("Expected .failed state, got \(player.state)")
        }
    }

    func testSeekAndSkipClampWithinDuration() {
        let engine = MockTVEpisodeAudioEngine()
        let player = makePlayer(engine: engine)

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(10, duration: 100)

        player.skipBackward()
        XCTAssertEqual(player.currentTime, 0)
        XCTAssertEqual(engine.seekTargets.last, 0)

        player.skipForward()
        XCTAssertEqual(player.currentTime, 15)
        XCTAssertEqual(engine.seekTargets.last, 15)

        player.seek(to: 500)
        XCTAssertEqual(player.currentTime, 100)
        XCTAssertEqual(engine.seekTargets.last, 100)
        XCTAssertEqual(player.progress, 1.0, accuracy: 0.0001)
    }

    func testFinishPlayingResetsToStartAndPauses() {
        let engine = MockTVEpisodeAudioEngine()
        let player = makePlayer(engine: engine)

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(1800, duration: 1800)

        engine.delegate?.audioEngineDidFinishPlaying()
        XCTAssertEqual(player.currentTime, 0)
        XCTAssertEqual(player.state, .paused)
        XCTAssertEqual(engine.seekTargets.last, 0)
    }

    func testEngineFailureCanBeRetriedWithTogglePlayPause() {
        let engine = MockTVEpisodeAudioEngine()
        let player = makePlayer(engine: engine)

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.failed("Network offline"))
        XCTAssertEqual(player.errorMessage, "Network offline")

        player.togglePlayPause(for: ep1)
        XCTAssertEqual(player.state, .loading)
        XCTAssertNil(player.errorMessage)
        XCTAssertEqual(engine.loadedRequests.count, 2)
    }

    func testRemoteCommandsDrivePlayer() {
        let engine = MockTVEpisodeAudioEngine()
        let player = makePlayer(engine: engine)

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(60, duration: 600)

        engine.delegate?.audioEngineDidReceiveRemoteCommand(.pause)
        XCTAssertEqual(player.state, .paused)

        engine.delegate?.audioEngineDidReceiveRemoteCommand(.play)
        XCTAssertEqual(player.state, .playing)

        engine.delegate?.audioEngineDidReceiveRemoteCommand(.skipForward(15))
        XCTAssertEqual(player.currentTime, 75)

        engine.delegate?.audioEngineDidReceiveRemoteCommand(.skipBackward(15))
        XCTAssertEqual(player.currentTime, 60)

        engine.delegate?.audioEngineDidReceiveRemoteCommand(.seek(300))
        XCTAssertEqual(player.currentTime, 300)

        engine.delegate?.audioEngineDidReceiveRemoteCommand(.togglePlayPause)
        XCTAssertEqual(player.state, .paused)
    }
}

// MARK: - Playback speed, Now Playing rate, and resume position

@MainActor
final class TVEpisodePlaybackSpeedAndResumeTests: XCTestCase {
    private let ep1 = PodcastEpisode(
        guid: "Buzzsprout-2001",
        title: "Speed Episode",
        audioURL: URL(string: "https://www.buzzsprout.com/2117292/2001.mp3"),
        duration: 1800
    )
    private let ep2 = PodcastEpisode(
        guid: "Buzzsprout-2002",
        title: "Other Episode",
        audioURL: URL(string: "https://www.buzzsprout.com/2117292/2002.mp3"),
        duration: 2400
    )

    private final class Clock: @unchecked Sendable {
        var t: TimeInterval = 0
    }

    func testCyclePlaybackRatePersistsAndAppliesWhilePlaying() {
        let engine = MockTVEpisodeAudioEngine()
        let store = InMemoryTVEpisodePlaybackStore()
        let player = TVEpisodeAudioPlayer(engine: engine, store: store, now: { 0 })

        XCTAssertEqual(player.playbackRate, 1.0)
        player.cyclePlaybackRate()
        XCTAssertEqual(player.playbackRate, 1.25)
        XCTAssertEqual(store.rate, 1.25)
        XCTAssertTrue(engine.appliedRates.isEmpty, "idle player stores the rate without touching the engine")

        player.play(ep1)
        XCTAssertEqual(engine.loadedRates.last, 1.25)
        engine.delegate?.audioEngineDidChangeState(.playing)
        XCTAssertEqual(engine.appliedRates.last, 1.25)
        XCTAssertEqual(engine.lastNowPlayingRate, 1.25)

        player.cyclePlaybackRate()
        XCTAssertEqual(player.playbackRate, 1.5)
        XCTAssertEqual(store.rate, 1.5)
        XCTAssertEqual(engine.appliedRates.last, 1.5)
        XCTAssertEqual(engine.lastNowPlayingRate, 1.5)

        player.pause()
        XCTAssertEqual(engine.lastNowPlayingRate, 0)
        player.cyclePlaybackRate()
        XCTAssertEqual(player.playbackRate, 2.0)
        XCTAssertEqual(engine.lastNowPlayingRate, 0, "paused Now Playing rate stays 0")

        player.resume()
        XCTAssertEqual(engine.resumeRates.last, 2.0)
        XCTAssertEqual(engine.lastNowPlayingRate, 2.0)

        player.cyclePlaybackRate()
        XCTAssertEqual(player.playbackRate, 1.0)
    }

    func testPlaybackRateReloadsFromStoreOnInit() {
        let store = InMemoryTVEpisodePlaybackStore()
        store.rate = 1.5
        let player = TVEpisodeAudioPlayer(engine: MockTVEpisodeAudioEngine(), store: store, now: { 0 })
        XCTAssertEqual(player.playbackRate, 1.5)
    }

    func testInvalidStoredRateFallsBackToDefault() {
        let store = InMemoryTVEpisodePlaybackStore()
        store.rate = 3.0
        let player = TVEpisodeAudioPlayer(engine: MockTVEpisodeAudioEngine(), store: store, now: { 0 })
        XCTAssertEqual(player.playbackRate, 1.0)
    }

    func testUserDefaultsStoreRoundTrip() throws {
        let suite = "mrt.tv.playback.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UserDefaultsTVEpisodePlaybackStore(defaults: defaults)
        XCTAssertEqual(store.playbackRate(), 1.0)
        store.setPlaybackRate(1.25)
        store.setResumePosition(321, forEpisodeID: ep1.guid)
        XCTAssertEqual(store.playbackRate(), 1.25)
        XCTAssertEqual(store.resumePosition(forEpisodeID: ep1.guid), 321)

        let reloaded = UserDefaultsTVEpisodePlaybackStore(defaults: defaults)
        XCTAssertEqual(reloaded.playbackRate(), 1.25)
        XCTAssertEqual(reloaded.resumePosition(forEpisodeID: ep1.guid), 321)

        reloaded.clearResumePosition(forEpisodeID: ep1.guid)
        XCTAssertNil(reloaded.resumePosition(forEpisodeID: ep1.guid))
        reloaded.setPlaybackRate(9)
        XCTAssertEqual(reloaded.playbackRate(), 1.0)
    }

    func testPlayResumesFromSavedPositionAndClamps() {
        let engine = MockTVEpisodeAudioEngine()
        let store = InMemoryTVEpisodePlaybackStore()
        store.positions[ep1.guid] = 240
        let player = TVEpisodeAudioPlayer(engine: engine, store: store, now: { 0 })

        player.play(ep1)
        XCTAssertEqual(player.currentTime, 240)
        XCTAssertEqual(engine.loadedStartTimes.last, 240)

        player.stop()
        store.positions[ep1.guid] = 5000
        player.play(ep1)
        XCTAssertEqual(player.currentTime, 0, "saved positions at or past duration start over")
        XCTAssertEqual(engine.loadedStartTimes.last, 0)
    }

    func testPauseStopSwitchAndBackgroundSaveImmediately() {
        let engine = MockTVEpisodeAudioEngine()
        let store = InMemoryTVEpisodePlaybackStore()
        let clock = Clock()
        let player = TVEpisodeAudioPlayer(engine: engine, store: store, now: { clock.t })

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(40, duration: 1800)
        XCTAssertNil(store.positions[ep1.guid], "first ticks are throttled")

        player.pause()
        XCTAssertEqual(store.positions[ep1.guid], 40)

        player.resume()
        engine.delegate?.audioEngineDidUpdateTime(55, duration: 1800)
        player.handleAppBackground()
        XCTAssertEqual(store.positions[ep1.guid], 55)

        engine.delegate?.audioEngineDidUpdateTime(70, duration: 1800)
        player.play(ep2)
        XCTAssertEqual(store.positions[ep1.guid], 70, "switching episodes flushes the previous position")
        XCTAssertEqual(player.currentEpisode?.guid, ep2.guid)

        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(12, duration: 2400)
        player.stop()
        XCTAssertEqual(store.positions[ep2.guid], 12)
    }

    func testThrottledWritesDuringPlayback() {
        let engine = MockTVEpisodeAudioEngine()
        let store = InMemoryTVEpisodePlaybackStore()
        let clock = Clock()
        let player = TVEpisodeAudioPlayer(engine: engine, store: store, now: { clock.t })

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)

        clock.t = 1
        engine.delegate?.audioEngineDidUpdateTime(10, duration: 1800)
        XCTAssertNil(store.positions[ep1.guid])

        clock.t = 5
        engine.delegate?.audioEngineDidUpdateTime(20, duration: 1800)
        XCTAssertEqual(store.positions[ep1.guid], 20)

        clock.t = 7
        engine.delegate?.audioEngineDidUpdateTime(30, duration: 1800)
        XCTAssertEqual(store.positions[ep1.guid], 20, "writes stay throttled until the interval elapses")

        clock.t = 10
        engine.delegate?.audioEngineDidUpdateTime(40, duration: 1800)
        XCTAssertEqual(store.positions[ep1.guid], 40)
    }

    func testFinishAndNearEndClearSavedPosition() {
        let engine = MockTVEpisodeAudioEngine()
        let store = InMemoryTVEpisodePlaybackStore()
        store.positions[ep1.guid] = 100
        let player = TVEpisodeAudioPlayer(engine: engine, store: store, now: { 10 })

        player.play(ep1)
        engine.delegate?.audioEngineDidChangeState(.playing)
        engine.delegate?.audioEngineDidUpdateTime(1710, duration: 1800)
        XCTAssertNil(store.positions[ep1.guid], "≥95% clears the resume point")

        store.positions[ep1.guid] = 100
        engine.delegate?.audioEngineDidUpdateTime(1775, duration: 1800)
        XCTAssertNil(store.positions[ep1.guid], "last 30 seconds clears the resume point")

        store.positions[ep1.guid] = 100
        engine.delegate?.audioEngineDidFinishPlaying()
        XCTAssertNil(store.positions[ep1.guid])
        XCTAssertEqual(player.currentTime, 0)

        player.stop()
        player.play(ep1)
        XCTAssertEqual(player.currentTime, 0)
        XCTAssertEqual(engine.loadedStartTimes.last, 0)
    }

    func testMovieEpisodeLinkUsesCatalogEpisodeIds() {
        let movie = Movie(
            id: "the-matrix-1999",
            title: "The Matrix",
            year: 1999,
            genre: "Sci-Fi",
            episodeIds: [ep1.guid]
        )
        let episodesByGUID = [ep1.guid: ep1, ep2.guid: ep2]
        let linked = movie.episodeIds.compactMap { episodesByGUID[$0] }
        XCTAssertEqual(linked.map(\.guid), [ep1.guid])
        XCTAssertNotNil(EpisodePlaybackCore.audioURL(for: linked[0]))
    }
}
