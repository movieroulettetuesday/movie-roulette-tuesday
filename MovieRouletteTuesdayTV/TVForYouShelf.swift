import SwiftUI
import MRTCore
import MRTShared

/// 1.2 "For You" on the Apple TV Movies tab (approved mockup for-you.png, Apple TV frame):
/// the top 10 from the shared taste model with the first reason under each poster, then
/// "Because You Liked X". Long-press Select on a poster for Watchlist, Mark Watched, Why This?
/// and Not for Me (the iOS long-press menu). Worked out on this Apple TV; nothing is sent.
struct TVForYouShelf: View {
    let catalog: MovieCatalog
    let shelf: TasteStore.Shelf
    let ratings: PersonalRatings
    let episodesByGUID: [String: PodcastEpisode]
    var open: (Movie) -> Void
    /// "See All" on the For You header opens the full For You page (1.2 parity).
    var seeAll: (() -> Void)? = nil
    var toggleWatchlist: (String) -> Void
    var toggleWatched: (String) -> Void
    var notForMe: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var whyFor: TasteRanked?

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    static let tileWidth: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xxl) {
            if !shelf.forYou.isEmpty {
                section(title: "For You", subtitle: "Picked from your ratings and the show’s latest episodes",
                        items: shelf.forYou.prefix(10).map { ($0.movieId, Optional($0)) }, id: "tv.foryou", seeAll: seeAll)
            }
            if let anchor = shelf.anchorId, let title = catalog.movie(withId: anchor)?.title, !shelf.related.isEmpty {
                section(title: "Because You Liked \(title)", subtitle: nil,
                        items: shelf.related.map { ($0, nil) }, id: "tv.becauseyouliked")
            }
        }
        .sheet(item: $whyFor) { item in
            TVWhyThisView(catalog: catalog, item: item, lookup: lookup,
                          onWatchlist: ratings.status(for: item.movieId) == .wantToWatch,
                          toggleWatchlist: { toggleWatchlist(item.movieId) },
                          notForMe: { whyFor = nil; notForMe(item.movieId) },
                          close: { whyFor = nil })
        }
    }

    private func section(title: String, subtitle: String?, items: [(String, TasteRanked?)], id: String,
                         seeAll: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            HStack(alignment: .bottom, spacing: DS.Space.xl) {
                header(title: title, subtitle: subtitle)
                Spacer(minLength: 0)
                if let seeAll {
                    Button("See All", action: seeAll)
                        .font(.system(size: 26, weight: .semibold))
                        .accessibilityIdentifier("tv.foryou.seeAll")
                }
            }
            .focusSection()
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: DS.Space.xxl) {
                    ForEach(items, id: \.0) { movieId, ranked in
                        if let movie = catalog.movie(withId: movieId) { tile(movie, ranked) }
                    }
                }
                .padding(.vertical, DS.Space.xl)
                .padding(.horizontal, DS.Space.s)
            }
            .focusSection()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    private func header(title: String, subtitle: String?) -> some View {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(title)
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(theme.text)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 24))
                        .foregroundStyle(theme.secondary)
                }
                Capsule()
                    .fill(LinearGradient(colors: [DS.brass, DS.brassLight], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 48, height: 3)
                    .padding(.top, DS.Space.xs)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
    }

    private func tile(_ movie: Movie, _ ranked: TasteRanked?) -> some View {
        let caption = ranked.flatMap { TasteReasonText.first($0.reasons, lookup) }
        return Button { open(movie) } label: {
            TVPosterTile(movie: movie, colorHex: colorHex(movie), caption: caption, width: Self.tileWidth)
        }
        .buttonStyle(TVPlainButtonStyle())
        .accessibilityLabel([movie.title, String(movie.year), caption].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("tv.foryou.\(movie.id)")
        .contextMenu {
            let onList = ratings.status(for: movie.id) == .wantToWatch
            Button(onList ? "Remove from Watchlist" : "Add to Watchlist", systemImage: onList ? "bookmark.slash" : "bookmark") {
                toggleWatchlist(movie.id)
            }
            let watched = ratings.status(for: movie.id) == .watched
            Button(watched ? "Mark Unwatched" : "Mark Watched", systemImage: "eye") { toggleWatched(movie.id) }
            if let ranked { Button("Why This?", systemImage: "info.circle") { whyFor = ranked } }
            Button("Not for Me", systemImage: "hand.thumbsdown", role: .destructive) { notForMe(movie.id) }
        }
    }

    private func colorHex(_ movie: Movie) -> String { Self.colorHex(movie, catalog: catalog) }

    static func colorHex(_ movie: Movie, catalog: MovieCatalog?) -> String {
        movie.categories.lazy.compactMap { id in catalog?.categories.first { $0.id == id }?.displayHex }.first ?? "#26343A"
    }

    private var lookup: TasteReasonText.Lookup { Self.lookup(catalog: catalog, ratings: ratings, episodesByGUID: episodesByGUID) }

    static func lookup(catalog: MovieCatalog, ratings: PersonalRatings, episodesByGUID: [String: PodcastEpisode]) -> TasteReasonText.Lookup {
        let titles = Dictionary(catalog.movies.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let stars = Dictionary(ratings.entries.compactMap { k, v in v.halfStars.map { (k, $0) } }, uniquingKeysWith: { a, _ in a })
        let cats = Dictionary(catalog.categories.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let eps = episodesByGUID.mapValues(\.title)
        return .init(movieTitle: { titles[$0] }, halfStars: { stars[$0] }, categoryName: { cats[$0] }, episodeTitle: { eps[$0] })
    }
}

/// 1.2 parity: the full For You page on Apple TV (approved mockups tv-for-you-shelf / tv-rewatch),
/// opened from See All. "New to Me" (up to 40) and "Rewatch Favorites" (watched, rated 4 stars or
/// more, with your rating and where it streams). Same rules as iPhone and Android.
struct TVForYouPageView: View {
    let catalog: MovieCatalog
    let history: SpinHistoryStore
    let episodesByGUID: [String: PodcastEpisode]
    var initialTab: ForYouTab = .newToMe
    var onOpen: (Movie) -> Void
    var onBack: () -> Void

    enum ForYouTab: String, CaseIterable, Identifiable {
        case newToMe, rewatch
        var id: String { rawValue }
        var title: String { self == .newToMe ? "New to Me" : "Rewatch Favorites" }
        var subtitle: String {
            self == .newToMe ? "Movies you haven’t seen, picked from your taste" : "Movies you’ve watched and rated 4 stars or more"
        }
        var emptyText: String {
            self == .newToMe ? "Rate a few movies and For You fills in." : "Rate a movie 4 stars or more and it’ll wait for you here."
        }
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(PersonalRatingsStore.self) private var personal
    @State private var taste = TasteStore.shared
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    @State private var tab: ForYouTab?
    @FocusState private var focusedTab: ForYouTab?

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private var current: ForYouTab { tab ?? initialTab }
    private let columns = Array(repeating: GridItem(.fixed(TVForYouShelf.tileWidth), spacing: 56, alignment: .top), count: 6)

    var body: some View {
        let services = MyServices(serialized: myServicesRaw)
        let page = taste.page(catalog: catalog, ratings: personal.ratings, recentSpins: history.results, services: services)
        let items = current == .newToMe ? page.newToMe : page.rewatch
        let names = TasteInputs.serviceNames(services, catalog: catalog)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                TVBackHeader(title: "Movies", action: onBack)
                Text("For You")
                    .font(.system(size: 64, weight: .bold))
                    .foregroundStyle(theme.text)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: DS.Space.xl) {
                    ForEach(ForYouTab.allCases) { t in
                        Button { tab = t } label: { Text(t.title) }
                            .buttonStyle(TVPillButtonStyle(primary: current == t, width: t == .newToMe ? 300 : 400, height: 80))
                            .focused($focusedTab, equals: t)
                            .accessibilityIdentifier("tv.foryouPage.tab.\(t.rawValue)")
                            .accessibilityAddTraits(current == t ? .isSelected : [])
                    }
                }
                .focusSection()
                Text(current.subtitle)
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("tv.foryouPage.subtitle")
                if items.isEmpty {
                    VStack(spacing: DS.Space.xl) {
                        Image(systemName: current == .newToMe ? "sparkles" : "star.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(Brand.jackpotGold)
                            .frame(width: 96, height: 96)
                            .background(Brand.jackpotGold.opacity(0.16), in: Circle())
                        Text(current.emptyText)
                            .font(.system(size: 32))
                            .foregroundStyle(theme.text)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("tv.foryouPage.empty")
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: DS.Space.xxxl) {
                        ForEach(items) { ranked in
                            if let movie = catalog.movie(withId: ranked.movieId) {
                                tile(movie, ranked, services: names)
                            }
                        }
                    }
                    .padding(.vertical, DS.Space.xl)
                    .focusSection()
                    .accessibilityIdentifier("tv.foryouPage.grid")
                }
            }
            .padding(.horizontal, 80)
            .padding(.top, DS.Space.xxl)
            .padding(.bottom, 60)
        }
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.screen.foryou")
        .defaultFocus($focusedTab, initialTab)
        .onExitCommand(perform: onBack)
    }

    private func tile(_ movie: Movie, _ ranked: TasteRanked, services: [String]) -> some View {
        let rewatch = current == .rewatch
        let halfStars = personal.halfStars(for: movie.id)
        let line = rewatch
            ? ForYouPage.whereLine(movie, services: services)
            : TasteReasonText.first(ranked.reasons, TVForYouShelf.lookup(catalog: catalog, ratings: personal.ratings, episodesByGUID: episodesByGUID))
        return Button { onOpen(movie) } label: {
            TVPosterTile(movie: movie, colorHex: TVForYouShelf.colorHex(movie, catalog: catalog), caption: line,
                         width: TVForYouShelf.tileWidth, rewatchHalfStars: rewatch ? (halfStars ?? 0) : nil)
        }
        .buttonStyle(TVPlainButtonStyle())
        .accessibilityLabel([movie.title, String(movie.year),
                             rewatch ? halfStars.map { "You rated \(HalfStars.stars($0).formatted()) stars" } : nil,
                             line].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("tv.foryouPage.\(movie.id)")
    }
}

/// 1.2 parity: "If You Like This" on the Apple TV movie and episode pages (approved mockup
/// tv-if-you-like). Up to 6 movies, shown with 1 or more.
///
/// 1.3: films the hosts haven't covered (movies.json `offCatalog`) mix in by relatedness, the
/// same shared rule and order as iPhone and Android (approved mockup off-catalog-iylt/tvos.png).
/// tvOS shows the strip only: a "Not on the show yet" strip on the poster, no Suggest it button
/// and no card. The off-catalog tile is focusable, but Select does nothing.
struct TVIfYouLikeThisRow: View {
    let movieId: String
    let catalog: MovieCatalog?
    var onOpen: (Movie) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(PersonalRatingsStore.self) private var personal
    @State private var taste = TasteStore.shared
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""

    /// Off-catalog films have no category; their fallback tile uses the open movie's first
    /// category colour (same rule as iOS), else `#26343A`.
    static func offCatalogFallbackHex(anchorId: String, catalog: MovieCatalog?) -> String {
        catalog?.movie(withId: anchorId).map { TVForYouShelf.colorHex($0, catalog: catalog) } ?? "#26343A"
    }

    /// The row's tiles: catalog films that exist, and off-catalog films, in the shared mixed order.
    static func visibleItems(_ items: [IfYouLikeThis.Item], catalog: MovieCatalog?) -> [IfYouLikeThis.Item] {
        items.filter {
            if case .catalog(let id) = $0 { return catalog?.movie(withId: id) != nil }
            return true
        }
    }

    /// Accessibility label of an off-catalog tile: "<Title>, <Year>, Not on the show yet".
    static func offCatalogLabel(_ film: OffCatalogMovie) -> String {
        "\(film.title), \(String(film.year)), \(OffCatalogMovie.notOnShowYet)"
    }

    var body: some View {
        let theme = TVTheme(scheme: scheme)
        let items = Self.visibleItems(catalog.map {
            taste.related(to: movieId, catalog: $0, ratings: personal.ratings, services: MyServices(serialized: myServicesRaw))
        } ?? [], catalog: catalog)
        let fallbackHex = Self.offCatalogFallbackHex(anchorId: movieId, catalog: catalog)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: DS.Space.m) {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(IfYouLikeThis.title)
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(theme.text)
                    Text(IfYouLikeThis.subtitle)
                        .font(.system(size: 24))
                        .foregroundStyle(theme.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: DS.Space.xxl) {
                        ForEach(items, id: \.self) { item in
                            switch item {
                            case .catalog(let id):
                                if let movie = catalog?.movie(withId: id) {
                                    Button { onOpen(movie) } label: {
                                        TVPosterTile(movie: movie, colorHex: TVForYouShelf.colorHex(movie, catalog: catalog),
                                                     caption: String(movie.year), width: TVForYouShelf.tileWidth)
                                    }
                                    .buttonStyle(TVPlainButtonStyle())
                                    .accessibilityLabel("\(movie.title), \(String(movie.year))")
                                    .accessibilityIdentifier("tv.related.\(movie.id)")
                                }
                            case .offCatalog(let film):
                                // Select is a clean no-op: no movie page, no card, no Suggest on Apple TV.
                                Button {} label: {
                                    TVOffCatalogTile(film: film, colorHex: fallbackHex, width: TVForYouShelf.tileWidth)
                                }
                                .buttonStyle(TVPlainButtonStyle())
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Self.offCatalogLabel(film))
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("tv.offcat-tile-\(film.tmdbId)")
                            }
                        }
                    }
                    .padding(.vertical, DS.Space.xl)
                    .padding(.horizontal, DS.Space.s)
                }
                .scrollClipDisabled()
                .focusSection()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tv.related")
        }
    }
}

/// tvOS off-catalog tile: poster (real TMDB poster, else the fallback tile in the open movie's
/// category colour) with the dark "Not on the show yet" strip along its bottom edge, then title
/// and year like a catalog tile. Same focus feedback as `TVPosterTile` (brass ring, shadow, grows).
struct TVOffCatalogTile: View {
    let film: OffCatalogMovie
    let colorHex: String
    var width: CGFloat

    @Environment(\.isFocused) private var isFocused
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = TVTheme(scheme: scheme)
        VStack(alignment: .leading, spacing: DS.Space.m) {
            TVOffCatalogPoster(film: film, colorHex: colorHex, width: width)
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous)
                        .strokeBorder(isFocused ? DS.brassLight : .clear, lineWidth: 4)
                )
                .shadow(color: .black.opacity(isFocused ? 0.5 : 0), radius: isFocused ? 20 : 0, y: 10)
            Text(film.title)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(theme.text)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
            Text(verbatim: String(film.year))
                .font(.system(size: 23))
                .foregroundStyle(theme.secondary)
                .lineLimit(2)
        }
        .frame(width: width, alignment: .leading)
        .scaleEffect(isFocused ? 1.08 : 1, anchor: .top)
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// Poster for a film not on the show yet (tvOS copy of the iOS `OffCatalogPosterView`).
struct TVOffCatalogPoster: View {
    let film: OffCatalogMovie
    let colorHex: String
    var width: CGFloat

    var body: some View {
        let height = width / CGFloat(DesignSpec.posterAspect)
        let fallback = PosterFallbackTile(title: film.title, colorHex: colorHex, width: width)
        Group {
            switch film.poster {
            case .remote(let url):
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                            .frame(width: width, height: height)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous))
                    } else {
                        fallback
                    }
                }
            case .fallback:
                fallback
            }
        }
        .frame(width: width, height: height)
        .overlay(alignment: .bottom) {
            Text(OffCatalogMovie.notOnShowYet)
                .font(.system(size: 23, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, DS.Space.s)
                .padding(.vertical, DS.Space.s)
                .background(.black.opacity(0.72))
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: DS.Radius.medium, bottomTrailingRadius: DS.Radius.medium, style: .continuous))
                .accessibilityHidden(true)
        }
        .accessibilityHidden(true)
    }
}

/// Poster, "On the show" tag (or "Rewatch"), title and an optional reason line. Grows on focus.
struct TVPosterTile: View {
    let movie: Movie
    let colorHex: String
    var caption: String?
    var width: CGFloat
    /// Rewatch Favorites: shows the "Rewatch" tag and "You rated" stars.
    var rewatchHalfStars: Int? = nil

    @Environment(\.isFocused) private var isFocused
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = TVTheme(scheme: scheme)
        VStack(alignment: .leading, spacing: DS.Space.m) {
            MoviePoster(movie: movie, colorHex: colorHex, width: width)
                .overlay(alignment: .bottomLeading) {
                    if rewatchHalfStars != nil || !movie.episodeIds.isEmpty {
                        Text(rewatchHalfStars != nil ? "Rewatch" : "On the show")
                            .font(.system(size: 23, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, DS.Space.s).padding(.vertical, DS.Space.xs)
                            .background(.black.opacity(0.6), in: Capsule())
                            .foregroundStyle(.white)
                            .padding(DS.Space.s)
                            .accessibilityHidden(true)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous)
                        .strokeBorder(isFocused ? DS.brassLight : .clear, lineWidth: 4)
                )
                .shadow(color: .black.opacity(isFocused ? 0.5 : 0), radius: isFocused ? 20 : 0, y: 10)
            Text(movie.title)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(theme.text)
                .lineLimit(3, reservesSpace: true)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let half = rewatchHalfStars, half > 0 {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text("You rated").font(.system(size: 23)).foregroundStyle(theme.secondary)
                    HStack(spacing: DS.Space.xs) {
                        ForEach(1...5, id: \.self) { star in
                            let fill = HalfStars.fill(star: star, halfStars: half)
                            Image(systemName: fill >= 1 ? "star.fill" : (fill > 0 ? "star.leadinghalf.filled" : "star"))
                                .foregroundStyle(fill > 0 ? Brand.jackpotGold : theme.secondary.opacity(0.5))
                        }
                    }
                    .font(.system(size: 23))
                }
                .accessibilityHidden(true)
            }
            if let caption {
                Text(caption)
                    .font(.system(size: 23))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(2)
            }
        }
        .frame(width: width, alignment: .leading)
        .scaleEffect(isFocused ? 1.08 : 1, anchor: .top)
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// "Why This?": the fixed reasons, then Watchlist / Not for Me. No generated text in 1.2.
private struct TVWhyThisView: View {
    let catalog: MovieCatalog
    let item: TasteRanked
    let lookup: TasteReasonText.Lookup
    @State var onWatchlist: Bool
    var toggleWatchlist: () -> Void
    var notForMe: () -> Void
    var close: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = TVTheme(scheme: scheme)
        let movie = catalog.movie(withId: item.movieId)
        HStack(alignment: .top, spacing: 60) {
            if let movie {
                MoviePoster(movie: movie, colorHex: "#26343A", width: 300)
            }
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                Text("Why This?")
                    .font(.system(size: 56, weight: .bold))
                    .foregroundStyle(theme.text)
                if let movie {
                    Text(verbatim: "\(movie.title) · \(String(movie.year))")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(theme.secondary)
                }
                ForEach(Array(item.reasons.compactMap { TasteReasonText.text($0, lookup) }.enumerated()), id: \.offset) { _, line in
                    Label(line, systemImage: "checkmark.circle")
                        .font(.system(size: 30))
                        .foregroundStyle(theme.text)
                }
                HStack(spacing: DS.Space.xl) {
                    Button(onWatchlist ? "Remove from Watchlist" : "Add to Watchlist") {
                        toggleWatchlist(); onWatchlist.toggle()
                    }
                    .accessibilityIdentifier("tv.why.watchlist")
                    Button("Not for Me", role: .destructive, action: notForMe)
                        .accessibilityIdentifier("tv.why.notforme")
                }
                .padding(.top, DS.Space.m)
                Text("Worked out on your Apple TV from your ratings. Nothing is sent.")
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
            }
        }
        .padding(80)
        .onExitCommand(perform: close)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.why")
    }
}

extension TasteRanked: @retroactive Identifiable {
    public var id: String { movieId }
}

/// "How was it?" after Mark Watched on an unrated movie (1.2 rate after watching, approved
/// mockup rate-after-watching.png adapted to the remote): Select a star to save, or Not Now.
/// Saved on this Apple TV only; it tunes For You.
struct TVRateAfterWatchingView: View {
    let movie: Movie
    var save: (_ halfStars: Int) -> Void
    var close: () -> Void

    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Int?

    var body: some View {
        let theme = TVTheme(scheme: scheme)
        VStack(spacing: DS.Space.xxl) {
            Text("How Was \(movie.title)?")
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
            Text("Your rating tunes For You. It stays on this Apple TV.")
                .font(.system(size: 28))
                .foregroundStyle(theme.secondary)
            HStack(spacing: DS.Space.l) {
                ForEach(1...5, id: \.self) { star in
                    Button { save(star * 2); close() } label: {
                        Image(systemName: star <= (focused ?? 0) ? "star.fill" : "star")
                            .font(.system(size: 64))
                            .foregroundStyle(star <= (focused ?? 0) ? Brand.jackpotGold : theme.secondary)
                            .frame(width: 96, height: 96)
                    }
                    .buttonStyle(TVPlainButtonStyle())
                    .focused($focused, equals: star)
                    .accessibilityLabel("\(star) \(star == 1 ? "star" : "stars")")
                    .accessibilityIdentifier("tv.rateAfter.star.\(star)")
                }
            }
            .focusSection()
            Button("Not Now", action: close)
                .accessibilityIdentifier("tv.rateAfter.notNow")
        }
        .padding(80)
        .onExitCommand(perform: close)
        .accessibilityIdentifier("tv.rateAfter")
    }
}
