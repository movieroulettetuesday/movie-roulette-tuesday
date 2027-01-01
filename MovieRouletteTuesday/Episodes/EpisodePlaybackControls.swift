import SwiftUI
import MRTCore

/// Plain "Play episode" button used on episode rows, episode detail, and movie pages.
/// Toggles to "Pause" / loading state when this episode is active in `EpisodeAudioPlayer`.
struct EpisodePlayButton: View {
    enum Style {
        /// Compact pill for list rows and movie-page episode rows.
        case compact
        /// Full-width Clean Pro primary button for the episode detail header.
        case prominent
        /// Full-width movie-page control labeled Play Episode, with live Playing / Paused / Loading.
        case movieProminent
    }

    let episode: PodcastEpisode
    var showArtworkURL: URL? = nil
    var style: Style = .compact

    @Environment(EpisodeAudioPlayer.self) private var player: EpisodeAudioPlayer?

    private var hasAudio: Bool {
        EpisodePlaybackCore.audioURL(for: episode) != nil
    }

    private var isPlaying: Bool { player?.isPlaying(episode) ?? false }
    private var isLoading: Bool { player?.isLoading(episode) ?? false }
    private var isPaused: Bool { player?.isPaused(episode) ?? false }
    private var isCurrent: Bool { player?.isCurrent(episode) ?? false }

    private var artworkURL: URL? {
        ArtworkResolver.candidates(for: episode, showArtwork: showArtworkURL).first
    }

    private var titleText: String {
        if isLoading { return "Loading…" }
        if style == .movieProminent {
            if isPlaying { return "Playing" }
            if isPaused { return "Paused" }
            return "Play Episode"
        }
        if isPlaying { return "Pause" }
        return "Play episode"
    }

    private var symbolName: String {
        isPlaying ? "pause.fill" : "play.fill"
    }

    var body: some View {
        if hasAudio, let player {
            Button {
                player.togglePlayPause(for: episode, artworkURL: artworkURL)
            } label: {
                switch style {
                case .compact:
                    compactLabel
                case .prominent, .movieProminent:
                    prominentLabel
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(accessibilityLabelText)
            .accessibilityHint(accessibilityHintText)
            .accessibilityIdentifier(style == .movieProminent ? "movie-play-episode" : "episode-play-\(episode.guid)")
        }
    }

    private var compactLabel: some View {
        HStack(spacing: DS.Space.s) {
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Image(systemName: symbolName)
                    .font(.caption.weight(.semibold))
            }
            Text(titleText)
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(isCurrent ? Color.white : Color.primary)
        .padding(.horizontal, DS.Space.m)
        .padding(.vertical, DS.Space.xs)
        .background(
            isCurrent ? AnyShapeStyle(Brand.tealDark) : AnyShapeStyle(Color(uiColor: .tertiarySystemFill)),
            in: Capsule()
        )
        .dsChipTapTarget()
        .frame(minWidth: DS.Space.minTap, minHeight: DS.Space.minTap)
    }

    private var prominentLabel: some View {
        HStack(spacing: 8) {
            if isLoading {
                ProgressView()
                    .tint(.white)
                    .controlSize(.small)
            } else {
                Image(systemName: symbolName)
                    .font(.subheadline.weight(.semibold))
            }
            Text(titleText)
                .font(.subheadline.weight(.semibold))
            if !isLoading, let duration = episode.duration, !isCurrent {
                Text("· \(EpisodePlaybackCore.formatTime(duration))")
                    .font(.subheadline)
                    .opacity(0.85)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Space.m)
        .padding(.horizontal, DS.Space.l)
        .background(Brand.tealDark, in: RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous))
        .dsCardContainer(radius: DS.Radius.medium)
    }

    private var accessibilityLabelText: String {
        if isLoading { return "Loading \(episode.title)" }
        if isPlaying { return "Pause \(episode.title)" }
        if isPaused { return "Resume \(episode.title)" }
        if style == .movieProminent { return "Play Episode \(episode.title)" }
        return "Play episode \(episode.title)"
    }

    private var accessibilityHintText: String {
        if isPlaying { return "Pauses this episode in the app" }
        if isPaused { return "Resumes this episode in the app" }
        return "Plays this episode in the app"
    }
}

/// Compact mini-player: artwork, title + time, Play/Pause, and Close.
/// Docked in the iOS 26+ tab accessory glass; floating above the tab bar on
/// iOS 17–25. Skip ±15 and the scrubber live in `EpisodeNowPlayingSheet`.
struct EpisodeMiniPlayerBar: View {
    /// True when the bar is hosted in the iOS 26+ tab-bar bottom accessory,
    /// which already supplies the Liquid Glass layer.
    var docked: Bool = false
    @Environment(EpisodeAudioPlayer.self) private var player: EpisodeAudioPlayer?
    @Environment(\.openEpisodeNowPlaying) private var openNowPlaying

    var body: some View {
        if let player, player.isActive, let episode = player.currentEpisode {
            HStack(alignment: .center, spacing: DS.Space.s) {
                Button(action: openNowPlaying) {
                    HStack(alignment: .center, spacing: DS.Space.s) {
                        ArtworkImage(
                            urls: player.currentArtworkURL.map { [$0] } ?? [],
                            pointSize: docked ? 32 : 38,
                            cornerRadius: DS.Radius.small,
                            placeholderSymbol: "mic"
                        )
                        .frame(width: docked ? 32 : 38, height: docked ? 32 : 38)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))

                        VStack(alignment: .leading, spacing: DS.Space.xs) {
                            Text(episode.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            subtitle(for: player)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(episode.title), \(compactTimeLabel(for: player))")
                .accessibilityHint("Opens the full player")
                .accessibilityIdentifier("mini-player-open")

                compactControls(for: player)
            }
            .modifier(MiniPlayerChrome(docked: docked))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("episode-mini-player")
        }
    }

    @ViewBuilder
    private func subtitle(for player: EpisodeAudioPlayer) -> some View {
        if let error = player.errorMessage {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(1)
        } else if player.duration > 0 {
            Text("\(EpisodePlaybackCore.formatTime(player.currentTime)) · -\(EpisodePlaybackCore.formatTime(player.remainingTime))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        } else if player.isLoading {
            Text("Loading episode…")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Text(EpisodePlaybackCore.formatTime(player.currentTime))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private func compactTimeLabel(for player: EpisodeAudioPlayer) -> String {
        if let error = player.errorMessage { return error }
        if player.duration > 0 {
            return "\(EpisodePlaybackCore.formatTime(player.currentTime)) elapsed, \(EpisodePlaybackCore.formatTime(player.remainingTime)) remaining"
        }
        if player.isLoading { return "Loading episode" }
        return EpisodePlaybackCore.formatTime(player.currentTime)
    }

    private func compactControls(for player: EpisodeAudioPlayer) -> some View {
        HStack(spacing: 0) {
            Button {
                if let ep = player.currentEpisode {
                    player.togglePlayPause(for: ep, artworkURL: player.currentArtworkURL)
                }
            } label: {
                Group {
                    if player.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.body.weight(.semibold))
                    }
                }
                .frame(width: DS.Space.minTap, height: DS.Space.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier("mini-player-play-pause")

            Button {
                player.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: DS.Space.minTap, height: DS.Space.minTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close player")
            .accessibilityIdentifier("mini-player-close")
        }
    }
}

/// Full player presented from the compact mini-player. Keeps skip ±15,
/// the scrubber, Play/Pause, and Close.
struct EpisodeNowPlayingSheet: View {
    @Environment(EpisodeAudioPlayer.self) private var player: EpisodeAudioPlayer?
    @Environment(\.dismiss) private var dismiss
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0

    var body: some View {
        NavigationStack {
            Group {
                if let player, player.isActive, let episode = player.currentEpisode {
                    playerBody(player: player, episode: episode)
                } else {
                    ContentUnavailableView("Nothing Playing", systemImage: "mic.slash")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { CleanProBackground() }
            .navigationTitle("Now Playing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .dsMinimumTapTarget()
                    }
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("now-playing-close")
                }
            }
        }
        .onChange(of: player?.isActive) { _, active in
            if active != true { dismiss() }
        }
    }

    private func playerBody(player: EpisodeAudioPlayer, episode: PodcastEpisode) -> some View {
        VStack(spacing: DS.Space.xl) {
            Spacer(minLength: DS.Space.l)

            ArtworkImage(
                urls: player.currentArtworkURL.map { [$0] } ?? [],
                pointSize: 220,
                cornerRadius: DS.Radius.large,
                placeholderSymbol: "mic"
            )
            .frame(width: 220, height: 220)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 16, y: 8)

            VStack(spacing: DS.Space.xs) {
                Text(episode.title)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                if let error = player.errorMessage {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, DS.Space.l)

            if player.duration > 0, player.errorMessage == nil {
                VStack(spacing: DS.Space.xs) {
                    Slider(
                        value: Binding(
                            get: { isScrubbing ? scrubValue : player.progress },
                            set: { scrubValue = $0 }
                        ),
                        in: 0...1,
                        onEditingChanged: { editing in
                            isScrubbing = editing
                            if !editing {
                                player.seek(to: scrubValue * player.duration)
                            }
                        }
                    )
                    .tint(Brand.tealDark)
                    .accessibilityLabel("Playback position")
                    .accessibilityIdentifier("now-playing-scrubber")

                    HStack {
                        Text(EpisodePlaybackCore.formatTime(isScrubbing ? scrubValue * player.duration : player.currentTime))
                        Spacer()
                        Text("-\(EpisodePlaybackCore.formatTime(isScrubbing ? max(0, player.duration - scrubValue * player.duration) : player.remainingTime))")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, DS.Space.xl)
            }

            HStack(spacing: DS.Space.xxl) {
                if player.errorMessage == nil {
                    Button {
                        player.skipBackward()
                    } label: {
                        Image(systemName: "gobackward.15")
                            .font(.title.weight(.semibold))
                            .frame(width: DS.Space.minTap, height: DS.Space.minTap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back 15 seconds")
                    .accessibilityIdentifier("now-playing-skip-back")
                }

                Button {
                    player.togglePlayPause(for: episode, artworkURL: player.currentArtworkURL)
                } label: {
                    Group {
                        if player.isLoading {
                            ProgressView()
                                .controlSize(.regular)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.largeTitle.weight(.semibold))
                        }
                    }
                    .frame(width: 64, height: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("now-playing-play-pause")

                if player.errorMessage == nil {
                    Button {
                        player.skipForward()
                    } label: {
                        Image(systemName: "goforward.15")
                            .font(.title.weight(.semibold))
                            .frame(width: DS.Space.minTap, height: DS.Space.minTap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Forward 15 seconds")
                    .accessibilityIdentifier("now-playing-skip-forward")
                }
            }

            Button {
                player.cyclePlaybackRate()
            } label: {
                Text(EpisodePlaybackRate.label(for: player.playbackRate))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .frame(minWidth: DS.Space.minTap, minHeight: DS.Space.minTap)
                    .padding(.horizontal, DS.Space.m)
                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Playback speed, \(EpisodePlaybackRate.accessibilityLabel(for: player.playbackRate))")
            .accessibilityHint("Cycles playback speed")
            .accessibilityIdentifier("now-playing-speed")

            Spacer(minLength: DS.Space.l)
        }
        .padding(.bottom, DS.Space.l)
    }
}

/// Opens the full episode player sheet from the compact mini-player.
private struct OpenEpisodeNowPlayingKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var openEpisodeNowPlaying: () -> Void {
        get { self[OpenEpisodeNowPlayingKey.self] }
        set { self[OpenEpisodeNowPlayingKey.self] = newValue }
    }
}

/// Docked iOS 26+ bars sit centered in the tab accessory glass with no extra
/// chrome, padding stack, or safe-area inset. Floating bars keep their own
/// Liquid Glass / Clean Pro card above the tab bar.
private struct MiniPlayerChrome: ViewModifier {
    let docked: Bool

    func body(content: Content) -> some View {
        if docked {
            content
                .padding(.horizontal, DS.Space.m)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                // The accessory host can inherit a bottom safe-area inset that
                // shoves the row upward and clips the capsule's top edge.
                .ignoresSafeArea()
        } else {
            content
                .padding(.horizontal, DS.Space.m)
                .padding(.vertical, DS.Space.s)
                .dsCardContainer(radius: DS.Radius.large)
                .lgFloatingChrome(cornerRadius: DS.Radius.large)
                .padding(.horizontal, DS.Space.m)
                .padding(.bottom, DS.Space.s)
        }
    }
}
