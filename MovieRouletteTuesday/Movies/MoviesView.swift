import SwiftUI
import MRTCore

struct MoviesView: View {
    let catalog: MovieCatalog?
    let history: SpinHistoryStore
    var episodesByGUID: [String: PodcastEpisode] = [:]
    /// Feed store, for show artwork and for loading an episode opened from a
    /// movie page before the feed has arrived.
    var episodeStore: EpisodeStore? = nil
    /// Search text and NL chips (shared with Episodes for the list switch).
    @Bindable var nlSearch: NLSearchModel
    /// Set by a deep link (`mrt://movie/<id>`); consumed once the catalog is loaded.
    var pendingMovieID: Binding<String?> = .constant(nil)
    /// Selects the other tab when a question names it.
    var switchTab: (NLSearch.List) -> Void = { _ in }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Selected movie in the split view (regular width).
    @State private var selectedMovieID: String?
    /// Navigation path in the stack (compact width): `[.movie(id), .episode(guid)…]`.
    /// Converted to/from the split-view state when the size class changes, so
    /// selection and a pushed episode survive iPad Split View resizing.
    @State private var path: [MoviesRoute] = []
    /// Episodes pushed in the split view's detail column, tagged with the movie
    /// they belong to: selecting another movie starts a fresh detail stack.
    @State private var detailStack = DetailStack()
    /// Last natural-language handoff this list has reset for.
    @State private var handledNLReset = 0
    /// iPhone only: activate the search after a handoff so the moved query shows.
    @State private var revealMovedQuery = false

    private struct DetailStack: Equatable {
        var movieID: String?
        var routes: [MoviesRoute] = []
    }

    private var showArtworkURL: URL? { episodeStore?.showArtworkURL }
    private var query: String { nlSearch.movies.query }
    /// Active NL parse for the current text; nil means keyword search.
    private var nlFilter: NLSearchFilter? { isSearching ? nlSearch.movies.filter : nil }
    @State private var showsSuggest = false
    @State private var showsMail = false
    @State private var categoryFilter: String? = nil  // category id
    @State private var tagFilter: String? = nil       // enrichment tag slug
    @State private var sort: MovieSort = .title
    @State private var listFilter: MovieListFilter = .all
    @State private var onMyServices = false
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    private var myServices: MyServices { MyServices(serialized: myServicesRaw) }
    private var hasStreamingData: Bool { catalog?.movies.contains { $0.streaming != nil } ?? false }
    @Environment(PersonalRatingsStore.self) private var personal
    @Environment(EpisodeAudioPlayer.self) private var audioPlayer: EpisodeAudioPlayer?
    @State private var taste = TasteStore.shared
    /// "Not for Me" Undo toast (mockup not-for-me.png).
    @State private var notForMeUndo: String?
    @State private var showsPersonalize = false
    /// Rate after watching (1.2): the movie just marked watched from For You.
    @State private var rateAfter: String?
    /// iPad: the For You page is showing in the detail column (no movie selected).
    @State private var showsForYouPage = false

    enum MovieSort: String, CaseIterable, Identifiable {
        case title, yearNewest, yearOldest, spins, availableFirst
        var id: String { rawValue }
        var label: String {
            switch self {
            case .title: return "Title"
            case .yearNewest: return "Newest first"
            case .yearOldest: return "Oldest first"
            case .spins: return "Most spun"
            case .availableFirst: return "Available first"
            }
        }
    }

    private var stats: SpinStats { history.stats }

    private var filtered: [Movie] {
        guard let catalog else { return [] }
        let stats = self.stats  // one read for the whole filter + sort
        var list = listFilter.apply(to: catalog.movies, ratings: personal.ratings, spinStats: stats)
        if let categoryFilter {
            list = list.filter { $0.categories.contains(categoryFilter) }
        }
        if let tagFilter {
            list = AppEnrichment.shared.filterMovies(list, matchingTag: tagFilter)
        }
        let services = myServices
        if onMyServices {
            list = StreamingCatalog.filter(list, services: services)
        }
        // Shared 1.1 matcher (same as Siri and the Episodes list).
        var ranks: [String: CatalogSearch.Rank] = [:]
        if let nlFilter {
            // A parsed question: hard filters AND the toolbar above, CatalogSearch
            // only for title / S#E# (never with an empty query).
            let result = NLSearch.apply(
                nlFilter, toMovies: list, catalog: catalog, ratings: personal.ratings,
                services: services, episodesByGUID: episodesByGUID
            )
            list = result.movies
            ranks = result.ranks
        } else if isSearching {
            let hits = CatalogSearch.movies(list, matching: query, catalog: catalog, episodesByGUID: episodesByGUID, enrichment: AppEnrichment.shared)
            ranks = Dictionary(hits.map { ($0.movie.id, $0.rank) }, uniquingKeysWith: { first, _ in first })
            list = hits.map(\.movie)
        }
        switch sort {
        case .title: list.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .yearNewest: list.sort { $0.year == $1.year ? $0.title < $1.title : $0.year > $1.year }
        case .yearOldest: list.sort { $0.year == $1.year ? $0.title < $1.title : $0.year < $1.year }
        case .spins:
            list.sort {
                let a = stats.spinCount(forMovie: $0.id)
                let b = stats.spinCount(forMovie: $1.id)
                if a == b { return $0.title < $1.title }
                return a > b
            }
        case .availableFirst:
            list.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            list = StreamingCatalog.availableFirst(list, services: services)
        }
        if !ranks.isEmpty {
            // Best match first (title, then episode, year, genre or category,
            // then provider); the chosen sort orders movies within a rank.
            list = list.enumerated().sorted { lhs, rhs in
                let left = ranks[lhs.element.id] ?? .provider
                let right = ranks[rhs.element.id] ?? .provider
                if left != right { return left < right }
                return lhs.offset < rhs.offset
            }.map(\.element)
        }
        return list
    }

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var isRegular: Bool { horizontalSizeClass == .regular }

    private func consumeNLReset() {
        let token = nlSearch.movies.resetToken
        guard token != handledNLReset else { return }
        handledNLReset = token
        revealMovedQuery = !isRegular
        selectedMovieID = nil
        detailStack = DetailStack()
        path = []
    }

    var body: some View {
        Group {
            if isRegular {
                NavigationSplitView {
                    sidebarContent
                        .navigationSplitViewColumnWidth(min: 320, ideal: 380, max: 460)
                } detail: {
                    NavigationStack(path: detailPath) {
                        Group {
                            if let id = selectedMovieID, let movie = catalog?.movie(withId: id) {
                                detail(for: movie)
                            } else if showsForYouPage, let catalog {
                                forYouPage(catalog)
                            } else {
                                ContentUnavailableView(
                                    "Pick a Movie",
                                    systemImage: "film.stack",
                                    description: Text("Choose a film from the list to see its page, episodes and ratings.")
                                )
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background { CleanProBackground() }
                            }
                        }
                        .navigationDestination(for: MoviesRoute.self) { destination(for: $0) }
                    }
                    // New identity per movie so the detail's scroll/state resets.
                    .id(selectedMovieID)
                }
            } else {
                NavigationStack(path: $path) {
                    sidebarContent
                        .navigationDestination(for: MoviesRoute.self) { destination(for: $0) }
                }
                // A handoff rebuilds the stack so it opens at its root, even when
                // the pop happened while this tab was off screen.
                .id(handledNLReset)
            }
        }
        .onChange(of: isRegular) { _, regular in
            if regular {
                let state = MoviesNavigation.regular(fromCompactPath: path)
                if let id = state.selectedMovieID {
                    selectedMovieID = id
                    detailStack = DetailStack(movieID: id, routes: state.detailPath)
                } else if let page = path.firstIndex(of: .forYou) {
                    // The For You page moves to the detail column with whatever was above it.
                    selectedMovieID = nil
                    showsForYouPage = true
                    detailStack = DetailStack(movieID: nil, routes: Array(path[(page + 1)...]))
                }
            } else {
                let detail = detailStack.movieID == selectedMovieID ? detailStack.routes : []
                if selectedMovieID == nil, showsForYouPage {
                    path = [.forYou] + detail
                } else {
                    path = MoviesNavigation.compactPath(from: .init(selectedMovieID: selectedMovieID, detailPath: detail))
                }
            }
        }
        // Picking a movie in the sidebar replaces the For You page.
        .onChange(of: selectedMovieID) { _, id in if id != nil { showsForYouPage = false } }
        .onChange(of: pendingMovieID.wrappedValue) { _, _ in consumePendingLink() }
        .onChange(of: AppRouter.shared.pendingWatchlist, initial: true) { _, open in
            guard open else { return }
            AppRouter.shared.pendingWatchlist = false
            path = []
            selectedMovieID = nil
            listFilter = .watchlist
        }
        .onChange(of: AppRouter.shared.pendingTagFilter, initial: true) { _, tag in
            guard tag != nil else { return }
            consumePendingTagFilter()
        }
        .onAppear { consumePendingTagFilter() }
        .onChange(of: catalog?.movies.count) { _, _ in consumePendingLink() }
        .onAppear { consumePendingLink() }
        // A question handed off from Episodes: open the list at its root.
        .onAppear { consumeNLReset() }
        .onChange(of: nlSearch.movies.resetToken) { _, _ in consumeNLReset() }
    }

    private var sidebarContent: some View {
        Group {
            if catalog == nil {
                ProgressView("Loading catalog…")
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .cleanProListScreen()
        .navigationTitle("Movies")
        .searchable(text: $nlSearch.movies.query, isPresented: $nlSearch.movies.searchPresented, prompt: Text("Title, year, S4E39, service"))
        // iPhone: after a handoff the field would sit collapsed under the large
        // title, hiding the moved query. Activate the search once the rebuilt
        // stack is on screen. iPad's sidebar field is always visible; unchanged.
        .task(id: handledNLReset) {
            guard revealMovedQuery else { return }
            revealMovedQuery = false
            try? await Task.sleep(for: .milliseconds(300))
            nlSearch.movies.searchPresented = true
        }
        .task(id: nlSearch.movies.query) {
            nlSearch.queryChanged(.movies, titles: catalog?.movies.map(\.title) ?? [])
            guard nlSearch.isEnabled, isSearching else { return }
            try? await Task.sleep(for: NLSearchModel.debounce)
            guard !Task.isCancelled else { return }
            await nlSearch.parse(.movies, catalog: catalog, switchTab: switchTab)
        }
        .onAppear { nlSearch.prewarm() }
        .toolbar { toolbar }
        .sheet(isPresented: $showsSuggest) {
            SuggestMovieSheet(categories: catalog?.categories ?? [])
                .presentationDetents([.fraction(0.62), .large])
                .dsResizableSheet()
        }
        .sheet(isPresented: $showsMail) {
            ListenerMailSheet()
                .presentationDetents([.large])
                .dsResizableSheet()
        }
    }

    /// The detail column's path, scoped to the selected movie.
    private var detailPath: Binding<[MoviesRoute]> {
        Binding(
            get: { detailStack.movieID == selectedMovieID ? detailStack.routes : [] },
            set: { detailStack = DetailStack(movieID: selectedMovieID, routes: $0) }
        )
    }

    private func detail(for movie: Movie) -> some View {
        MoviePageView(
            movie: movie,
            catalog: catalog,
            episodesByGUID: episodesByGUID,
            showArtworkURL: showArtworkURL,
            context: .moviesTab
        )
    }

    @ViewBuilder
    private func destination(for route: MoviesRoute) -> some View {
        switch route {
        case .movie(let id):
            if let movie = catalog?.movie(withId: id) {
                detail(for: movie)
            } else {
                ContentUnavailableView("Movie Not Found", systemImage: "film")
            }
        case .episode(let guid):
            LinkedEpisodeView(guid: guid, store: episodeStore, catalog: catalog)
        case .forYou:
            if let catalog { forYouPage(catalog) }
        }
    }

    private func forYouPage(_ catalog: MovieCatalog) -> some View {
        ForYouPageView(catalog: catalog, history: history, episodesByGUID: episodesByGUID)
    }

    /// "See All" on the For You shelf: pushed on iPhone, the detail column on iPad.
    private func openForYouPage() {
        if isRegular {
            selectedMovieID = nil
            detailStack = DetailStack()
            showsForYouPage = true
        } else if path.last != .forYou {
            path.append(.forYou)
        }
    }

    /// Applies a tag chip tapped from a Movie or Episode page: activates the
    /// single tag filter, pops to the Movies root list, and clears competing
    /// search/filter state so the tag's full movie set is visible.
    private func consumePendingTagFilter() {
        guard let tag = AppRouter.shared.pendingTagFilter else { return }
        AppRouter.shared.pendingTagFilter = nil
        tagFilter = tag
        listFilter = .all
        categoryFilter = nil
        onMyServices = false
        nlSearch.movies.query = ""
        nlSearch.movies.filter = nil
        nlSearch.movies.parsedQuery = nil
        nlSearch.movies.searchPresented = false
        selectedMovieID = nil
        detailStack = DetailStack()
        showsForYouPage = false
        path = []
    }

    /// Opens the deep-linked movie in whichever layout is showing. Waits for
    /// the catalog; unknown ids are dropped quietly.
    private func consumePendingLink() {
        guard let id = pendingMovieID.wrappedValue, let catalog else { return }
        pendingMovieID.wrappedValue = nil
        guard catalog.movie(withId: id) != nil else { return }
        selectedMovieID = id
        detailStack = DetailStack(movieID: id)
        path = [.movie(id)]
        #if DEBUG
        FileHandle.standardError.write(Data("MRT-LINK opened \(id) regular=\(isRegular)\n".utf8))
        #endif
    }

    @ViewBuilder
    private var list: some View {
        // One filter + search + sort pass per update, shared by the rows and
        // the empty-state overlay (it used to run up to four times).
        let rows = filtered
        ScrollViewReader { proxy in
            Group {
                if isRegular {
                    List(selection: $selectedMovieID) { nlChips; tagFilterSection; streamingChips; forYouSection; suggestSection; listSection(rows) }
                } else {
                    List { nlChips; tagFilterSection; streamingChips; forYouSection; suggestSection; listSection(rows) }
                }
            }
            .overlay { emptyOverlay(isEmpty: catalog != nil && rows.isEmpty) }
            .safeAreaInset(edge: .bottom) { notForMeToast }
            .sheet(item: Binding(get: { rateAfter.flatMap { catalog?.movie(withId: $0) } }, set: { if $0 == nil { rateAfter = nil } })) { movie in
                RateAfterWatchingSheet(movie: movie) { personal.setHalfStars($0, for: movie.id) }
            }
            #if DEBUG
            .task { await DebugScroll.runIfRequested(proxy: proxy, ids: { filtered.map(\.id) }) }
            #endif
        }
    }

    /// Removable chips from a parsed question (NL search), above the service chips.
    @ViewBuilder
    private var nlChips: some View {
        if nlFilter != nil {
            NLSearchChipsSection(chips: nlSearch.chips(.movies, catalog: catalog)) { field in
                nlSearch.removeChip(field, from: .movies, catalog: catalog)
            }
        }
    }

    /// Removable active enrichment tag filter pill (tapped from a Movie or Episode page).
    @ViewBuilder
    private var tagFilterSection: some View {
        if let tag = tagFilter {
            let label = EnrichmentCatalog.displayLabel(forTag: tag)
            Section {
                HStack(spacing: DS.Space.s) {
                    Button {
                        tagFilter = nil
                    } label: {
                        HStack(spacing: DS.Space.s) {
                            Text(label)
                            Image(systemName: "xmark.circle.fill")
                                .imageScale(.small)
                                .accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
                        .lgFilterChip(selected: true, selectedFill: Brand.tealDark)
                        .dsChipTapTarget()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tag: \(label)")
                    .accessibilityHint("Removes this tag filter")
                    .accessibilityIdentifier("active-tag-filter-chip")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
        }
    }

    /// "On my services" / "Available first" chips (approved mockup 6b).
    @ViewBuilder
    private var streamingChips: some View {
        if hasStreamingData {
            Section {
                let chips = Group {
                    chip("On my services", on: onMyServices) {
                        onMyServices.toggle()
                    }
                    .accessibilityIdentifier("chip-my-services")
                    chip("Available first", on: sort == .availableFirst) {
                        sort = sort == .availableFirst ? .title : .availableFirst
                    }
                    .accessibilityIdentifier("chip-available-first")
                }
                LiquidGlassChromeGroup(spacing: 8) {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        // Stacked: both chips fully visible, no sideways scrolling.
                        VStack(alignment: .leading, spacing: 8) { chips }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) { chips }
                        }
                    }
                }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                if onMyServices && myServices.isEmpty {
                    Text("Choose your services in Settings › My Services.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(on ? Color.white : Color.primary)
                .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
                .lgFilterChip(selected: on, selectedFill: Brand.tealDark)
                .dsChipTapTarget()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// 1.2 For you shelf: only on the plain list (no search, filter or question).
    @ViewBuilder
    private var forYouSection: some View {
        if let catalog, !isSearching, nlFilter == nil, categoryFilter == nil, tagFilter == nil, listFilter == .all, !onMyServices {
            if TasteStore.onboardingAllowed && TasteInputs.showsOnboardingCard(taste.local) {
                personalizeCard
            }
            ForYouShelf(
                catalog: catalog,
                shelf: taste.shelf(catalog: catalog, ratings: personal.ratings, recentSpins: history.results, services: myServices),
                ratings: personal.ratings,
                episodesByGUID: episodesByGUID,
                open: openFromShelf,
                seeAll: openForYouPage,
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
                    if AppSettings.bool(AppSettings.haptics) { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                    withAnimation(DS.spring) { notForMeUndo = id }
                }
            )
        }
    }

    /// Existing users: a dismissible card that opens onboarding steps 1 and 2 (never interrupts).
    private var personalizeCard: some View {
        Section {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text("Personalize for Me").font(.headline)
                Text("Pick 3 movies you love and where you watch, and For You tunes to you. It stays on this device.")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Button("Personalize") { showsPersonalize = true }
                        .dsPrimaryButton()
                        .accessibilityIdentifier("personalize-card-open")
                    Button("Not Now") { taste.edit { $0.onboardingDismissed = true } }
                        .dsSecondaryButton()
                        .accessibilityIdentifier("personalize-card-dismiss")
                }
            }
            .padding(.vertical, DS.Space.xs)
        }
        .sheet(isPresented: $showsPersonalize) {
            OnboardingFlow(catalog: catalog, startAtPicks: true) { _ in showsPersonalize = false }
        }
    }

    private func openFromShelf(_ id: String) {
        if isRegular {
            selectedMovieID = id
            detailStack = DetailStack(movieID: id)
        } else {
            path.append(.movie(id))
        }
    }

    /// iOS 26+: the mini-player is docked in the tab accessory glass, so the
    /// undo toast uses an opaque card and sits clear of that layer.
    private var undoToastAvoidsStackedGlass: Bool {
        if #available(iOS 26.0, *) {
            return audioPlayer?.isActive == true
        }
        return false
    }

    @ViewBuilder
    private var notForMeToast: some View {
        if let id = notForMeUndo {
            HStack {
                Text("Hidden. You won’t see \(Text(catalog?.movie(withId: id)?.title ?? "it").bold()) again.")
                    .font(.subheadline)
                Spacer()
                Button("Undo") {
                    taste.toggleNotForMe(id)
                    withAnimation(DS.spring) { notForMeUndo = nil }
                }
                .font(.subheadline.weight(.semibold))
                .dsMinimumTapTarget()
                .accessibilityIdentifier("notforme-undo")
            }
            .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
            .modifier(NotForMeToastChrome(avoidStackedGlass: undoToastAvoidsStackedGlass))
            .padding(.horizontal, DS.Space.l)
            .padding(.bottom, undoToastAvoidsStackedGlass ? DS.Space.s : 0)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: id) {
                try? await Task.sleep(for: .seconds(4))
                if notForMeUndo == id { withAnimation(DS.spring) { notForMeUndo = nil } }
            }
        }
    }

    /// "Suggest a movie" entry (approved v4 mockup). Hidden while searching or
    /// filtering so results stay on top.
    @ViewBuilder
    private var suggestSection: some View {
        if !isSearching && categoryFilter == nil && tagFilter == nil && listFilter == .all && !onMyServices {
            Section {
                SuggestMovieRow { showsSuggest = true }
                ListenerMailRow { showsMail = true }
            }
        }
    }

    private func listSection(_ rows: [Movie]) -> some View {
        let stats = self.stats
        return Section {
            ForEach(rows) { movie in
                let row = MovieRow(
                    movie: movie,
                    catalog: catalog,
                    spinCount: stats.spinCount(forMovie: movie.id),
                    entry: personal.entry(for: movie.id),
                    service: StreamingCatalog.matchingServices(movie, services: myServices).first,
                    artworkURLs: ArtworkResolver.candidates(
                        for: movie, episodesByGUID: episodesByGUID, showArtwork: showArtworkURL
                    )
                )
                // Value-based: selects in the split view (String selection),
                // pushes a route in the stack.
                Group {
                    if isRegular {
                        NavigationLink(value: movie.id) { row }
                    } else {
                        NavigationLink(value: MoviesRoute.movie(movie.id)) { row }
                    }
                }
                .accessibilityIdentifier("movie-row-\(movie.id)")
            }
        } footer: {
                let total = catalog?.movies.count ?? 0
                let parts = [
                    "\(rows.count) of \(total) movies",
                    tagFilter.map { EnrichmentCatalog.displayLabel(forTag: $0) },
                    listFilter == .all ? nil : listFilter.label,
                ].compactMap { $0 }
                Text(parts.joined(separator: " · "))
                .accessibilityIdentifier("movies-count")
        }
    }

    @ViewBuilder
    private func emptyOverlay(isEmpty: Bool) -> some View {
            if isEmpty, isSearching {
                ContentUnavailableView.search(text: query)
                    .accessibilityIdentifier("movies-search-empty")
            } else if isEmpty, let tag = tagFilter {
                ContentUnavailableView {
                    Label("No Matches", systemImage: "tag")
                } description: {
                    Text("No movies match “\(EnrichmentCatalog.displayLabel(forTag: tag))” with the current filters.")
                } actions: {
                    Button("Clear Tag Filter") { tagFilter = nil }
                        .dsSecondaryButton()
                }
            } else if isEmpty, listFilter == .all {
                ContentUnavailableView(
                    "No Matches",
                    systemImage: "film",
                    description: Text("Try a different category or service filter.")
                )
            } else if isEmpty, listFilter != .all {
                ContentUnavailableView {
                    Label(emptyTitle, systemImage: emptySymbol)
                } description: {
                    Text(emptyMessage)
                }
            }
    }

    private var emptyTitle: String {
        switch listFilter {
        case .watchlist: return "Watchlist Is Empty"
        case .watched: return "Nothing Marked Watched"
        case .rated: return "No Ratings Yet"
        case .notSpunYet: return "You’ve Spun Them All"
        case .all: return "No Movies"
        }
    }

    private var emptySymbol: String {
        switch listFilter {
        case .watchlist: return "bookmark"
        case .watched: return "checkmark.circle"
        case .rated: return "star"
        case .notSpunYet: return "trophy"
        case .all: return "film"
        }
    }

    private var emptyMessage: String {
        switch listFilter {
        case .watchlist: return "Open a movie and set its status to Want to watch."
        case .watched, .rated: return "Open a movie to rate it or mark it watched."
        case .notSpunYet: return "Every movie in this view has come up on the wheel."
        case .all: return ""
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Button("All categories") { categoryFilter = nil }
                Divider()
                if let cats = catalog?.categories {
                    ForEach(cats) { cat in
                        Button {
                            categoryFilter = cat.id
                        } label: {
                            if categoryFilter == cat.id {
                                Label(cat.displayName, systemImage: "checkmark")
                            } else {
                                Text(cat.displayName)
                            }
                        }
                    }
                }
            } label: {
                Label(
                    categoryFilter.flatMap { catalog?.category(withId: $0)?.name } ?? "Category",
                    systemImage: "line.3.horizontal.decrease"
                )
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Show", selection: $listFilter) {
                    ForEach(MovieListFilter.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
            } label: {
                Label(
                    listFilter == .all ? "Show" : listFilter.label,
                    systemImage: listFilter == .all ? "bookmark" : "bookmark.fill"
                )
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                ForEach(MovieSort.allCases) { option in
                    Button {
                        sort = option
                    } label: {
                        if sort == option {
                            Label(option.label, systemImage: "checkmark")
                        } else {
                            Text(option.label)
                        }
                    }
                }
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
        }
    }
}

private struct MovieRow: View {
    let movie: Movie
    let catalog: MovieCatalog?
    let spinCount: Int
    var entry: PersonalMovieEntry? = nil
    /// First of my services this movie streams on (logo on the row).
    var service: StreamingInfo.Provider? = nil
    var artworkURLs: [URL] = []

    var body: some View {
        HStack(spacing: 12) {
            ArtworkImage(urls: artworkURLs, pointSize: 52, cornerRadius: DS.Radius.medium)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(movie.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                HStack(spacing: DS.Space.s) {
                    categoryDots
                    Text(verbatim: catalog?.subtitle(for: movie) ?? "\(movie.year) · \(movie.genre)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let service {
                ProviderLogo(provider: service, size: 30)
                    .accessibilityLabel("On \(service.name)")
            }
            personalIndicators
            if spinCount > 0 {
                Text("×\(spinCount)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var personalIndicators: some View {
        if let half = entry?.halfStars {
            let stars = HalfStars.label(half)
            Label(stars, systemImage: "star.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.bold))
                .foregroundStyle(.orange)
                .accessibilityLabel("Your rating \(stars) of 5")
        }
        switch entry?.status {
        case .wantToWatch?:
            Image(systemName: "bookmark.fill")
                .font(.caption)
                .foregroundStyle(Brand.accentPeach)
                .accessibilityLabel("On your watchlist")
        case .watched?:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Brand.accentTeal)
                .accessibilityLabel("Watched")
        case nil:
            EmptyView()
        }
    }

    private var categoryDots: some View {
        HStack(spacing: DS.Space.xs) {
            ForEach(movie.categories.prefix(3), id: \.self) { id in
                Circle()
                    .fill(CleanPro.category(catalog?.category(withId: id)))
                    .frame(width: 8, height: 8)
            }
        }
    }
}

/// An episode opened from a movie page. If the feed hasn't loaded it yet,
/// loads the feed (sharing any in-flight request) and then shows it; if it's
/// still missing, says so with a retry.
struct LinkedEpisodeView: View {
    let guid: String
    let store: EpisodeStore?
    let catalog: MovieCatalog?

    @State private var attemptedLoad = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { CleanProBackground() }
    }

    @ViewBuilder
    private var content: some View {
        if let episode = store?.episode(guid: guid) {
            EpisodeDetailView(
                episode: episode,
                catalog: catalog,
                show: catalog?.showInfo ?? .mrt,
                showArtworkURL: store?.showArtworkURL,
                showsFilmLink: false
            )
        } else if let store, !attemptedLoad || store.loadState == .loading {
            ProgressView("Loading episode…")
                .task {
                    await store.load()
                    attemptedLoad = true
                }
        } else {
            ContentUnavailableView {
                Label("Episode Not Available", systemImage: "mic.slash")
            } description: {
                Text("This episode isn’t available right now. Check your connection and try again.")
            } actions: {
                if let store {
                    Button("Try again") {
                        Task { await store.load(forceNetwork: true) }
                    }
                }
            }
        }
    }
}

/// Opaque card when the docked mini-player already occupies the glass layer;
/// Liquid Glass chrome otherwise.
private struct NotForMeToastChrome: ViewModifier {
    let avoidStackedGlass: Bool

    func body(content: Content) -> some View {
        if avoidStackedGlass {
            content.dsOpaqueFloatingChrome(cornerRadius: DS.Radius.medium)
        } else {
            content.lgFloatingChrome(cornerRadius: DS.Radius.medium)
        }
    }
}

#Preview {
    MoviesView(
        catalog: nil,
        history: SpinHistoryStore(fileStore: nil),
        nlSearch: NLSearchModel(availability: { .unavailable }, makeParser: { nil })
    )
        .environment(PersonalRatingsStore(fileStore: nil))
        .environment(SpinHistoryStore(fileStore: nil))
        .environment(CommunityService.preview())
}
