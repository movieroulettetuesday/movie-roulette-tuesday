import SwiftUI
import MRTCore
import MRTShared

/// Episode page (mockup 06). Listen opens Apple Podcasts. The tab bar stays hidden.
struct TVEpisodeDetailView: View {
    let episode: PodcastEpisode
    let catalog: MovieCatalog?
    let showArtworkURL: URL?
    var showsNew = false
    /// If You Like This (1.2 parity): off when this episode was opened from a movie page.
    var showsRelated = true
    var onOpenMovie: (Movie) -> Void
    var onOpenRelated: (Movie) -> Void = { _ in }
    /// 1.3: Select on a tag chip in Movie Discussed opens the Movies tab filtered by that tag.
    var onSelectTag: (String) -> Void = { TVTagFilterRoute.open($0) }
    var onBack: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @State private var openNote: String?
    @FocusState private var focus: Control?

    @Environment(TVEpisodeAudioPlayer.self) private var audioPlayer: TVEpisodeAudioPlayer?
    private enum Control: Hashable { case play, speed, listen, movie }
    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private var show: ShowInfo { catalog?.showInfo ?? .mrt }
    private var movie: Movie? { catalog?.movie(forEpisodeGuid: episode.guid) }
    private var apple: AppleEpisodeLinks { .shared }
    /// Land on "Play episode" when the episode can stream in the app, else on "Listen".
    private var initialControl: Control {
        EpisodePlaybackCore.audioURL(for: episode) != nil ? .play : .listen
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: DS.Space.xxl) {
                TVBackHeader(title: "Episodes", action: onBack)
                HStack(alignment: .center, spacing: 72) {
                    ArtworkImage(
                        urls: ArtworkResolver.candidates(for: episode, showArtwork: showArtworkURL),
                        pointSize: 560,
                        cornerRadius: DS.Radius.medium,
                        placeholderSymbol: "mic"
                    )
                    .frame(width: 520, height: 520)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
                    details
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                // 1.3 Dinners (Option A): between the episode description and Movie Discussed.
                // Hidden entirely (no heading, card or gap) for not_found, empty, or unmatched episodes.
                if let dinner = TVDinners.shared.visibleDinner(season: episode.season, episode: episode.episode) {
                    TVDinnerSection(dinner: dinner)
                }

                // 1.3 "Movie Discussed" (same placement rule as iPhone): skipped when this episode
                // was opened from a movie page.
                if showsRelated, let movie {
                    movieDiscussed(movie)
                    TVIfYouLikeThisRow(movieId: movie.id, catalog: catalog, onOpen: onOpenRelated)
                }
                Text("MENU Back to Episodes")
                    .font(.system(size: 26))
                    .foregroundStyle(theme.secondary)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 90)
            .padding(.top, 64)
            .padding(.bottom, 180)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.screen.episode")
        .defaultFocus($focus, initialControl)
        .onAppear { focus = initialControl }
        .onExitCommand(perform: onBack)
        .task(id: episode.guid) { await apple.ensure(guid: episode.guid, show: show) }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            HStack(spacing: DS.Space.l) {
                if showsNew {
                    Text("NEW")
                        .font(.system(size: 23, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Space.m)
                        .padding(.vertical, DS.Space.xs)
                        .background(Capsule().fill(Brand.tealDark))
                }
                Text(TVFormat.episodeMeta(episode))
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(theme.secondary)
            }
            Text(episode.title)
                .font(.system(size: 84, weight: .bold))
                .foregroundStyle(theme.text)
                .lineLimit(3)
                .minimumScaleFactor(0.5)
                .accessibilityIdentifier("tv.episode.title")
            if let movie {
                HStack(spacing: DS.Space.l) {
                    ForEach(movie.categories, id: \.self) { id in
                        if let category = catalog?.category(withId: id) {
                            TVCategoryChip(category: category, text: category.name, size: 28)
                        }
                    }
                }
            }
            Text(episode.displaySummary)
                .font(.system(size: 32))
                .foregroundStyle(theme.secondary)
                .lineLimit(6)
            VStack(alignment: .leading, spacing: DS.Space.l) {
                HStack(spacing: DS.Space.xxl) {
                    TVEpisodePlayButton(episode: episode, showArtworkURL: showArtworkURL, style: .prominent)
                        .focused($focus, equals: .play)
                    if EpisodePlaybackCore.audioURL(for: episode) != nil {
                        TVEpisodePlaybackSpeedButton(style: .detail)
                            .focused($focus, equals: .speed)
                    }
                    Button(action: listen) {
                        Label("Listen", systemImage: "play.fill")
                    }
                    .buttonStyle(TVPillButtonStyle(width: 420, height: 112))
                    .focused($focus, equals: .listen)
                    .accessibilityIdentifier("tv.episode.listen")
                }
                if let movie {
                    Button { onOpenMovie(movie) } label: { Text("Movie Page") }
                        .buttonStyle(TVPillButtonStyle(primary: false, width: 380, height: 112))
                        .focused($focus, equals: .movie)
                        .accessibilityIdentifier("tv.episode.movie")
                }
            }
            .padding(.top, DS.Space.s)
            .focusSection()
            if let audioPlayer, audioPlayer.isCurrent(episode), let error = audioPlayer.errorMessage {
                Text(error)
                    .font(.system(size: 26))
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("tv.episode.playError")
            }
            Label(openNote ?? "Opens in Apple Podcasts", systemImage: "apple.logo")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(theme.secondary)
                .accessibilityIdentifier("tv.episode.listenHint")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Movie Discussed" card: the movie row (opens the movie page) and, when the movie has a
    /// visible (high + medium) enrichment entry, a divider plus its synopsis and tag chips.
    /// Low-confidence or missing entries leave the card as the plain movie row.
    private func movieDiscussed(_ movie: Movie) -> some View {
        let entry = TVEnrichment.shared.visibleEntry(forMovieID: movie.id)
        return VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("Movie Discussed")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(theme.text)
                .accessibilityIdentifier("tv.episode.movieDiscussed.heading")
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                Button { onOpenMovie(movie) } label: {
                    HStack(spacing: DS.Space.xl) {
                        VStack(alignment: .leading, spacing: DS.Space.s) {
                            Text(movie.title)
                                .font(.system(size: 34, weight: .semibold))
                            Text(verbatim: catalog?.subtitle(for: movie) ?? "\(movie.year) · \(movie.genre)")
                                .font(.system(size: 26, weight: .medium))
                        }
                        Spacer(minLength: DS.Space.s)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 26, weight: .bold))
                    }
                }
                .buttonStyle(TVRowButtonStyle())
                .accessibilityIdentifier("tv.episode.movieDiscussed.movie")

                if let entry {
                    Rectangle()
                        .fill(theme.cardStroke)
                        .frame(height: 2)
                    TVEnrichmentContentView(
                        entry: entry,
                        tags: TVEnrichment.shared.visibleTags(forMovieID: movie.id),
                        synopsisAccessibilityID: "tv.episode.movieSynopsis.text",
                        onSelectTag: onSelectTag
                    )
                }
            }
            .padding(DS.Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.episode.movieDiscussed")
    }

    private func listen() {
        let link = apple.link(forGUID: episode.guid, show: show)
        guard let url = link?.url ?? PodcastLinks.appleShow(show: show) else {
            openNote = "Apple Podcasts isn’t available for this episode."
            return
        }
        openNote = link?.isExactEpisode == false
            ? "Opens the show in Apple Podcasts"
            : "Opens in Apple Podcasts"
        TVOpen.first(of: [url], with: openURL, failure: "Couldn’t open Apple Podcasts.") { openNote = $0 }
    }
}
