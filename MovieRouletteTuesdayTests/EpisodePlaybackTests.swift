import XCTest
import MRTCore
@testable import MovieRouletteTuesday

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

// MARK: - EpisodeAudioPlayer State Machine Tests

@MainActor
final class MockEpisodeAudioEngine: EpisodeAudioEngine {
    weak var delegate: (any EpisodeAudioEngineDelegate)?

    struct LoadedRequest: Equatable {
        let url: URL
        let title: String
        let duration: TimeInterval?
        let startAt: TimeInterval
        let rate: Float
    }

    private(set) var loadedRequests: [LoadedRequest] = []
    private(set) var pauseCount = 0
    private(set) var resumeCount = 0
    private(set) var lastResumeRate: Float?
    private(set) var lastSetRate: Float?
    private(set) var stopCount = 0
    private(set) var seekTargets: [TimeInterval] = []
    private(set) var lastNowPlayingTitle: String?
    private(set) var lastNowPlayingIsPlaying: Bool?
    private(set) var lastNowPlayingRate: Float?

    func loadAndPlay(url: URL, title: String, duration: TimeInterval?, startAt: TimeInterval, rate: Float) {
        loadedRequests.append(LoadedRequest(url: url, title: title, duration: duration, startAt: startAt, rate: rate))
    }

    func pause() { pauseCount += 1 }
    func resume(atRate rate: Float) {
        resumeCount += 1
        lastResumeRate = rate
    }
    func stop() { stopCount += 1 }
    func seek(to seconds: TimeInterval) { seekTargets.append(seconds) }
    func setPlaybackRate(_ rate: Float) { lastSetRate = rate }

    func updateNowPlaying(title: String, currentTime: TimeInterval, duration: TimeInterval, playbackRate: Float) {
        lastNowPlayingTitle = title
        lastNowPlayingRate = playbackRate
        lastNowPlayingIsPlaying = playbackRate > 0
    }
}

@MainActor
final class EpisodeAudioPlayerTests: XCTestCase {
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

    private func makeDefaults() -> UserDefaults {
        let suite = "mrt.episode.playback.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func makePlayer(engine: MockEpisodeAudioEngine, defaults: UserDefaults? = nil) -> EpisodeAudioPlayer {
        EpisodeAudioPlayer(engine: engine, defaults: defaults ?? makeDefaults())
    }

    func testInitialStateIsIdle() {
        let engine = MockEpisodeAudioEngine()
        let player = makePlayer(engine: engine)
        XCTAssertEqual(player.state, .idle)
        XCTAssertFalse(player.isActive)
        XCTAssertNil(player.currentEpisode)
        XCTAssertEqual(player.progress, 0)
    }

    func testPlayPauseResumeAndStopLifecycle() {
        let engine = MockEpisodeAudioEngine()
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
        let engine = MockEpisodeAudioEngine()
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
        let engine = MockEpisodeAudioEngine()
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
        let engine = MockEpisodeAudioEngine()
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
        let engine = MockEpisodeAudioEngine()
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
        let engine = MockEpisodeAudioEngine()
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
        let engine = MockEpisodeAudioEngine()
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
