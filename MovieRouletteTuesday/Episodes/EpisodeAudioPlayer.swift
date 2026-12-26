import AVFoundation
import Foundation
import MediaPlayer
import Observation
import MRTCore

/// Playback lifecycle state for in-app episode streaming.
enum EpisodePlaybackState: Equatable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case failed(String)
}

/// Callbacks from the underlying audio engine back to `EpisodeAudioPlayer`.
@MainActor
protocol EpisodeAudioEngineDelegate: AnyObject {
    func audioEngineDidChangeState(_ state: EpisodePlaybackState)
    func audioEngineDidUpdateTime(_ currentTime: TimeInterval, duration: TimeInterval?)
    func audioEngineDidFinishPlaying()
    func audioEngineDidReceiveRemoteCommand(_ command: EpisodeRemoteCommand)
}

enum EpisodeRemoteCommand: Equatable, Sendable {
    case play
    case pause
    case togglePlayPause
    case skipBackward(TimeInterval)
    case skipForward(TimeInterval)
    case seek(TimeInterval)
}

/// Abstraction over `AVPlayer` + `AVAudioSession` + `MPNowPlayingInfoCenter` so
/// `EpisodeAudioPlayer` state transitions are deterministically unit-testable.
@MainActor
protocol EpisodeAudioEngine: AnyObject {
    var delegate: (any EpisodeAudioEngineDelegate)? { get set }
    func loadAndPlay(url: URL, title: String, duration: TimeInterval?, startAt: TimeInterval, rate: Float)
    func pause()
    func resume(atRate rate: Float)
    func stop()
    func seek(to seconds: TimeInterval)
    func setPlaybackRate(_ rate: Float)
    func updateNowPlaying(title: String, currentTime: TimeInterval, duration: TimeInterval, playbackRate: Float)
}

/// Single shared in-app episode audio player (iOS/iPadOS).
///
/// Streams Buzzsprout RSS enclosure URLs via `AVPlayer` with `.playback` audio
/// session semantics so episodes play even with the mute switch on and continue
/// smoothly while browsing the app or when locked.
@MainActor
@Observable
final class EpisodeAudioPlayer {
    nonisolated static let skipInterval: TimeInterval = 15

    private(set) var currentEpisode: PodcastEpisode?
    private(set) var currentArtworkURL: URL?
    private(set) var state: EpisodePlaybackState = .idle
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var playbackRate: Float

    private let engine: any EpisodeAudioEngine
    private let defaults: UserDefaults
    private let resumeStore: EpisodeResumeStore
    private let now: () -> Date
    private var suppressPositionPersist = false

    init(
        engine: (any EpisodeAudioEngine)? = nil,
        defaults: UserDefaults = .standard,
        resumeStore: EpisodeResumeStore? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.engine = engine ?? AVEpisodeAudioEngine()
        self.defaults = defaults
        self.resumeStore = resumeStore ?? EpisodeResumeStore(defaults: defaults)
        self.now = now
        self.playbackRate = EpisodePlaybackRate.load(from: defaults)
        self.engine.delegate = self
    }

    var isActive: Bool { currentEpisode != nil && state != .idle }
    var isPlaying: Bool { state == .playing }
    var isLoading: Bool { state == .loading }

    var errorMessage: String? {
        if case .failed(let message) = state { return message }
        return nil
    }

    var progress: Double {
        guard duration > 0, currentTime.isFinite else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    var remainingTime: TimeInterval {
        max(0, duration - currentTime)
    }

    var nowPlayingRate: Float {
        EpisodePlaybackRate.nowPlayingRate(isPlaying: state == .playing, speed: playbackRate)
    }

    func isCurrent(_ episode: PodcastEpisode) -> Bool {
        currentEpisode?.guid == episode.guid
    }

    func isPlaying(_ episode: PodcastEpisode) -> Bool {
        isCurrent(episode) && state == .playing
    }

    func isLoading(_ episode: PodcastEpisode) -> Bool {
        isCurrent(episode) && state == .loading
    }

    func isPaused(_ episode: PodcastEpisode) -> Bool {
        isCurrent(episode) && state == .paused
    }

    /// Cycles `1× → 1.25× → 1.5× → 2× → 1×`, persists the choice, and applies it
    /// immediately when audio is already playing.
    func cyclePlaybackRate() {
        setPlaybackRate(EpisodePlaybackRate.next(after: playbackRate))
    }

    func setPlaybackRate(_ rate: Float) {
        let normalized = EpisodePlaybackRate.normalized(rate)
        playbackRate = normalized
        EpisodePlaybackRate.save(normalized, to: defaults)
        engine.setPlaybackRate(normalized)
        if state == .playing {
            engine.resume(atRate: normalized)
        }
        syncNowPlaying()
    }

    /// Toggles playback for `episode`: starts it if not current, pauses if playing/loading,
    /// resumes if paused, or retries if previously failed.
    func togglePlayPause(for episode: PodcastEpisode, artworkURL: URL? = nil) {
        if isCurrent(episode) {
            switch state {
            case .playing, .loading:
                pause()
            case .paused:
                resume()
            case .idle, .failed:
                play(episode, artworkURL: artworkURL)
            }
        } else {
            play(episode, artworkURL: artworkURL)
        }
    }

    /// Starts streaming `episode`, cleanly stopping any previously active episode.
    func play(_ episode: PodcastEpisode, artworkURL: URL? = nil) {
        persistCurrentPosition(force: true)
        engine.stop()
        currentEpisode = episode
        currentArtworkURL = artworkURL
        duration = episode.duration ?? 0

        guard let url = EpisodePlaybackCore.audioURL(for: episode) else {
            currentTime = 0
            state = .failed("Audio isn’t available for this episode.")
            return
        }

        let startAt = resumeStore.resumePosition(for: episode.guid, duration: episode.duration) ?? 0
        currentTime = startAt
        state = .loading
        engine.loadAndPlay(
            url: url,
            title: episode.title,
            duration: episode.duration,
            startAt: startAt,
            rate: playbackRate
        )
        syncNowPlaying()
    }

    func pause() {
        guard currentEpisode != nil else { return }
        switch state {
        case .playing, .loading:
            engine.pause()
            state = .paused
            persistCurrentPosition(force: true)
            syncNowPlaying()
        case .idle, .paused, .failed:
            break
        }
    }

    func resume() {
        guard let episode = currentEpisode else { return }
        switch state {
        case .paused:
            engine.resume(atRate: playbackRate)
            state = .playing
            syncNowPlaying()
        case .failed:
            play(episode, artworkURL: currentArtworkURL)
        case .idle, .loading, .playing:
            break
        }
    }

    /// Stops playback and dismisses the active player bar.
    func stop() {
        persistCurrentPosition(force: true)
        engine.stop()
        currentEpisode = nil
        currentArtworkURL = nil
        currentTime = 0
        duration = 0
        state = .idle
    }

    func seek(to seconds: TimeInterval) {
        guard currentEpisode != nil, state != .idle else { return }
        let clamped = EpisodePlaybackCore.clampedSeekTime(seconds, duration: duration > 0 ? duration : nil)
        currentTime = clamped
        engine.seek(to: clamped)
        persistCurrentPosition(force: true)
        syncNowPlaying()
    }

    func skipBackward(_ seconds: TimeInterval = skipInterval) {
        seek(to: currentTime - seconds)
    }

    func skipForward(_ seconds: TimeInterval = skipInterval) {
        seek(to: currentTime + seconds)
    }

    /// Immediate save used when the app backgrounds or resigns active.
    func persistPlaybackPosition() {
        persistCurrentPosition(force: true)
    }

    private func persistCurrentPosition(force: Bool) {
        guard !suppressPositionPersist else { return }
        guard let episode = currentEpisode, state != .idle else { return }
        if case .failed = state { return }
        resumeStore.save(
            episodeID: episode.guid,
            position: currentTime,
            duration: duration > 0 ? duration : episode.duration,
            now: now(),
            force: force
        )
    }

    private func syncNowPlaying() {
        guard let episode = currentEpisode else { return }
        engine.updateNowPlaying(
            title: episode.title,
            currentTime: currentTime,
            duration: duration,
            playbackRate: nowPlayingRate
        )
    }
}

extension EpisodeAudioPlayer: EpisodeAudioEngineDelegate {
    func audioEngineDidChangeState(_ newState: EpisodePlaybackState) {
        guard currentEpisode != nil else { return }
        state = newState
        if newState == .paused {
            persistCurrentPosition(force: true)
        }
        syncNowPlaying()
    }

    func audioEngineDidUpdateTime(_ time: TimeInterval, duration reportedDuration: TimeInterval?) {
        guard currentEpisode != nil else { return }
        if time.isFinite, time >= 0 {
            currentTime = time
        }
        if let reportedDuration, reportedDuration.isFinite, reportedDuration > 0 {
            duration = reportedDuration
        }
        persistCurrentPosition(force: false)
        syncNowPlaying()
    }

    func audioEngineDidFinishPlaying() {
        guard let episode = currentEpisode else { return }
        suppressPositionPersist = true
        resumeStore.clear(episodeID: episode.guid)
        currentTime = 0
        engine.seek(to: 0)
        engine.pause()
        state = .paused
        suppressPositionPersist = false
        syncNowPlaying()
    }

    func audioEngineDidReceiveRemoteCommand(_ command: EpisodeRemoteCommand) {
        switch command {
        case .play:
            resume()
        case .pause:
            pause()
        case .togglePlayPause:
            if state == .playing || state == .loading {
                pause()
            } else if state == .paused {
                resume()
            }
        case .skipBackward(let interval):
            skipBackward(interval)
        case .skipForward(let interval):
            skipForward(interval)
        case .seek(let target):
            seek(to: target)
        }
    }
}

// MARK: - AVFoundation production engine

@MainActor
final class AVEpisodeAudioEngine: EpisodeAudioEngine {
    weak var delegate: (any EpisodeAudioEngineDelegate)?

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var timeControlObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var itemEndObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var remoteCommandsRegistered = false
    private var wasPlayingBeforeInterruption = false
    private var playbackRate: Float = EpisodePlaybackRate.defaultRate
    private var intendsToPlay = false

    init() {
        installSessionObservers()
    }

    func loadAndPlay(url: URL, title: String, duration: TimeInterval?, startAt: TimeInterval, rate: Float) {
        tearDownPlayer()
        configureAudioSession()
        installRemoteCommandsIfNeeded()

        playbackRate = EpisodePlaybackRate.normalized(rate)
        intendsToPlay = true

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = true
        self.player = player

        observe(player: player, item: item)
        let clampedStart = max(0, startAt)
        if clampedStart > 0 {
            let target = CMTime(seconds: clampedStart, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.player === player, self.intendsToPlay else { return }
                    player.playImmediately(atRate: self.playbackRate)
                }
            }
        } else {
            player.playImmediately(atRate: playbackRate)
        }
        updateNowPlaying(title: title, currentTime: clampedStart, duration: duration ?? 0, playbackRate: 0)
    }

    func pause() {
        intendsToPlay = false
        player?.pause()
    }

    func resume(atRate rate: Float) {
        configureAudioSession()
        playbackRate = EpisodePlaybackRate.normalized(rate)
        intendsToPlay = true
        player?.playImmediately(atRate: playbackRate)
    }

    func stop() {
        intendsToPlay = false
        tearDownPlayer()
        wasPlayingBeforeInterruption = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func seek(to seconds: TimeInterval) {
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        let shouldResume = intendsToPlay
        player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, shouldResume, self.intendsToPlay else { return }
                self.player?.playImmediately(atRate: self.playbackRate)
            }
        }
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = EpisodePlaybackRate.normalized(rate)
        if intendsToPlay, player?.timeControlStatus == .playing {
            player?.rate = playbackRate
        }
    }

    func updateNowPlaying(title: String, currentTime: TimeInterval, duration: TimeInterval, playbackRate: Float) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: ShowInfo.mrt.name,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: playbackRate,
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Private

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: [])
            try session.setActive(true)
        } catch {
            // Non-fatal on simulator or restricted audio hardware; AVPlayer will report any real failure.
        }
    }

    private func tearDownPlayer() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let itemEndObserver {
            NotificationCenter.default.removeObserver(itemEndObserver)
        }
        itemEndObserver = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    private func observe(player: AVPlayer, item: AVPlayerItem) {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in
                guard let self, let currentItem = self.player?.currentItem else { return }
                let rawDuration = currentItem.duration.seconds
                let validDuration = (rawDuration.isFinite && rawDuration > 0) ? rawDuration : nil
                self.delegate?.audioEngineDidUpdateTime(seconds, duration: validDuration)
            }
        }

        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] observedPlayer, _ in
            let status = observedPlayer.timeControlStatus
            let itemFailed = observedPlayer.currentItem?.status == .failed
            Task { @MainActor [weak self] in
                guard let self, self.player != nil, !itemFailed else { return }
                switch status {
                case .playing:
                    if abs((self.player?.rate ?? 0) - self.playbackRate) > 0.01 {
                        self.player?.rate = self.playbackRate
                    }
                    self.delegate?.audioEngineDidChangeState(.playing)
                case .waitingToPlayAtSpecifiedRate:
                    self.delegate?.audioEngineDidChangeState(.loading)
                case .paused:
                    self.delegate?.audioEngineDidChangeState(.paused)
                @unknown default:
                    break
                }
            }
        }

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let errorMessage = observedItem.error?.localizedDescription
            let rawDuration = observedItem.duration.seconds
            Task { @MainActor [weak self] in
                guard let self, self.player != nil else { return }
                switch status {
                case .readyToPlay:
                    if rawDuration.isFinite, rawDuration > 0 {
                        self.delegate?.audioEngineDidUpdateTime(self.player?.currentTime().seconds ?? 0, duration: rawDuration)
                    }
                    if self.intendsToPlay {
                        self.player?.playImmediately(atRate: self.playbackRate)
                    }
                case .failed:
                    self.delegate?.audioEngineDidChangeState(
                        .failed(errorMessage ?? "Couldn’t load this episode’s audio.")
                    )
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        itemEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.intendsToPlay = false
                self?.delegate?.audioEngineDidFinishPlaying()
            }
        }
    }

    private func installSessionObservers() {
        let center = NotificationCenter.default
        interruptionObserver = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let typeRaw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, let typeRaw,
                      let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
                switch type {
                case .began:
                    self.wasPlayingBeforeInterruption = (self.player?.timeControlStatus == .playing)
                    self.intendsToPlay = false
                    self.player?.pause()
                    self.delegate?.audioEngineDidChangeState(.paused)
                case .ended:
                    let shouldResume = optionsRaw.map { AVAudioSession.InterruptionOptions(rawValue: $0).contains(.shouldResume) } ?? false
                    if shouldResume, self.wasPlayingBeforeInterruption {
                        self.wasPlayingBeforeInterruption = false
                        self.resume(atRate: self.playbackRate)
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let reasonRaw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, let reasonRaw,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
                      reason == .oldDeviceUnavailable else { return }
                self.intendsToPlay = false
                self.player?.pause()
                self.delegate?.audioEngineDidChangeState(.paused)
            }
        }
    }

    private func installRemoteCommandsIfNeeded() {
        guard !remoteCommandsRegistered else { return }
        remoteCommandsRegistered = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.delegate?.audioEngineDidReceiveRemoteCommand(.play)
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.delegate?.audioEngineDidReceiveRemoteCommand(.pause)
            }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.delegate?.audioEngineDidReceiveRemoteCommand(.togglePlayPause)
            }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: EpisodeAudioPlayer.skipInterval)]
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? EpisodeAudioPlayer.skipInterval
            Task { @MainActor [weak self] in
                self?.delegate?.audioEngineDidReceiveRemoteCommand(.skipBackward(interval))
            }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: EpisodeAudioPlayer.skipInterval)]
        center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? EpisodeAudioPlayer.skipInterval
            Task { @MainActor [weak self] in
                self?.delegate?.audioEngineDidReceiveRemoteCommand(.skipForward(interval))
            }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let target = positionEvent.positionTime
            Task { @MainActor [weak self] in
                self?.delegate?.audioEngineDidReceiveRemoteCommand(.seek(target))
            }
            return .success
        }
    }
}
