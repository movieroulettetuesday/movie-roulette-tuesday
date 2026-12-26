import SwiftUI
import UIKit
import MRTCore

/// Movie detail — catalog facts, linked episodes, local spin count.
struct MoviePageView: View {
    static let whereToWatchAnchor = "where-to-watch"
    let movie: Movie
    let catalog: MovieCatalog?
    var episodesByGUID: [String: PodcastEpisode] = [:]
    var showArtworkURL: URL? = nil
    /// When true (Movies tab), episode rows are value links
    /// (`MoviesRoute.episode`) that push the episode page in the same stack.
    /// Other hosts (reveal sheet, Episodes tab) keep plain rows.
    /// Default: the film card inside an episode page (no episode links).
    var context: MoviePageContext = .episodeDetail
    private var linksEpisodes: Bool { context.linksEpisodes }

    @Environment(PersonalRatingsStore.self) private var personal
    /// The app's one spin log (`SpinHistoryStore.shared`, injected at the root).
    /// Read here, not passed in, so every host shows the same live count.
    @Environment(SpinHistoryStore.self) private var history
    private var spinCount: Int { history.stats.spinCount(forMovie: movie.id) }
    @Environment(CommunityService.self) private var community
    @AppStorage(AppSettings.autoShareRatings) private var autoShareRatings = false
    @Environment(\.colorScheme) private var colorScheme

    private var show: ShowInfo { catalog?.showInfo ?? .mrt }
    private var myRating: Int? { personal.halfStars(for: movie.id) }

    /// Rate after watching (1.2): an inline "How was it?" line until a rating is set.
    @State private var ratePrompt = false

    private var statusBinding: Binding<WatchStatus?> {
        Binding(
            get: { personal.status(for: movie.id) },
            set: { new in
                let old = personal.status(for: movie.id)
                if RateAfterWatching.shouldPrompt(from: old, to: new, halfStars: personal.halfStars(for: movie.id)) {
                    ratePrompt = true
                }
                personal.setStatus(new, for: movie.id)
            }
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: CleanPro.spacing) {
                header

                playEpisodeSection

                synopsisSection

                episodesSection

                WhereToWatchSection(movie: movie, offerLinks: catalog?.offerLinks ?? [:])
                    .id(Self.whereToWatchAnchor)

                yourTake

                ListenerRatingSection(movieId: movie.id, myRating: myRating)

                IfYouLikeThisSection(movieId: movie.id, catalog: catalog, episodesByGUID: episodesByGUID,
                                     showArtworkURL: showArtworkURL, context: context)

                CleanProSection("Categories") {
                    ForEach(movie.categories, id: \.self) { id in
                        let cat = catalog?.category(withId: id)
                        HStack(spacing: DS.Space.s) {
                            Circle()
                                .fill(CleanPro.category(cat))
                                .frame(width: 10, height: 10)
                            Text(cat?.displayName ?? id)
                        }
                    }
                }

                if FeatureFlags.showHostRatings {
                    CleanProSection("Host Rating") {
                        Text(movie.hostRating.map { $0.formatted() } ?? "The hosts haven’t scored this one in the app yet.")
                            .foregroundStyle(movie.hostRating == nil ? .secondary : .primary)
                    }
                }

                listenSection
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        // Where to Watch alert tap: open at the Where to Watch section.
        .task(id: movie.id) {
            guard AppRouter.shared.pendingWhereToWatchMovieID == movie.id else { return }
            AppRouter.shared.pendingWhereToWatchMovieID = nil
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation { proxy.scrollTo(Self.whereToWatchAnchor, anchor: .top) }
        }
        }
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                CleanProBackground()
                backdrop
            }
        }
        .navigationTitle(movie.title)
        .navigationBarTitleDisplayMode(.inline)
        .catalogEntity(.movie, id: movie.id, title: movie.title)
        .accessibilityIdentifier("movie-page")
    }

    /// Blurred artwork wash behind the header. Decoded at 40 pt (about 120 px),
    /// so the blur works on a tiny bitmap, not the full-size art.
    private var backdrop: some View {
        GeometryReader { proxy in
            ArtworkImage(urls: artworkURLs, pointSize: 40, cornerRadius: 0, showsPlaceholder: false)
                .frame(width: proxy.size.width, height: 420)
                .blur(radius: 40, opaque: true)
                .opacity(colorScheme == .dark ? 0.45 : 0.4)
                .mask {
                    LinearGradient(colors: [.black, .black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                }
                .clipped()
        }
        .frame(height: 420)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var listenSection: some View {
        CleanProSection("Listen") {
            if let title = movie.episodeTitle ?? movie.episodeIds.first.flatMap({
                EpisodeLabel.title(forEpisodeId: $0, movie: movie, episodesByGUID: episodesByGUID)
            }) {
                if let url = PodcastLinks.appleSearch(episodeTitle: title, show: show) {
                    Link(destination: url) {
                        Label("Find on Apple Podcasts", systemImage: "apple.logo")
                    }
                }
                if let url = PodcastLinks.spotifySearch(episodeTitle: title) {
                    Link(destination: url) {
                        Label("Find on Spotify", systemImage: "waveform")
                    }
                }
            }
            if let guid = movie.episodeIds.first,
               let url = PodcastLinks.buzzsproutEpisode(guid: guid, show: show) {
                Link(destination: url) {
                    Label("Open on Buzzsprout", systemImage: "globe")
                }
            }
        }
    }

    private var yourTake: some View {
        CleanProSection(
            "Your Rating",
            footer: autoShareRatings
                ? "Saved on this device and shared anonymously with other listeners."
                : "Saved on this device."
        ) {
            if ratePrompt && myRating == nil {
                Label("How was it? Rate it to tune For You.", systemImage: "star.bubble")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(DS.primary)
                    .accessibilityIdentifier("rate-after-prompt")
            }
            HStack {
                Text("Your rating")
                Spacer()
                StarRatingView(halfStars: myRating, tint: .orange) { half in
                    // Watched, watchlist, and spin history stay as they are.
                    personal.setHalfStars(half, for: movie.id)
                    if let half {
                        if autoShareRatings {
                            Task { await community.submitListenerRating(movieId: movie.id, halfStars: half) }
                        }
                    } else {
                        Task { await community.withdrawListenerRating(movieId: movie.id) }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("my-rating-stars")
            }
            if let myRating {
                Text("\(HalfStars.label(myRating)) of 5")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Picker("Status", selection: statusBinding) {
                Text("None").tag(WatchStatus?.none)
                Text("Want to watch").tag(WatchStatus?.some(.wantToWatch))
                Text("Watched").tag(WatchStatus?.some(.watched))
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("movie-status")
        }
    }

    private var artworkURLs: [URL] {
        ArtworkResolver.candidates(for: movie, episodesByGUID: episodesByGUID, showArtwork: showArtworkURL)
    }

    /// Large artwork (from the movie's Buzzsprout episode) with the title under it.
    private var header: some View {
        VStack(spacing: DS.Space.l) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: Self.artworkSide)
                .overlay {
                    ArtworkImage(urls: artworkURLs, pointSize: Self.artworkSide, cornerRadius: DS.Radius.large)
                }
                .shadow(color: .black.opacity(0.10), radius: 3, y: 2)
                .shadow(color: .black.opacity(0.22), radius: 20, y: 12)
                .padding(.horizontal, 24)
            VStack(spacing: 4) {
                Text(movie.title)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("movie-page-title")
                Text(verbatim: catalog?.subtitle(for: movie) ?? "\(movie.year) · \(movie.genre)")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if spinCount > 0 {
                    Text(spinCount == 1 ? "Spun 1 time" : "Spun \(spinCount) times")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("movie-spin-count")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    static let artworkSide: CGFloat = 320

    @ViewBuilder
    private var playEpisodeSection: some View {
        if let episode = MovieEpisodePlayback.primaryPlayableEpisode(for: movie, episodesByGUID: episodesByGUID) {
            EpisodePlayButton(episode: episode, showArtworkURL: showArtworkURL, style: .movieProminent)
        }
    }

    @ViewBuilder
    private var synopsisSection: some View {
        if let entry = AppEnrichment.shared.visibleEntry(forMovieID: movie.id) {
            CleanProSection("Synopsis") {
                EnrichmentContentView(
                    entry: entry,
                    tags: AppEnrichment.shared.visibleTags(forMovieID: movie.id),
                    synopsisAccessibilityID: "movie-synopsis-text"
                )
            }
        }
    }

    private var episodesSection: some View {
        CleanProSection("Episodes") {
            if movie.episodeIds.isEmpty {
                Text("Not discussed on the show yet")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(movie.episodeIds.enumerated()), id: \.element) { index, guid in
                    if index > 0 { Divider() }
                    VStack(alignment: .leading, spacing: 8) {
                        if linksEpisodes {
                            NavigationLink(value: MoviesRoute.episode(guid)) {
                                HStack {
                                    episodeRow(guid)
                                    Spacer(minLength: 8)
                                    Image(systemName: "chevron.right")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("movie-episode-\(guid)")
                        } else {
                            episodeRow(guid)
                        }
                        if let ep = episodesByGUID[guid], EpisodePlaybackCore.audioURL(for: ep) != nil {
                            EpisodePlayButton(episode: ep, showArtworkURL: showArtworkURL, style: .compact)
                        }
                    }
                }
            }
        }
    }

    private func episodeRow(_ guid: String) -> some View {
        let ep = episodesByGUID[guid]
        return HStack(spacing: 12) {
            if let ep {
                ArtworkImage(
                    urls: ArtworkResolver.candidates(for: ep, showArtwork: showArtworkURL),
                    pointSize: 44, cornerRadius: 8, placeholderSymbol: "mic"
                )
                .frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(EpisodeLabel.title(forEpisodeId: guid, movie: movie, episodesByGUID: episodesByGUID))
                    .font(.body.weight(.semibold))
                if let se = ep?.seasonEpisodeLabel {
                    Text(se).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Episode")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}


/// "Where to watch" (approved mockup 6a): Stream / Free / Rent or buy rows of
/// provider logos + names, the JustWatch/TMDB attribution with the update
/// date, and "All options on TMDB". Always shown (see `WhereToWatchDisplay`):
/// without providers it says "No streaming sources found.".
/// Each provider chip opens that service's app search when it is installed,
/// otherwise the service's web search, otherwise the movie's TMDB watch page.
/// Cancel on the system Open confirmation stays in this app. A refused open
/// does not try another URL.
struct WhereToWatchSection: View {
    let movie: Movie
    /// Official provider pages from the catalog (1.2). Empty: provider names only, no Offer links.
    var offerLinks: [String: String] = [:]
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    @Environment(\.openURL) private var openURL

    private var services: MyServices { MyServices(serialized: myServicesRaw) }
    private var display: WhereToWatchDisplay { WhereToWatchDisplay(movie: movie) }

    var body: some View {
        let built = WhereToWatchRows(movie: movie, services: services, offerLinks: offerLinks)
        let footer = [display.footer, built.staleAsOf.map { "Badges as of \($0)" }].compactMap { $0 }.joined(separator: " · ")
        CleanProSection("Where to Watch · \(display.region)", footer: footer.isEmpty ? nil : footer) {
            if display.showsEmptyMessage {
                Text(WhereToWatchDisplay.emptyMessage)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("streaming-empty")
            } else {
                ForEach(built.rows, id: \.kind) { r in row(r) }
            }
            if let link = display.link {
                Link(destination: link) {
                    HStack {
                        Text("All options on TMDB")
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.footnote)
                    }
                }
                .accessibilityIdentifier("streaming-tmdb-link")
            }
        }
        .accessibilityIdentifier("where-to-watch")
    }

    /// Row ids kept from 1.1 for UI tests: stream / free / rent-buy, plus "yours".
    private func rowID(_ kind: WhereToWatchRows.Kind) -> String {
        switch kind {
        case .yours: return "yours"
        case .free: return "free"
        case .stream: return "stream"
        case .rentOrBuy: return "rent-buy"
        }
    }

    @ViewBuilder
    private func row(_ r: WhereToWatchRows.Row) -> some View {
        let id = rowID(r.kind)
        let shown = StreamingCatalog.collapsingParamountPlusDuplicates(r.tiles.map(\.provider))
        let offers = Dictionary(r.tiles.compactMap { t in t.offerURL.map { (t.provider.id, $0) } }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(r.kind.title).font(.body.weight(.semibold))
                Spacer()
                if let badge = r.badge {
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(r.kind == .yours ? Color.white : Color.primary)
                        .padding(.horizontal, DS.Space.s).padding(.vertical, DS.Space.xs)
                        .background(r.kind == .yours ? AnyShapeStyle(Brand.tealDark) : AnyShapeStyle(.thinMaterial), in: Capsule())
                        .accessibilityIdentifier("streaming-badge-\(id)")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(shown, id: \.id) { p in
                        VStack(spacing: DS.Space.xs) {
                            // Shared rule (Android matches): your services and Free open the provider
                            // ("Watch on X"); Stream rows link only the official offer page; Rent or Buy has no link.
                            providerChip(p, row: id, opens: r.kind.opensProvider)
                            if r.kind == .stream, let url = offers[p.id] {
                                Link("Offer", destination: url)
                                    .font(.caption2.weight(.semibold))
                                    .accessibilityLabel("\(p.name) offer page")
                                    .accessibilityIdentifier("streaming-offer-\(p.id)")
                            }
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("streaming-\(id)")
    }

    /// Logo and name. A tappable chip when we have somewhere to send it;
    /// otherwise the same tile, with no action.
    @ViewBuilder
    private func providerChip(_ provider: StreamingInfo.Provider, row: String, opens: Bool) -> some View {
        let destination = ProviderLaunching.destination(for: provider, movie: movie)
        let tile = VStack(spacing: 4) {
            ProviderLogo(provider: provider, size: 44)
            Text(TextNits.clean(provider.name))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 64)
        }
        if !opens || destination.urls.isEmpty {
            tile.accessibilityElement(children: .combine)
        } else {
            Button {
                open(destination.attempts { UIApplication.shared.canOpenURL($0) })
            } label: {
                tile.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(provider.name)
            .accessibilityHint(destination.hint)
            .accessibilityIdentifier("streaming-\(row)-\(provider.id)")
        }
    }

    /// The first candidate only. `attempts` puts the native app first when
    /// `canOpenURL` is true and the web page first otherwise. Cancel comes
    /// back as not accepted, and so does a failed open. Opening the next URL
    /// on that answer launches the provider through its https universal link.
    private func open(_ urls: [URL]) {
        ProviderLaunching.openFirst(of: urls) { url, finish in
            openURL(url) { accepted in
                finish(accepted)
            }
        }
    }
}

/// A provider's TMDB logo (AsyncImage); its name on a tile while loading or when it fails.
struct ProviderLogo: View {
    let provider: StreamingInfo.Provider
    var size: CGFloat = 32

    var body: some View {
        AsyncImage(url: provider.logoURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Brand.tealDark
                    Text(provider.name)
                        .font(.system(size: max(8, size * 0.2), weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.5)
                        .padding(DS.Space.xs)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .accessibilityLabel(provider.name)
    }
}
