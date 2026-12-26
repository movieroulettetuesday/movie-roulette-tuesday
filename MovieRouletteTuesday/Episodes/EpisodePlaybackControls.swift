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
    private var isCurrent: Bool { player?.isCurrent(episode) ?? false }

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
                switch style {
                case .compact:
                    compactLabel
                case .prominent:
                    prominentLabel
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isPlaying ? "Pause \(episode.title)" : "Play episode \(episode.title)")
            .accessibilityIdentifier("episode-play-\(episode.guid)")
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
}

/// Compact floating Clean Pro mini-player bar docked above the tab bar whenever
/// an episode is active (loading, playing, paused, or showing a load error).
struct EpisodeMiniPlayerBar: View {
    /// True when the bar is hosted in the iOS 26+ tab-bar bottom accessory,
    /// which already supplies the Liquid Glass layer.
    var docked: Bool = false
    @Environment(EpisodeAudioPlayer.self) private var player: EpisodeAudioPlayer?
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0

    var body: some View {
        if let player, player.isActive, let episode = player.currentEpisode {
            VStack(spacing: DS.Space.s) {
                HStack(spacing: DS.Space.s) {
                    ArtworkImage(
                        urls: player.currentArtworkURL.map { [$0] } ?? [],
                        pointSize: 38,
                        cornerRadius: DS.Radius.small,
                        placeholderSymbol: "mic"
                    )
                    .frame(width: 38, height: 38)
                    .dsClipNested(fallbackRadius: DS.Radius.small)

                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text(episode.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        subtitle(for: player)
                    }

                    Spacer(minLength: DS.Space.xs)

                    controls(for: player)
                }

                if player.duration > 0, player.errorMessage == nil {
                    scrubber(for: player)
                }
            }
            .padding(.horizontal, docked ? DS.Space.s : DS.Space.m)
            .padding(.vertical, docked ? DS.Space.xs : DS.Space.s)
            .modifier(MiniPlayerChrome(docked: docked))
            .padding(.horizontal, docked ? 0 : DS.Space.m)
            .padding(.bottom, docked ? 0 : DS.Space.s)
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
        } else if player.isLoading {
            Text("Loading episode…")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if player.duration > 0 {
            let elapsed = isScrubbing ? scrubValue * player.duration : player.currentTime
            let remaining = max(0, player.duration - elapsed)
            Text("\(EpisodePlaybackCore.formatTime(elapsed)) · -\(EpisodePlaybackCore.formatTime(remaining))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        } else {
            Text(EpisodePlaybackCore.formatTime(player.currentTime))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private func controls(for player: EpisodeAudioPlayer) -> some View {
        HStack(spacing: DS.Space.xs) {
            if player.errorMessage == nil {
                Button {
                    player.skipBackward()
                } label: {
                    Image(systemName: "gobackward.15")
                        .font(.subheadline.weight(.semibold))
                        .dsMinimumTapTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back 15 seconds")
                .accessibilityIdentifier("mini-player-skip-back")
            }

            Button {
                if let ep = player.currentEpisode {
                    player.togglePlayPause(for: ep, artworkURL: player.currentArtworkURL)
                }
            } label: {
                if player.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .dsMinimumTapTarget()
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.body.weight(.semibold))
                        .dsMinimumTapTarget()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier("mini-player-play-pause")

            if player.errorMessage == nil {
                Button {
                    player.skipForward()
                } label: {
                    Image(systemName: "goforward.15")
                        .font(.subheadline.weight(.semibold))
                        .dsMinimumTapTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Forward 15 seconds")
                .accessibilityIdentifier("mini-player-skip-forward")
            }

            Button {
                player.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .dsMinimumTapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close player")
            .accessibilityIdentifier("mini-player-close")
        }
    }

    private func scrubber(for player: EpisodeAudioPlayer) -> some View {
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
        .controlSize(.mini)
        .accessibilityLabel("Playback position")
        .accessibilityIdentifier("mini-player-scrubber")
    }
}

/// Docked iOS 26+ bars sit in the tab accessory glass; floating bars keep
/// their own chrome and nest inner artwork concentrically.
private struct MiniPlayerChrome: ViewModifier {
    let docked: Bool

    func body(content: Content) -> some View {
        if docked {
            content.dsCardContainer(radius: DS.Radius.large)
        } else {
            content
                .dsCardContainer(radius: DS.Radius.large)
                .lgFloatingChrome(cornerRadius: DS.Radius.large)
        }
    }
}
