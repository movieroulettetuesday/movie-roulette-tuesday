import SwiftUI
import MRTCore
import MRTShared

/// Plain "Play episode" button for tvOS episode rows, the episode detail screen,
/// and the movie page's discussed episode. Toggles to "Pause" / "Loading…" while
/// this episode is active in `TVEpisodeAudioPlayer`. Hidden when the episode has
/// no playable audio URL, so old feed caches simply show no button.
struct TVEpisodePlayButton: View {
    enum Style {
        /// Small pill placed beside a list row.
        case compact
        /// Full pill matching the episode detail "Listen" button.
        case prominent
    }

    let episode: PodcastEpisode
    var showArtworkURL: URL? = nil
    var style: Style = .compact

    @Environment(TVEpisodeAudioPlayer.self) private var player: TVEpisodeAudioPlayer?

    private var hasAudio: Bool {
        EpisodePlaybackCore.audioURL(for: episode) != nil
    }

    private var isPlaying: Bool { player?.isPlaying(episode) ?? false }
    private var isLoading: Bool { player?.isLoading(episode) ?? false }

    private var artworkURL: URL? {
        ArtworkResolver.candidates(for: episode, showArtwork: showArtworkURL).first
    }

    private var titleText: String {
        if isLoading { return "Loading…" }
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
                HStack(spacing: style == .compact ? 12 : 18) {
                    if isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: symbolName)
                    }
                    Text(titleText)
                        .lineLimit(1)
                }
            }
            .buttonStyle(TVEpisodePlayButtonStyle(style: style, active: isPlaying || isLoading))
            .accessibilityLabel(isPlaying ? "Pause \(episode.title)" : "Play episode \(episode.title)")
            .accessibilityIdentifier("tv.episode.play.\(episode.guid)")
        }
    }
}

/// Focus-visible pill for `TVEpisodePlayButton`. tvOS 26+ uses glass for the
/// unfocused state; tvOS 17–25 use the Clean Pro pill fill. The focused state is
/// the same white highlight the other tvOS buttons use.
struct TVEpisodePlayButtonStyle: ButtonStyle {
    var style: TVEpisodePlayButton.Style
    var active: Bool

    func makeBody(configuration: Configuration) -> some View {
        TVEpisodePlayPill(configuration: configuration, style: style, active: active)
    }

    private struct TVEpisodePlayPill: View {
        let configuration: ButtonStyleConfiguration
        let style: TVEpisodePlayButton.Style
        let active: Bool
        @Environment(\.isFocused) private var isFocused
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let theme = TVTheme(scheme: scheme)
            let prominent = style == .prominent
            configuration.label
                .font(.system(size: prominent ? 40 : 28, weight: .bold))
                .foregroundStyle(isFocused ? theme.ink : theme.text)
                .padding(.horizontal, prominent ? 0 : DS.Space.xxl)
                .frame(width: prominent ? 420 : nil, height: prominent ? 112 : 84)
                .frame(minWidth: prominent ? nil : 250)
                .background { fill(theme: theme) }
                .overlay(Capsule().strokeBorder(TVPalette.teal.opacity(isFocused ? 0.9 : (active ? 0.6 : 0)), lineWidth: prominent ? 4 : 3))
                .shadow(color: TVPalette.teal.opacity(isFocused ? 0.7 : 0), radius: isFocused ? 24 : 0)
                .scaleEffect(isFocused ? (configuration.isPressed ? 1.03 : 1.07) : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }

        @ViewBuilder
        private func fill(theme: TVTheme) -> some View {
            if isFocused {
                Capsule().fill(TVPalette.white)
            } else if #available(tvOS 26.0, *) {
                Color.clear
                    .glassEffect(.regular.tint(Color.black.opacity(theme.isDark ? 0.35 : 0.08)).interactive(), in: Capsule())
            } else {
                Capsule().fill(theme.pill)
            }
        }
    }
}

/// Now Playing banner docked at the bottom of the tvOS app while an episode is
/// active (loading, playing, paused, or showing a load error). Its buttons are
/// normal focus targets, so the Siri Remote can move down to them; the remote's
/// Play/Pause button is handled through MPRemoteCommandCenter.
struct TVEpisodeNowPlayingBar: View {
    @Environment(TVEpisodeAudioPlayer.self) private var player: TVEpisodeAudioPlayer?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let player, player.isActive, let episode = player.currentEpisode {
            let theme = TVTheme(scheme: scheme)
            HStack(spacing: DS.Space.xxl) {
                ArtworkImage(
                    urls: player.currentArtworkURL.map { [$0] } ?? [],
                    pointSize: 96,
                    cornerRadius: DS.Radius.medium,
                    placeholderSymbol: "mic"
                )
                .frame(width: 96, height: 96)

                VStack(alignment: .leading, spacing: DS.Space.m) {
                    Text("Now Playing")
                        .font(.system(size: 23, weight: .heavy))
                        .foregroundStyle(theme.secondary)
                    Text(episode.title)
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                    subtitle(for: player, theme: theme)
                    if player.duration > 0, player.errorMessage == nil {
                        ProgressView(value: player.progress)
                            .tint(Brand.teal)
                            .accessibilityLabel("Playback position")
                            .accessibilityValue(EpisodePlaybackCore.formatTime(player.currentTime))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                controls(for: player)
            }
            .padding(.horizontal, DS.Space.xxl)
            .padding(.vertical, DS.Space.xl)
            .background { bannerBackground(theme: theme) }
            .padding(.horizontal, 80)
            .padding(.bottom, DS.Space.xxl)
            .focusSection()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tv.episode.nowPlaying")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private func bannerBackground(theme: TVTheme) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous)
        if #available(tvOS 26.0, *) {
            Color.clear
                .glassEffect(.regular.tint(Color.black.opacity(theme.isDark ? 0.4 : 0.06)), in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay(shape.strokeBorder(theme.cardStroke, lineWidth: 2))
        }
    }

    @ViewBuilder
    private func subtitle(for player: TVEpisodeAudioPlayer, theme: TVTheme) -> some View {
        if let error = player.errorMessage {
            Text(error)
                .font(.system(size: 26))
                .foregroundStyle(.red)
                .lineLimit(1)
        } else if player.isLoading {
            Text("Loading episode…")
                .font(.system(size: 26))
                .foregroundStyle(theme.secondary)
        } else if player.duration > 0 {
            Text("\(EpisodePlaybackCore.formatTime(player.currentTime)) · -\(EpisodePlaybackCore.formatTime(player.remainingTime))")
                .font(.system(size: 26).monospacedDigit())
                .foregroundStyle(theme.secondary)
        } else {
            Text(EpisodePlaybackCore.formatTime(player.currentTime))
                .font(.system(size: 26).monospacedDigit())
                .foregroundStyle(theme.secondary)
        }
    }

    private func controls(for player: TVEpisodeAudioPlayer) -> some View {
        HStack(spacing: DS.Space.xl) {
            if player.errorMessage == nil {
                Button {
                    player.skipBackward()
                } label: {
                    Image(systemName: "gobackward.15")
                }
                .buttonStyle(TVNowPlayingControlStyle())
                .accessibilityLabel("Back 15 seconds")
                .accessibilityIdentifier("tv.nowPlaying.skipBack")
            }

            Button {
                if let episode = player.currentEpisode {
                    player.togglePlayPause(for: episode, artworkURL: player.currentArtworkURL)
                }
            } label: {
                if player.isLoading {
                    ProgressView()
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                }
            }
            .buttonStyle(TVNowPlayingControlStyle())
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier("tv.nowPlaying.playPause")

            if player.errorMessage == nil {
                Button {
                    player.skipForward()
                } label: {
                    Image(systemName: "goforward.15")
                }
                .buttonStyle(TVNowPlayingControlStyle())
                .accessibilityLabel("Forward 15 seconds")
                .accessibilityIdentifier("tv.nowPlaying.skipForward")
            }

            if player.errorMessage == nil {
                TVEpisodePlaybackSpeedButton()
            }

            Button {
                player.stop()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(TVNowPlayingControlStyle())
            .accessibilityLabel("Close player")
            .accessibilityIdentifier("tv.nowPlaying.close")
        }
    }
}

/// Focusable playback-speed toggle: 1× → 1.25× → 1.5× → 2× → 1×.
struct TVEpisodePlaybackSpeedButton: View {
    enum Style {
        case nowPlaying
        case detail
    }

    var style: Style = .nowPlaying
    @Environment(TVEpisodeAudioPlayer.self) private var player: TVEpisodeAudioPlayer?

    var body: some View {
        if let player {
            let label = EpisodePlaybackCore.playbackRateLabel(player.playbackRate)
            Button {
                player.cyclePlaybackRate()
            } label: {
                Text(label)
                    .font(.system(size: style == .detail ? 32 : 28, weight: .bold).monospacedDigit())
                    .lineLimit(1)
            }
            .buttonStyle(TVEpisodePlaybackSpeedButtonStyle(style: style))
            .accessibilityLabel("Playback speed \(label)")
            .accessibilityHint("Select to change playback speed")
            .accessibilityIdentifier(style == .detail ? "tv.episode.speed" : "tv.nowPlaying.speed")
        }
    }
}

struct TVEpisodePlaybackSpeedButtonStyle: ButtonStyle {
    var style: TVEpisodePlaybackSpeedButton.Style

    func makeBody(configuration: Configuration) -> some View {
        TVEpisodePlaybackSpeedPill(configuration: configuration, style: style)
    }

    private struct TVEpisodePlaybackSpeedPill: View {
        let configuration: ButtonStyleConfiguration
        let style: TVEpisodePlaybackSpeedButton.Style
        @Environment(\.isFocused) private var isFocused
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let theme = TVTheme(scheme: scheme)
            let detail = style == .detail
            configuration.label
                .foregroundStyle(isFocused ? theme.ink : theme.text)
                .frame(width: detail ? 160 : 120, height: detail ? 112 : 88)
                .background(Capsule().fill(isFocused ? TVPalette.white : theme.pill))
                .overlay(Capsule().strokeBorder(TVPalette.teal.opacity(isFocused ? 0.9 : 0), lineWidth: detail ? 4 : 3))
                .shadow(color: TVPalette.teal.opacity(isFocused ? 0.7 : 0), radius: isFocused ? 20 : 0)
                .scaleEffect(isFocused ? (configuration.isPressed ? 1.04 : 1.08) : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}

/// Clear movie-page control: "Play Episode", or live Playing / Paused / Loading
/// while that episode is active in `TVEpisodeAudioPlayer`.
struct TVMoviePlayEpisodeButton: View {
    let episode: PodcastEpisode
    var showArtworkURL: URL? = nil

    @Environment(TVEpisodeAudioPlayer.self) private var player: TVEpisodeAudioPlayer?

    private var hasAudio: Bool {
        EpisodePlaybackCore.audioURL(for: episode) != nil
    }

    private var isPlaying: Bool { player?.isPlaying(episode) ?? false }
    private var isLoading: Bool { player?.isLoading(episode) ?? false }
    private var isPaused: Bool {
        guard let player else { return false }
        return player.isCurrent(episode) && player.state == .paused
    }

    private var artworkURL: URL? {
        ArtworkResolver.candidates(for: episode, showArtwork: showArtworkURL).first
    }

    private var titleText: String {
        if isLoading { return "Loading" }
        if isPlaying { return "Playing" }
        if isPaused { return "Paused" }
        return "Play Episode"
    }

    private var symbolName: String {
        if isPlaying { return "pause.fill" }
        return "play.fill"
    }

    var body: some View {
        if hasAudio, let player {
            Button {
                player.togglePlayPause(for: episode, artworkURL: artworkURL)
            } label: {
                HStack(spacing: 18) {
                    if isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: symbolName)
                    }
                    Text(titleText)
                        .lineLimit(1)
                }
            }
            .buttonStyle(TVEpisodePlayButtonStyle(style: .prominent, active: isPlaying || isLoading || isPaused))
            .accessibilityLabel("\(titleText) \(episode.title)")
            .accessibilityIdentifier("tv.movie.playEpisode")
        }
    }
}

/// Round focusable control inside the Now Playing banner.
struct TVNowPlayingControlStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TVNowPlayingControl(configuration: configuration)
    }

    private struct TVNowPlayingControl: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let theme = TVTheme(scheme: scheme)
            configuration.label
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(isFocused ? theme.ink : theme.text)
                .frame(width: 88, height: 88)
                .background(Circle().fill(isFocused ? TVPalette.white : theme.pill))
                .shadow(color: TVPalette.teal.opacity(isFocused ? 0.7 : 0), radius: isFocused ? 20 : 0)
                .scaleEffect(isFocused ? (configuration.isPressed ? 1.04 : 1.1) : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}
