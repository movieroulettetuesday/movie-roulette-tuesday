import SwiftUI
import MRTCore
import MRTShared

/// Top tab bar: Roulette · Episodes · Movies · Stats · Search.
/// Detail screens replace the tab bar (mockups 06, 08, 10). Suggest is a card on top.
/// Search is the system search tab (`TabRole.search`, tvOS 18+; a plain
/// magnifying-glass tab on tvOS 17).
struct TVRootView: View {
    enum Tab: Hashable { case search, roulette, episodes, movies, stats }

    enum Page: Hashable {
        case episode(String)
        case movie(String, breadcrumb: String)
        case settings
        case personalization
        /// 1.2 parity: the full For You page (See All on the Movies shelf).
        case forYou(rewatch: Bool)
    }

    let roulette: RouletteViewModel
    let episodes: EpisodeStore

    @Environment(CommunityService.self) private var community
    @Environment(TVEpisodeAudioPlayer.self) private var audioPlayer: TVEpisodeAudioPlayer?
    @State private var tab: Tab
    @State private var pages: [Page]
    @State private var showsSuggest: Bool
    @State private var showsMail: Bool
    /// Search text, kept here so it survives opening a result and coming back.
    @State private var searchQuery = ""
    @State private var taste = TasteStore.shared
    /// Wheel A seasonal themes (Valentine's plus the six 2027 holidays), behind Settings > Holidays.
    @AppStorage(HolidaySettings.theme) private var holidayThemeOn = true
    @State private var seasonalHoliday = SeasonalHolidayClock.wheelAHolidayNow
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    private var seasonalActive: SeasonalHoliday? { holidayThemeOn ? seasonalHoliday : nil }
    private var valentinesActive: Bool { seasonalActive == .valentines }

    init(roulette: RouletteViewModel, episodes: EpisodeStore) {
        self.roulette = roulette
        self.episodes = episodes
        let args = ProcessInfo.processInfo.arguments
        _tab = State(initialValue: Self.tab(from: args))
        _pages = State(initialValue: Self.pages(from: args))
        _showsSuggest = State(initialValue: args.contains("-MRTShowSuggest"))
        _showsMail = State(initialValue: args.contains("-MRTShowMail"))
    }

    var body: some View {
        ZStack {
            TVBackground()
            if let holiday = seasonalActive { SeasonalDecorations(holiday: holiday) }
            if showsMail {
                TVListenerMailView {
                    showsMail = false
                }
            } else if showsSuggest {
                TVSuggestView(url: TVSuggestView.fanMailURL(in: episodes.episodes)) {
                    showsSuggest = false
                }
            } else if let page = pages.last {
                detail(page)
            } else {
                tabs
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { TVEpisodeNowPlayingBar() }
        .tint(seasonalTint)
        .environment(\.seasonalHoliday, seasonalActive)
        .environment(\.valentinesTheme, valentinesActive)
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Re-check the date on each foreground (each theme turns itself off the day after its window).
            if phase == .active { seasonalHoliday = SeasonalHolidayClock.wheelAHolidayNow }
            if phase == .background || phase == .inactive {
                audioPlayer?.handleAppBackground()
            }
        }
        // 1.2 onboarding: new installs only, once, after the catalog loads (UI tests opt in with -MRTOnboarding).
        .fullScreenCover(isPresented: Binding(
            get: { TasteStore.onboardingAllowed && TasteInputs.showsOnboardingSheet(taste.local) && roulette.catalog != nil },
            set: { if !$0 { taste.edit { s in if !s.onboarded { s.onboardingDismissed = true } } } }
        )) {
            TVOnboardingView(catalog: roulette.catalog) { showForYou in
                if showForYou { tab = .movies }
            }
        }
        .onOpenURL(perform: open)
        .onChange(of: AppRouter.shared.pendingURL) { _, url in
            if let url { open(url) }
        }
        // 1.3: a tag chip selected on a Movie or Episode page opens the Movies tab filtered
        // by that tag, with the detail stack popped to the root.
        .onChange(of: AppRouter.shared.pendingTagFilter) { _, tag in
            guard tag != nil else { return }
            showsSuggest = false
            showsMail = false
            pages = []
            tab = .movies
        }
        .task {
            if let url = AppRouter.shared.pendingURL { open(url) }
            await roulette.load()
            // Port decision 3 (same as iOS): set once on the first 1.2 launch, never recomputed.
            TasteStore.shared.markExistingUserIfUnset(
                ratings: PersonalRatingsStore.shared.ratings,
                spinCount: roulette.history.totalSpins,
                services: MyServices(serialized: UserDefaults.standard.string(forKey: MyServices.storageKey) ?? "")
            )
            await refreshAllRemoteCatalogs()
            await episodes.load()
            await community.refreshAccountStatus()
            if tab == .episodes { episodes.markViewed() }
            publishShelf()
        }
        .onChange(of: roulette.catalog?.movies.count) { _, _ in
            let ids = roulette.catalog?.movies.map(\.id) ?? []
            Task { await community.refreshAllListenerRatings(movieIds: ids) }
            publishShelf()
        }
        .onChange(of: tab) { old, new in
            // Leaving the wheel keeps the pending pick (port decision 2).
            if old == .roulette { TasteStore.shared.commitPending() }
            if new == .episodes { episodes.markViewed() }
        }
        .onChange(of: episodes.episodes.count) { _, _ in
            if tab == .episodes, pages.isEmpty { episodes.markViewed() }
        }
        .onChange(of: episodes.lastFetchedAt) { _, _ in
            Task { await refreshAllRemoteCatalogs() }
            publishShelf()
        }
    }

    private var seasonalTint: Color? {
        guard let holiday = seasonalActive, let palette = SeasonalTheme.palette(for: holiday) else { return nil }
        return Color(hex: palette.accentHex(dark: colorScheme == .dark))
    }

    private func refreshAllRemoteCatalogs() async {
        async let movies: Void = roulette.refreshRemoteCatalog()
        async let dinners: Void = TVDinners.refreshRemote()
        async let enrichment: Void = TVEnrichment.refreshRemote()
        async let polls: Void = community.refreshRemotePolls()
        _ = await (movies, dinners, enrichment, polls)
    }

    private var tabs: some View {
        Group {
            if #available(tvOS 18.0, *) {
                roleTabs
            } else {
                legacyTabs
            }
        }
        .overlay(alignment: .top) {
            if episodeBadgeCount > 0 {
                TVEpisodesTabDot()
            }
        }
    }

    @available(tvOS 18.0, *)
    private var roleTabs: some View {
        TabView(selection: $tab) {
            SwiftUI.Tab(value: Tab.roulette) { rouletteTab } label: { Text("Roulette") }
            SwiftUI.Tab(value: Tab.episodes) { episodesTab } label: { Text("Episodes") }
            SwiftUI.Tab(value: Tab.movies) { moviesTab } label: { Text("Movies") }
            SwiftUI.Tab(value: Tab.stats) { statsTab } label: { Text("Stats") }
            SwiftUI.Tab(value: Tab.search, role: .search) { searchTab }
        }
    }

    private var legacyTabs: some View {
        TabView(selection: $tab) {
            rouletteTab
                .tabItem { Text("Roulette") }
                .tag(Tab.roulette)
            episodesTab
                .tabItem { Text("Episodes") }
                .tag(Tab.episodes)
            moviesTab
                .tabItem { Text("Movies") }
                .tag(Tab.movies)
            statsTab
                .tabItem { Text("Stats") }
                .tag(Tab.stats)
            searchTab
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(Tab.search)
        }
    }

    private var searchTab: some View {
        TVSearchView(
            catalog: roulette.catalog,
            episodes: episodes,
            query: $searchQuery,
            onOpenMovie: { openMovie($0, breadcrumb: "Search") },
            onOpenEpisode: { pages.append(.episode($0.guid)) }
        )
    }

    private var rouletteTab: some View {
        TVRouletteView(model: roulette) { openMovie($0, breadcrumb: "Tonight's Movie") }
    }

    private var episodesTab: some View {
        TVEpisodesView(store: episodes, catalog: roulette.catalog) { episode in
            pages.append(.episode(episode.guid))
        }
    }

    private var moviesTab: some View {
        TVMoviesView(
            catalog: roulette.catalog,
            loadState: roulette.loadState,
            history: roulette.history,
            episodesByGUID: episodes.episodesByGUID,
            showArtworkURL: episodes.showArtworkURL,
            onOpen: { openMovie($0, breadcrumb: "Movies") },
            onRetry: { Task { await roulette.load() } },
            onSeeAll: { pages.append(.forYou(rewatch: false)) }
        )
    }

    private var statsTab: some View {
        TVStatsView(
            history: roulette.history,
            catalog: roulette.catalog,
            liveEpisodeCount: episodes.episodes.count,
            onOpenMovie: { openMovie($0, breadcrumb: "Stats") },
            onSettings: { pages.append(.settings) }
        )
    }

    /// Unseen episodes, or 1 while this week's episode is still recent (the tab dot).
    private var episodeBadgeCount: Int {
        max(episodes.newEpisodeCount, TVFormat.newestIsRecent(episodes.episodes) ? 1 : 0)
    }

    @ViewBuilder
    private func detail(_ page: Page) -> some View {
        switch page {
        case .episode(let guid):
            if let episode = episodes.episode(guid: guid) {
                TVEpisodeDetailView(
                    episode: episode,
                    catalog: roulette.catalog,
                    showArtworkURL: episodes.showArtworkURL,
                    showsNew: TVFormat.showsNewBadge(episode, in: episodes.episodes),
                    // Skipped when this episode was opened from a movie page (same rule as iPhone).
                    showsRelated: !openedFromMoviePage,
                    onOpenMovie: { openMovie($0, breadcrumb: "Episodes") },
                    onOpenRelated: { openMovie($0, breadcrumb: episode.title) },
                    onSelectTag: { TVTagFilterRoute.open($0) },
                    onBack: pop
                )
            } else if case .failed(let message) = episodes.loadState, episodes.episodes.isEmpty {
                TVStatusView(
                    title: "Episode Not Available",
                    systemImage: "mic.slash",
                    message: message,
                    retryTitle: "Try again",
                    retry: { Task { await episodes.load(forceNetwork: true) } }
                )
            } else {
                TVStatusView(title: "Loading episode…", systemImage: "mic")
                    .task { await episodes.load() }
            }
        case .movie(let id, let breadcrumb):
            if let movie = roulette.catalog?.movie(withId: id) {
                TVMoviePageView(
                    movie: movie,
                    catalog: roulette.catalog,
                    episodesByGUID: episodes.episodesByGUID,
                    breadcrumb: breadcrumb,
                    onSuggest: { showsSuggest = true },
                    onOpenRelated: { openMovie($0, breadcrumb: movie.title) },
                    onSelectTag: { TVTagFilterRoute.open($0) },
                    onBack: pop
                )
            } else if case .failed(let message) = roulette.loadState {
                TVStatusView(
                    title: "Movie Not Available",
                    systemImage: "film",
                    message: message,
                    retryTitle: "Try again",
                    retry: { Task { await roulette.load() } }
                )
            } else {
                TVStatusView(title: "Loading movie…", systemImage: "film")
                    .task { await roulette.load() }
            }
        case .settings:
            TVSettingsView(onSuggest: { showsSuggest = true },
                           onMail: { showsMail = true },
                           onPersonalization: { pages.append(.personalization) },
                           onBack: pop)
        case .personalization:
            TVPersonalizationView(catalog: roulette.catalog, onBack: pop)
        case .forYou(let rewatch):
            if let catalog = roulette.catalog {
                TVForYouPageView(catalog: catalog, history: roulette.history, episodesByGUID: episodes.episodesByGUID,
                                 initialTab: rewatch ? .rewatch : .newToMe,
                                 onOpen: { openMovie($0, breadcrumb: "For You") }, onBack: pop)
            } else {
                TVStatusView(title: "Loading movies…", systemImage: "film")
                    .task { await roulette.load() }
            }
        }
    }

    private func openMovie(_ movie: Movie, breadcrumb: String) {
        pages.append(.movie(movie.id, breadcrumb: breadcrumb))
    }

    /// The page under the current one is a movie page.
    private var openedFromMoviePage: Bool {
        guard pages.count >= 2, case .movie = pages[pages.count - 2] else { return false }
        return true
    }

    private func pop() {
        if !pages.isEmpty { pages.removeLast() }
    }

    /// Top Shelf select arrives here as `mrt://episode/<guid>` (movie links too).
    /// An episode link replaces the stack with that episode page. The page
    /// waits on `episodes.load()` when the feed isn't in memory yet.
    private func open(_ url: URL) {
        guard let link = DeepLink(url: url) else { return }
        showsSuggest = false
        showsMail = false
        switch link {
        case .movie(let id):
            pages = [.movie(id, breadcrumb: "Movies")]
        case .episode(let guid):
            pages = [.episode(guid)]
        case .spin:
            // Siri already recorded the result. Play that spin on the wheel.
            tab = .roulette
            pages = []
            if let pending = AppRouter.shared.takePendingSpin() {
                roulette.enqueueHandedOffSpin(pending)
            }
        case .episodes:
            tab = .episodes
            pages = []
        case .whereToWatch(let id):
            pages = [.movie(id, breadcrumb: "Movies")]
        case .watchlist:
            tab = .movies
            pages = []
        }
        AppRouter.shared.pendingURL = nil
    }

    private func publishShelf() {
        TopShelfBridge.publish(
            episodes: episodes.episodes,
            catalog: roulette.catalog,
            showArtwork: episodes.showArtworkURL
        )
    }

    private static func tab(from args: [String]) -> Tab {
        guard let index = args.firstIndex(of: "-MRTStartTab"), args.indices.contains(index + 1) else { return .roulette }
        switch args[index + 1].lowercased() {
        case "search": return .search
        case "episodes": return .episodes
        case "movies": return .movies
        case "stats": return .stats
        default: return .roulette
        }
    }

    private static func pages(from args: [String]) -> [Page] {
        if let index = args.firstIndex(of: "-MRTOpenMovie"), args.indices.contains(index + 1) {
            return [.movie(args[index + 1], breadcrumb: "Movies")]
        }
        if let index = args.firstIndex(of: "-MRTOpenEpisode"), args.indices.contains(index + 1) {
            return [.episode(args[index + 1])]
        }
        if args.contains("-MRTOpenPersonalization") { return [.settings, .personalization] }
        if args.contains("-MRTOpenForYou") { return [.forYou(rewatch: args.contains("-MRTRewatch"))] }
        return []
    }
}
