import SwiftUI
import MRTCore
import MRTShared

/// Movies tab (mockup 07): scrolling filter chips, sort, 4-column grid.
/// Typing moved to the Search tab in 1.1 (one system keyboard for the app).
struct TVMoviesView: View {
    let catalog: MovieCatalog?
    let loadState: RouletteViewModel.LoadState
    let history: SpinHistoryStore
    let episodesByGUID: [String: PodcastEpisode]
    let showArtworkURL: URL?
    var onOpen: (Movie) -> Void
    var onRetry: () -> Void
    /// See All on the For You shelf (1.2 parity).
    var onSeeAll: () -> Void = {}

    enum Sort: String, CaseIterable, Identifiable {
        case az, za, newest, oldest, mostSpun
        var id: String { rawValue }
        var label: String {
            switch self {
            case .az: return "A–Z"
            case .za: return "Z–A"
            case .newest: return "Newest"
            case .oldest: return "Oldest"
            case .mostSpun: return "Most spun"
            }
        }
    }

    enum Filter: Hashable {
        case all, watchlist, rated, category(String)
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(PersonalRatingsStore.self) private var personal
    @State private var sort: Sort = .az
    @State private var filter: Filter = .all
    /// 1.3 single active enrichment tag filter (set by a tag chip on a Movie or Episode page).
    @State private var tagFilter: String? = nil
    @FocusState private var tagPillFocused: Bool
    @State private var taste = TasteStore.shared
    @State private var notForMeUndo: String?
    @State private var showsPersonalize = false
    @State private var rateAfter: String?
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Space.xl), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            TVScreenTitle(text: "Movies")
            if catalog == nil {
                unavailable
            } else {
                sortRow
                tagFilterRow
                chips
                Text(summaryLine)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("tv.movies.summary")
                grid
            }
        }
        .padding(.horizontal, 80)
        .padding(.top, DS.Space.m)
        .padding(.bottom, DS.Space.s)
        .overlay(alignment: .bottom) { notForMeToast }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.screen.movies")
        .onChange(of: AppRouter.shared.pendingTagFilter, initial: true) { _, tag in
            guard tag != nil else { return }
            consumePendingTagFilter()
        }
        .onAppear { consumePendingTagFilter() }
    }

    /// Applies a tag chip selected on a Movie or Episode page: activates the single tag
    /// filter, shows the list at its root, and clears competing filters (sort is kept).
    private func consumePendingTagFilter() {
        guard let tag = AppRouter.shared.pendingTagFilter else { return }
        AppRouter.shared.pendingTagFilter = nil
        tagFilter = tag
        filter = .all
        TVFocus.soon { tagPillFocused = true }
    }

    /// Removable active tag filter pill, above the filter chip row.
    @ViewBuilder
    private var tagFilterRow: some View {
        if let tag = tagFilter {
            HStack(spacing: DS.Space.l) {
                TVActiveTagFilterPill(tag: tag) {
                    tagFilter = nil
                }
                .focused($tagPillFocused)
                Spacer(minLength: 0)
            }
            .focusSection()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tv.movies.tagFilterRow")
        }
    }

    /// 1.2 For You shelf: only on the unfiltered list (same rule as iOS).
    @ViewBuilder
    private var forYouSection: some View {
        if let catalog, filter == .all, tagFilter == nil {
            if TasteStore.onboardingAllowed && TasteInputs.showsOnboardingCard(taste.local) {
                TVPersonalizeCard(open: { showsPersonalize = true },
                                  dismiss: { taste.edit { $0.onboardingDismissed = true } })
                    .padding(.bottom, DS.Space.s)
                    .fullScreenCover(isPresented: $showsPersonalize) {
                        TVOnboardingView(catalog: catalog, startAtPicks: true) { _ in showsPersonalize = false }
                    }
            }
            TVForYouShelf(
                catalog: catalog,
                shelf: taste.shelf(catalog: catalog, ratings: personal.ratings, recentSpins: history.results,
                                   services: MyServices(serialized: myServicesRaw)),
                ratings: personal.ratings,
                episodesByGUID: episodesByGUID,
                open: onOpen,
                seeAll: onSeeAll,
                toggleWatchlist: { id in
                    personal.setStatus(personal.status(for: id) == .wantToWatch ? nil : .wantToWatch, for: id)
                },
                toggleWatched: { id in
                    let old = personal.status(for: id)
                    let new: WatchStatus? = old == .watched ? nil : .watched
                    if RateAfterWatching.shouldPrompt(from: old, to: new, halfStars: personal.halfStars(for: id)) { rateAfter = id }
                    personal.setStatus(new, for: id)
                },
                notForMe: { id in
                    if !taste.isNotForMe(id) { taste.toggleNotForMe(id) }
                    withAnimation(DS.spring) { notForMeUndo = id }
                }
            )
            .padding(.bottom, DS.Space.m)
            .sheet(item: Binding(get: { rateAfter.flatMap { catalog.movie(withId: $0) } },
                                 set: { if $0 == nil { rateAfter = nil } })) { movie in
                TVRateAfterWatchingView(movie: movie,
                                        save: { personal.setHalfStars($0, for: movie.id) },
                                        close: { rateAfter = nil })
            }
        }
    }

    /// "Hidden" toast with Undo (6 s on Apple TV: focus has to travel to the button).
    @ViewBuilder
    private var notForMeToast: some View {
        if let id = notForMeUndo {
            HStack(spacing: DS.Space.xxl) {
                Text("Hidden. You won’t see \(Text(catalog?.movie(withId: id)?.title ?? "it").bold()) in For You again.")
                    .font(.system(size: 28))
                Button("Undo") {
                    taste.toggleNotForMe(id)
                    withAnimation(DS.spring) { notForMeUndo = nil }
                }
                .accessibilityIdentifier("tv.notforme.undo")
            }
            .padding(.horizontal, DS.Space.xxl).padding(.vertical, DS.Space.l)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous))
            .padding(.bottom, DS.Space.xl)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tv.notforme.toast")
            .task(id: id) {
                try? await Task.sleep(for: .seconds(6))
                withAnimation(DS.spring) { if notForMeUndo == id { notForMeUndo = nil } }
            }
        }
    }

    @ViewBuilder
    private var unavailable: some View {
        switch loadState {
        case .failed(let message):
            TVStatusView(
                title: "Couldn’t Load Movies",
                systemImage: "film",
                message: message,
                retryTitle: "Try again",
                retry: onRetry
            )
            .accessibilityIdentifier("tv.movies.error")
        default:
            TVStatusView(title: "Loading movies…", systemImage: "film")
                .accessibilityIdentifier("tv.movies.loading")
        }
    }

    private var sortRow: some View {
        HStack(spacing: DS.Space.xl) {
            Spacer(minLength: 0)
            Menu {
                ForEach(Sort.allCases) { option in
                    Button(option.label) { sort = option }
                }
            } label: {
                HStack(spacing: DS.Space.m) {
                    Text("Sort")
                        .foregroundStyle(theme.secondary)
                    Text(sort.label)
                        .foregroundStyle(theme.text)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(theme.secondary)
                }
                .font(.system(size: 32, weight: .semibold))
                .padding(.horizontal, DS.Space.xxl)
                .frame(height: 84)
                .background(Capsule().fill(theme.card))
            }
            .accessibilityIdentifier("tv.movies.sort")
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Space.l) {
                chip("All", tag: .all, tint: theme.teal)
                    .accessibilityIdentifier("tv.movies.filter.all")
                chip("Watchlist", tag: .watchlist, tint: theme.teal)
                    .accessibilityIdentifier("tv.movies.filter.watchlist")
                chip("Rated by Me", tag: .rated, tint: theme.teal)
                    .accessibilityIdentifier("tv.movies.filter.rated")
                if let categories = catalog?.categories {
                    ForEach(categories) { category in
                        chip(category.name, tag: .category(category.id), tint: Color(hex: category.displayHex))
                            .accessibilityIdentifier("tv.movies.filter.\(category.id)")
                    }
                }
            }
            .padding(.trailing, DS.Space.xxxl)
        }
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.9),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .leading, endPoint: .trailing
            )
        }
    }

    private func chip(_ title: String, tag: Filter, tint: Color) -> some View {
        let on = filter == tag
        return Button { filter = tag } label: {
            HStack(spacing: DS.Space.m) {
                if on { Circle().fill(Color.white).frame(width: 12, height: 12) }
                Text(title)
            }
            .font(.system(size: 28, weight: .semibold))
            .foregroundStyle(on ? Color.white : theme.text)
            .padding(.horizontal, DS.Space.xl)
            .padding(.vertical, DS.Space.m)
            .background(Capsule().fill(on ? tint : theme.cardAlt))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder
    private var grid: some View {
        if filtered.isEmpty, let tag = tagFilter {
            TVStatusView(
                title: "No Matches",
                systemImage: "tag",
                message: "No movies match “\(EnrichmentCatalog.displayLabel(forTag: tag))” with the current filters.",
                retryTitle: "Clear Tag Filter",
                retry: { tagFilter = nil }
            )
            .accessibilityIdentifier("tv.movies.empty")
        } else if filtered.isEmpty {
            TVStatusView(
                title: emptyTitle,
                systemImage: emptySymbol,
                message: emptyMessage
            )
            .accessibilityIdentifier("tv.movies.empty")
        } else {
            VStack(spacing: DS.Space.s) {
                ScrollView {
                    forYouSection
                    LazyVGrid(columns: columns, spacing: DS.Space.xl) {
                        ForEach(filtered) { movie in
                            Button { onOpen(movie) } label: {
                                TVMovieCard(movie: movie, catalog: catalog)
                            }
                            .buttonStyle(TVPlainButtonStyle())
                            .accessibilityIdentifier("tv.movie.\(movie.id)")
                        }
                    }
                    .padding(.top, DS.Space.s)
                    .padding(.bottom, DS.Space.xxl)
                }
                Text("Search movies and episodes in the Search tab")
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("tv.movies.searchHint")
            }
        }
    }

    private var filtered: [Movie] {
        guard let catalog else { return [] }
        let stats = history.stats
        var list: [Movie]
        switch filter {
        case .all: list = catalog.movies
        case .watchlist: list = MovieListFilter.watchlist.apply(to: catalog.movies, ratings: personal.ratings, spinStats: stats)
        case .rated: list = MovieListFilter.rated.apply(to: catalog.movies, ratings: personal.ratings, spinStats: stats)
        case .category(let id): list = catalog.movies.filter { $0.categories.contains(id) }
        }
        if let tagFilter {
            list = TVEnrichment.shared.filterMovies(list, matchingTag: tagFilter)
        }
        switch sort {
        case .az:
            list.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .za:
            list.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedDescending }
        case .newest:
            list.sort { $0.year == $1.year ? $0.title < $1.title : $0.year > $1.year }
        case .oldest:
            list.sort { $0.year == $1.year ? $0.title < $1.title : $0.year < $1.year }
        case .mostSpun:
            list.sort {
                let a = stats.spinCount(forMovie: $0.id)
                let b = stats.spinCount(forMovie: $1.id)
                if a == b { return $0.title < $1.title }
                return a > b
            }
        }
        return list
    }

    private var summaryLine: String {
        let count = filtered.count
        let noun = count == 1 ? "movie" : "movies"
        let parts = ["\(count) \(noun)", tagFilter.map { EnrichmentCatalog.displayLabel(forTag: $0) }, filterLabel, sort.label]
            .compactMap { $0 }
        return parts.joined(separator: " · ")
    }

    private var filterLabel: String {
        switch filter {
        case .all: return "All"
        case .watchlist: return "Watchlist"
        case .rated: return "Rated by Me"
        case .category(let id): return catalog?.category(withId: id)?.name ?? id
        }
    }

    private var emptyTitle: String {
        switch filter {
        case .watchlist: return "Watchlist Is Empty"
        case .rated: return "No Ratings Yet"
        case .all, .category: return "No Movies"
        }
    }

    private var emptySymbol: String {
        switch filter {
        case .watchlist: return "bookmark"
        case .rated: return "star"
        default: return "film"
        }
    }

    private var emptyMessage: String {
        switch filter {
        case .watchlist: return "Open a movie and add it to your watchlist."
        case .rated: return "Open a movie and rate it with the remote."
        case .category: return "No films in this category."
        case .all: return "The movie list is empty."
        }
    }
}

struct TVMovieCard: View {
    let movie: Movie
    let catalog: MovieCatalog?
    @Environment(\.isFocused) private var isFocused
    @Environment(\.colorScheme) private var scheme

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private var bar: Color {
        Color(hex: catalog?.category(withId: movie.categories.first ?? "")?.displayHex ?? "#8E8E93")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                .fill(bar)
                .frame(height: 8)
                .padding(.top, DS.Space.s)
            Text(movie.title)
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(isFocused ? theme.ink : theme.text)
                .lineLimit(2)
                .minimumScaleFactor(23 / 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: DS.Space.m) {
                Circle().fill(bar).frame(width: 12, height: 12)
                Text(cardMeta)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(isFocused ? theme.ink.opacity(0.7) : theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Space.xl)
        .padding(.bottom, DS.Space.l)
        .frame(maxWidth: .infinity, minHeight: 176, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous)
                .fill(isFocused ? Color.white : theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous)
                .strokeBorder(isFocused ? Color.clear : theme.cardStroke, lineWidth: 2)
        )
        .shadow(color: theme.teal.opacity(isFocused ? 0.7 : 0), radius: isFocused ? 22 : 0)
        .scaleEffect(isFocused ? 1.08 : 1)
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }

    private var cardMeta: String {
        let name = movie.categories.first.flatMap { catalog?.category(withId: $0)?.name } ?? movie.genre
        return "\(movie.year) · \(name)"
    }
}
