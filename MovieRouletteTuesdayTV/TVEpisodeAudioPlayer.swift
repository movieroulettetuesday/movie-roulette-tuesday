import AVFoundation
import Foundation
import MediaPlayer
import Observation
import MRTCore

/// Playback lifecycle state for in-app episode streaming.
enum TVEpisodePlaybackState: Equatable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case failed(String)
}

/// Callbacks from the underlying audio engine back to `TVEpisodeAudioPlayer`.
@MainActor
protocol TVEpisodeAudioEngineDelegate: AnyObject {
    func audioEngineDidChangeState(_ state: TVEpisodePlaybackState)
    func audioEngineDidUpdateTime(_ currentTime: TimeInterval, duration: TimeInterval?)
    func audioEngineDidFinishPlaying()
    func audioEngineDidReceiveRemoteCommand(_ command: TVEpisodeRemoteCommand)
}

enum TVEpisodeRemoteCommand: Equatable, Sendable {
    case play
    case pause
    case togglePlayPause
    case skipBackward(TimeInterval)
    case skipForward(TimeInterval)
    case seek(TimeInterval)
}

/// Abstraction over `AVPlayer` + `AVAudioSession` + `MPNowPlayingInfoCenter` so
/// `TVEpisodeAudioPlayer` state transitions are deterministically unit-testable.
@MainActor
protocol TVEpisodeAudioEngine: AnyObject {
    var delegate: (any TVEpisodeAudioEngineDelegate)? { get set }
    func loadAndPlay(url: URL, title: String, duration: TimeInterval?, startAt: TimeInterval, rate: Float)
    func pause()
    func resume(atRate rate: Float)
    func stop()
    func seek(to seconds: TimeInterval)
    func setPlaybackRate(_ rate: Float)
    func updateNowPlaying(title: String, currentTime: TimeInterval, duration: TimeInterval, playbackRate: Float)
}

/// Injectable persistence for playback speed and per-episode resume positions.
protocol TVEpisodePlaybackStoring: AnyObject {
    func playbackRate() -> Float
    func setPlaybackRate(_ rate: Float)
    func resumePosition(forEpisodeID id: String) -> TimeInterval?
    func setResumePosition(_ time: TimeInterval, forEpisodeID id: String)
    func clearResumePosition(forEpisodeID id: String)
}

/// `UserDefaults` store for tvOS episode playback speed and resume positions.
final class UserDefaultsTVEpisodePlaybackStore: TVEpisodePlaybackStoring {
    static let rateKey = "tv.episode.playbackRate"
    static let positionsKey = "tv.episode.resumePositions"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func playbackRate() -> Float {
        let stored = defaults.object(forKey: Self.rateKey) as? Double
        return EpisodePlaybackCore.sanitizedPlaybackRate(Float(stored ?? Double(EpisodePlaybackCore.defaultPlaybackRate)))
    }

    func setPlaybackRate(_ rate: Float) {
        defaults.set(Double(EpisodePlaybackCore.sanitizedPlaybackRate(rate)), forKey: Self.rateKey)
    }

    func resumePosition(forEpisodeID id: String) -> TimeInterval? {
        guard !id.isEmpty else { return nil }
        let positions = defaults.dictionary(forKey: Self.positionsKey) as? [String: Double] ?? [:]
        guard let value = positions[id], value.isFinite, value > 0 else { return nil }
        return value
    }

    func setResumePosition(_ time: TimeInterval, forEpisodeID id: String) {
        guard !id.isEmpty, time.isFinite, time > 0 else {
            clearResumePosition(forEpisodeID: id)
            return
        }
        var positions = defaults.dictionary(forKey: Self.positionsKey) as? [String: Double] ?? [:]
        positions[id] = time
        defaults.set(positions, forKey: Self.positionsKey)
    }

    func clearResumePosition(forEpisodeID id: String) {
        guard !id.isEmpty else { return }
        var positions = defaults.dictionary(forKey: Self.positionsKey) as? [String: Double] ?? [:]
        guard positions.removeValue(forKey: id) != nil else { return }
        defaults.set(positions, forKey: Self.positionsKey)
    }

    static func resetForUITests(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: rateKey)
        defaults.removeObject(forKey: positionsKey)
    }
}

/// Single shared in-app episode audio player (tvOS).
///
/// Streams Buzzsprout RSS enclosure URLs via `AVPlayer` with `.playback` audio
/// session semantics so episodes keep playing while browsing other screens.
/// Registers MPRemoteCommandCenter play/pause/toggle and ±15 s skip commands so
/// the Siri Remote Play/Pause button and Control Center drive playback.
@MainActor
@Observable
final class TVEpisodeAudioPlayer {
    nonisolated static let skipInterval: TimeInterval = 15

    private(set) var currentEpisode: PodcastEpisode?
    private(set) var currentArtworkURL: URL?
    private(set) var state: TVEpisodePlaybackState = .idle
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var playbackRate: Float

    private let engine: any TVEpisodeAudioEngine
    private let store: any TVEpisodePlaybackStoring
    private let now: () -> TimeInterval
    private let resumeSaveInterval: TimeInterval
    private var lastResumeSaveAt: TimeInterval = 0

    init(
        engine: (any TVEpisodeAudioEngine)? = nil,
        store: (any TVEpisodePlaybackStoring)? = nil,
        now: @escaping () -> TimeInterval = { Date().timeIntervalSinceReferenceDate },
        resumeSaveInterval: TimeInterval = EpisodePlaybackCore.resumeSaveInterval
    ) {
        self.engine = engine ?? AVTVEpisodeAudioEngine()
        self.store = store ?? UserDefaultsTVEpisodePlaybackStore()
        self.now = now
        self.resumeSaveInterval = resumeSaveInterval
        self.playbackRate = EpisodePlaybackCore.sanitizedPlaybackRate(self.store.playbackRate())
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

    func isCurrent(_ episode: PodcastEpisode) -> Bool {
        currentEpisode?.guid == episode.guid
    }

    func isPlaying(_ episode: PodcastEpisode) -> Bool {
        isCurrent(episode) && state == .playing
    }

    func isLoading(_ episode: PodcastEpisode) -> Bool {
        isCurrent(episode) && state == .loading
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
        persistResumePosition(immediately: true)
        engine.stop()
        currentEpisode = episode
        currentArtworkURL = artworkURL
        duration = episode.duration ?? 0
        let startAt = EpisodePlaybackCore.clampedResumeTime(
            store.resumePosition(forEpisodeID: episode.guid),
            duration: duration > 0 ? duration : episode.duration
        )
        currentTime = startAt
        lastResumeSaveAt = now()

        guard let url = EpisodePlaybackCore.audioURL(for: episode) else {
            state = .failed("Audio isn’t available for this episode.")
            return
        }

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
            persistResumePosition(immediately: true)
            engine.pause()
            state = .paused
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
        persistResumePosition(immediately: true)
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
        persistResumePosition(immediately: true)
        syncNowPlaying()
    }

    /// Cycles 1× → 1.25× → 1.5× → 2× → 1× and persists the choice.
    func cyclePlaybackRate() {
        setPlaybackRate(EpisodePlaybackCore.nextPlaybackRate(after: playbackRate))
    }

    /// Applies `rate` immediately when audio is active and stores it for later launches.
    func setPlaybackRate(_ rate: Float) {
        let sanitized = EpisodePlaybackCore.sanitizedPlaybackRate(rate)
        playbackRate = sanitized
        store.setPlaybackRate(sanitized)
        if state == .playing || state == .loading {
            engine.setPlaybackRate(sanitized)
        }
        syncNowPlaying()
    }

    /// Writes the current episode position. Call on pause, stop, episode switch,
    /// and when the app backgrounds.
    func persistResumePosition(immediately: Bool) {
        guard let episode = currentEpisode else { return }
        if EpisodePlaybackCore.shouldClearResumePosition(
            currentTime: currentTime,
            duration: duration > 0 ? duration : nil
        ) {
            store.clearResumePosition(forEpisodeID: episode.guid)
            lastResumeSaveAt = now()
            return
        }
        let timestamp = now()
        if !immediately, timestamp - lastResumeSaveAt < resumeSaveInterval {
            return
        }
        if currentTime > 0 {
            store.setResumePosition(currentTime, forEpisodeID: episode.guid)
        }
        lastResumeSaveAt = timestamp
    }

    /// App moved to the background: flush the current resume position.
    func handleAppBackground() {
        persistResumePosition(immediately: true)
    }

    func skipBackward(_ seconds: TimeInterval = skipInterval) {
        seek(to: currentTime - seconds)
    }

    func skipForward(_ seconds: TimeInterval = skipInterval) {
        seek(to: currentTime + seconds)
    }

    private func syncNowPlaying() {
        guard let episode = currentEpisode else { return }
        engine.updateNowPlaying(
            title: episode.title,
            currentTime: currentTime,
            duration: duration,
            playbackRate: EpisodePlaybackCore.nowPlayingPlaybackRate(
                isPlaying: state == .playing,
                rate: playbackRate
            )
        )
    }
}

extension TVEpisodeAudioPlayer: TVEpisodeAudioEngineDelegate {
    func audioEngineDidChangeState(_ newState: TVEpisodePlaybackState) {
        guard currentEpisode != nil else { return }
        state = newState
        if newState == .playing {
            engine.setPlaybackRate(playbackRate)
        }
        if newState == .paused {
            persistResumePosition(immediately: true)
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
        persistResumePosition(immediately: false)
        syncNowPlaying()
    }

    func audioEngineDidFinishPlaying() {
        guard let episode = currentEpisode else { return }
        store.clearResumePosition(forEpisodeID: episode.guid)
        currentTime = 0
        engine.seek(to: 0)
        engine.pause()
        state = .paused
        syncNowPlaying()
    }

    func audioEngineDidReceiveRemoteCommand(_ command: TVEpisodeRemoteCommand) {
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
final class AVTVEpisodeAudioEngine: TVEpisodeAudioEngine {
    weak var delegate: (any TVEpisodeAudioEngineDelegate)?

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var timeControlObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var itemEndObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var remoteCommandsRegistered = false
    private var wasPlayingBeforeInterruption = false
    private var playbackRate: Float = EpisodePlaybackCore.defaultPlaybackRate

    init() {
        installSessionObservers()
    }

    func loadAndPlay(url: URL, title: String, duration: TimeInterval?, startAt: TimeInterval, rate: Float) {
        tearDownPlayer()
        configureAudioSession()
        installRemoteCommandsIfNeeded()

        playbackRate = EpisodePlaybackCore.sanitizedPlaybackRate(rate)
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = true
        self.player = player

        observe(player: player, item: item)
        let start = max(0, startAt)
        if start > 0 {
            let target = CMTime(seconds: start, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.player === player else { return }
                    player.playImmediately(atRate: self.playbackRate)
                }
            }
        } else {
            player.playImmediately(atRate: playbackRate)
        }
        updateNowPlaying(title: title, currentTime: start, duration: duration ?? 0, playbackRate: 0)
    }

    func pause() {
        player?.pause()
    }

    func resume(atRate rate: Float) {
        configureAudioSession()
        playbackRate = EpisodePlaybackCore.sanitizedPlaybackRate(rate)
        player?.playImmediately(atRate: playbackRate)
    }

    func stop() {
        tearDownPlayer()
        wasPlayingBeforeInterruption = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func seek(to seconds: TimeInterval) {
        guard let player else { return }
        let wasPlaying = player.timeControlStatus == .playing || player.rate > 0
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self, finished, wasPlaying, self.player === player else { return }
                player.playImmediately(atRate: self.playbackRate)
            }
        }
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = EpisodePlaybackCore.sanitizedPlaybackRate(rate)
        guard let player else { return }
        if player.timeControlStatus == .playing || player.rate > 0 {
            player.playImmediately(atRate: playbackRate)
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
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: TVEpisodeAudioPlayer.skipInterval)]
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? TVEpisodeAudioPlayer.skipInterval
            Task { @MainActor [weak self] in
                self?.delegate?.audioEngineDidReceiveRemoteCommand(.skipBackward(interval))
            }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: TVEpisodeAudioPlayer.skipInterval)]
        center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? TVEpisodeAudioPlayer.skipInterval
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
