import SwiftUI
import MRTCore

struct EpisodeDetailView: View {
    let episode: PodcastEpisode
    let catalog: MovieCatalog?
    let show: ShowInfo
    var showArtworkURL: URL? = nil
    /// The feed, for the related movies' episode rows. This episode is always included.
    var episodesByGUID: [String: PodcastEpisode] = [:]
    /// Off when this page was pushed from a movie page, so the two pages
    /// can't push each other forever (back already returns to the movie).
    var showsFilmLink = true

    @Environment(CommunityService.self) private var community
    @Environment(EpisodeAudioPlayer.self) private var audioPlayer: EpisodeAudioPlayer?

    private var movie: Movie? { catalog?.movie(forEpisodeGuid: episode.guid) }
    private var knownEpisodes: [String: PodcastEpisode] { episodesByGUID.merging([episode.guid: episode]) { _, mine in mine } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CleanPro.spacing) {
                header

                if EpisodePlaybackCore.audioURL(for: episode) != nil {
                    VStack(spacing: DS.Space.s) {
                        EpisodePlayButton(episode: episode, showArtworkURL: showArtworkURL, style: .prominent)
                        if let audioPlayer, audioPlayer.isCurrent(episode), let error = audioPlayer.errorMessage {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                        }
                    }
                }

                if !episode.displaySummary.isEmpty || episode.fanMailURL != nil {
                    CleanProSection("About") {
                        if !episode.displaySummary.isEmpty {
                            Text(episode.displaySummary)
                                .textSelection(.enabled)
                                // Never truncate long show notes: grow vertically.
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("episode-about-text")
                        }
                        if let url = episode.fanMailURL {
                            Link(destination: url) {
                                Label("Send us fan mail", systemImage: "envelope")
                            }
                            .accessibilityIdentifier("episode-fan-mail")
                        }
                    }
                }

                // 1.3 Dinners (Option A): between About and Movie Discussed. Hidden
                // entirely for not_found, empty, or unmatched episodes.
                if let dinner = AppDinners.shared.visibleDinner(season: episode.season, episode: episode.episode) {
                    DinnerSection(dinner: dinner)
                }

                if showsFilmLink, let movie {
                    CleanProSection("Movie Discussed") {
                        NavigationLink {
                            MoviePageView(
                                movie: movie,
                                catalog: catalog,
                                episodesByGUID: knownEpisodes,
                                showArtworkURL: showArtworkURL
                            )
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: DS.Space.xs) {
                                    Text(movie.title).font(.body.weight(.semibold))
                                    Text(verbatim: catalog?.subtitle(for: movie) ?? "\(movie.year) · \(movie.genre)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if let entry = AppEnrichment.shared.visibleEntry(forMovieID: movie.id) {
                            Divider()
                            EnrichmentContentView(
                                entry: entry,
                                tags: AppEnrichment.shared.visibleTags(forMovieID: movie.id),
                                synopsisAccessibilityID: "episode-movie-synopsis-text"
                            )
                        }
                    }
                }

                EpisodePollSection(poll: community.poll(forEpisode: episode.guid, show: show))

                // Skipped when pushed from a movie page (that page already shows it).
                if showsFilmLink, let movie {
                    IfYouLikeThisSection(movieId: movie.id, catalog: catalog, episodesByGUID: knownEpisodes, showArtworkURL: showArtworkURL)
                }

                ListenCard(episode: episode, show: show)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background { CleanProBackground() }
        .accessibilityIdentifier("episode-detail")
        .catalogEntity(.episode, id: episode.guid, title: episode.title)
        .navigationTitle(episode.seasonEpisodeLabel ?? "Episode")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(spacing: 16) {
            ArtworkImage(
                urls: ArtworkResolver.candidates(for: episode, showArtwork: showArtworkURL),
                pointSize: 220,
                cornerRadius: DS.Radius.large,
                placeholderSymbol: "mic"
            )
            .frame(width: 220, height: 220)
            .shadow(color: .black.opacity(0.10), radius: 3, y: 2)
            .shadow(color: .black.opacity(0.20), radius: 18, y: 10)
            .accessibilityIdentifier("episode-artwork")

            VStack(spacing: DS.Space.s) {
                Text(episode.title)
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    if let se = episode.seasonEpisodeLabel {
                        Text(se).fontWeight(.semibold)
                    }
                    if let date = episode.pubDate {
                        Text(date, format: .dateTime.month(.abbreviated).day().year())
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }
}
