import SwiftUI
import MRTCore

struct ContentView: View {
    let roulette: RouletteViewModel
    let episodes: EpisodeStore

    enum Tab: Hashable { case roulette, episodes, movies, stats }

    private var seasonalActive: SeasonalTheme? { holidayThemeOn ? seasonalThemeNow : nil }
    @State private var selectedTab: Tab = .roulette
    /// Wheel A seasonal themes (Valentine's Day 2027 and the other approved 2027 holidays),
    /// behind the Settings > Holidays switch.
    @AppStorage(AppSettings.holidayTheme) private var holidayThemeOn = true
    @State private var seasonalThemeNow = SeasonalTheme.activeNow
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var taste = TasteStore.shared
    /// Movie id from an `mrt://movie/<id>` link, handed to the Movies tab.
    @State private var pendingMovieID: String?
    /// A Siri / Shortcuts / URL route owns this launch, so onboarding must not
    /// cover the destination and make the action look like a bare app open.
    @State private var openedFromRoute = false
    @State private var pendingEpisodeGUID: String?
    /// Movies and Episodes search text and NL chips, shared so a question can
    /// hand off from one list to the other.
    @State private var nlSearch = NLSearchModel()
    /// Cold-launch opening; a deep link or widget tap finishes it at once.
    @Environment(SplashState.self) private var splash: SplashState?
    @Environment(CommunityService.self) private var community
    @Environment(EpisodeAudioPlayer.self) private var audioPlayer: EpisodeAudioPlayer?
    @State private var showsNowPlaying = false
    #if DEBUG
    @State private var intentOutcome: UsabilityIntentRunner.Outcome?
    #endif

    /// Holiday accents tint tab content. The tab bar stays monochrome so
    /// colorful seasonal palettes never wash out the labels.
    private var seasonalContentTint: Color? {
        seasonalActive.map { $0.palette.accent(dark: colorScheme == .dark) }
    }

    var body: some View {
        tabRoot
        #if DEBUG
        .overlay {
            if let intentOutcome {
                UsabilityIntentResultView(outcome: intentOutcome)
            }
        }
        .task {
            guard let name = DebugLaunch.runIntentName else { return }
            splash?.skip()
            // Episodes may still be loading on a cold launch.
            for _ in 0..<20 where IntentRuntime.episodes().isEmpty {
                try? await Task.sleep(for: .milliseconds(250))
            }
            intentOutcome = await UsabilityIntentRunner.run(name)
        }
        .overlay {
            if DebugLaunch.showsBrandContrast {
                UsabilityBrandContrastView()
            }
        }
        #endif
        .environment(\.seasonalTheme, seasonalActive)
        .environment(\.openEpisodeNowPlaying) { showsNowPlaying = true }
        .sheet(isPresented: $showsNowPlaying) {
            EpisodeNowPlayingSheet()
                .presentationDetents([.medium, .large])
                .dsResizableSheet()
                .adaptiveSheetSizing()
        }
        .onChange(of: audioPlayer?.isActive) { _, active in
            if active != true { showsNowPlaying = false }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Re-check the date on each foreground (each theme turns itself off the day after its window).
            if phase == .active { seasonalThemeNow = SeasonalTheme.activeNow }
        }
        #if DEBUG
        .task {
            if let tab = DebugLaunch.startTab { selectedTab = tab }
            if let id = DebugLaunch.openMovieID {
                splash?.skip()
                selectedTab = .movies
                pendingMovieID = id
            }
            try? await Task.sleep(for: .milliseconds(300))
            DebugLaunch.applyRequestedOrientation()
        }
        #endif
        .task {
            // Load the catalog here, not only in RouletteView: a cold-launch deep link
            // (or a Movies-first launch) may never show the Roulette tab.
            roulette.onRefreshApplied = { catalog in Task { await WhereToWatchAlerts.check(catalog) } }
            await roulette.load()
            // Port decision 3: set once on the first 1.2 launch, never recomputed.
            var spinCount = roulette.history.totalSpins
            var services = MyServices(serialized: UserDefaults.standard.string(forKey: MyServices.storageKey) ?? "")
            #if DEBUG
            if DebugLaunch.freshInstall { spinCount = 0; services = MyServices(serialized: "") }
            #endif
            TasteStore.shared.markExistingUserIfUnset(
                ratings: PersonalRatingsStore.shared.ratings, spinCount: spinCount, services: services)
            #if DEBUG
            if let id = DebugLaunch.revealMovieID {
                splash?.skip()
                _ = roulette.installDebugReveal(movieId: id)
            }
            #endif
            // All listener ratings in one read, for the infamous jackpot weighting
            // (silent; cached values are used until it lands).
            Task { await community.refreshAllListenerRatings(movieIds: roulette.catalog?.movies.map(\.id) ?? []) }
            // Then (in the background, short timeout) check GitHub for newer catalog data.
            await refreshAllRemoteCatalogs()
        }
        .task {
            // Warm the episode cache in parallel with roulette's catalog load.
            await episodes.load()
        }
        .fullScreenCover(isPresented: Binding(
            get: {
                !openedFromRoute
                    && TasteStore.onboardingAllowed
                    && TasteInputs.showsOnboardingSheet(taste.local)
                    && roulette.catalog != nil
            },
            // Only OnboardingFlow's own buttons record finished/skipped. A system dismissal (e.g. an
            // alert presented elsewhere) must never mark onboarding as seen; the cover just comes back.
            set: { _ in }
        )) {
            OnboardingFlow(catalog: roulette.catalog) { showForYou in
                if showForYou { selectedTab = .movies }
            }
        }
        .onOpenURL { url in handle(url) }
        // Siri "Open in App" and new-episode notification taps.
        .onChange(of: AppRouter.shared.pendingURL, initial: true) { _, url in
            guard let url else { return }
            AppRouter.shared.pendingURL = nil
            handle(url)
        }
        .onChange(of: AppRouter.shared.pendingTagFilter, initial: true) { _, tag in
            guard tag != nil else { return }
            splash?.skip()
            if roulette.reveal != nil { roulette.reveal = nil }
            selectedTab = .movies
        }
        .onChange(of: selectedTab) { oldTab, newTab in
            // Leaving the wheel keeps the revealed pick (port decision 2).
            if oldTab == .roulette { TasteStore.shared.commitPending() }
            // Viewing the tab clears the badge; leaving it stamps "seen up to now".
            if newTab == .episodes || oldTab == .episodes { episodes.markViewed() }
        }
        .onChange(of: roulette.catalog) { _, catalog in
            Task { await CatalogSpotlight.reindex(catalog: catalog, episodes: episodes.episodes) }
        }
        .onChange(of: episodes.lastFetchedAt) { _, _ in
            // New episodes arriving while the tab is on screen count as seen.
            if selectedTab == .episodes { episodes.markViewed() }
            // Pull-to-refresh (and other episode fetches) also re-check live catalog data
            // (movies, dinners, enrichment, polls). Throttled per store.
            Task { await refreshAllRemoteCatalogs() }
            // Listener ratings too (throttled in CommunityService).
            Task { await community.refreshAllListenerRatings(movieIds: roulette.catalog?.movies.map(\.id) ?? []) }
            // Episodes already in the app never trigger a new-episode alert later.
            if NewEpisodeAlerts.isEnabled { NewEpisodeAlerts.markSeen(episodes.episodes) }
            Task { await CatalogSpotlight.reindex(catalog: roulette.catalog, episodes: episodes.episodes) }
        }
    }

    private func refreshAllRemoteCatalogs() async {
        async let movies: Void = roulette.refreshRemoteCatalog()
        async let dinners: Void = AppDinners.refreshRemote()
        async let enrichment: Void = AppEnrichment.refreshRemote()
        async let polls: Void = community.refreshRemotePolls()
        _ = await (movies, dinners, enrichment, polls)
    }

    @ViewBuilder
    private var tabRoot: some View {
        let tabs = TabView(selection: $selectedTab) {
            RouletteView(model: roulette, episodesByGUID: episodes.episodesByGUID, showArtworkURL: episodes.showArtworkURL)
                .modifier(LegacyMiniPlayerInset())
                .tint(seasonalContentTint)
                .tabItem { Label("Roulette", image: "roulette.wheel") }
                .tag(Tab.roulette)

            EpisodesView(
                store: episodes,
                catalog: roulette.catalog,
                nlSearch: nlSearch,
                pendingEpisodeGUID: $pendingEpisodeGUID,
                switchTab: switchSearchTab
            )
                .modifier(LegacyMiniPlayerInset())
                .tint(seasonalContentTint)
                .tabItem { Label("Episodes", systemImage: "mic") }
                .tag(Tab.episodes)
                // 0 hides the badge.
                .badge(selectedTab == .episodes ? 0 : episodes.newEpisodeCount)

            MoviesView(
                catalog: roulette.catalog,
                history: roulette.history,
                episodesByGUID: episodes.episodesByGUID,
                episodeStore: episodes,
                nlSearch: nlSearch,
                pendingMovieID: $pendingMovieID,
                switchTab: switchSearchTab
            )
            .modifier(LegacyMiniPlayerInset())
            .tint(seasonalContentTint)
            .tabItem { Label("Movies", systemImage: "film.stack") }
            .tag(Tab.movies)

            StatsView(
                history: roulette.history,
                catalog: roulette.catalog,
                episodesByGUID: episodes.episodesByGUID,
                showArtworkURL: episodes.showArtworkURL,
                liveEpisodeCount: episodes.episodes.count
            )
                .modifier(LegacyMiniPlayerInset())
                .tint(seasonalContentTint)
                .tabItem { Label("Stats", systemImage: "chart.bar") }
                .tag(Tab.stats)
        }
        if #available(iOS 26.1, *) {
            tabs.tabViewBottomAccessory(isEnabled: audioPlayer?.isActive == true) {
                EpisodeMiniPlayerBar(docked: true)
            }
        } else if #available(iOS 26.0, *) {
            tabs.tabViewBottomAccessory {
                EpisodeMiniPlayerBar(docked: true)
            }
        } else {
            tabs
        }
    }

    /// A question that names the other list (NL search) moves there.
    private func switchSearchTab(_ list: NLSearch.List) {
        selectedTab = list == .movies ? .movies : .episodes
    }

    private func handle(_ url: URL) {
        #if DEBUG
        FileHandle.standardError.write(Data("MRT-OPENURL \(url.absoluteString)\n".utf8))
        #endif
        // Never land behind the opening animation (widget taps arrive here too).
        splash?.skip()
        openedFromRoute = true
        guard let link = DeepLink(url: url) else { return }
        // Close the reveal sheet (if any) so the destination is visible.
        if roulette.reveal != nil { roulette.reveal = nil }
        switch link {
        case .movie(let id):
            selectedTab = .movies
            pendingMovieID = id
        case .episode(let guid):
            selectedTab = .episodes
            pendingEpisodeGUID = guid
        case .spin:
            selectedTab = .roulette
            if let pending = AppRouter.shared.takePendingSpin() {
                roulette.enqueueHandedOffSpin(pending)
            }
        case .episodes:
            selectedTab = .episodes
        case .whereToWatch(let id):
            selectedTab = .movies
            AppRouter.shared.pendingWhereToWatchMovieID = id
            pendingMovieID = id
        case .watchlist:
            selectedTab = .movies
            AppRouter.shared.pendingWatchlist = true
        }
    }
}

/// iOS 17–25: keep the mini-player in each tab's bottom safe area.
private struct LegacyMiniPlayerInset: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) { EpisodeMiniPlayerBar() }
        }
    }
}

#Preview {
    ContentView(
        roulette: .preview(),
        episodes: EpisodeStore(cacheURL: nil)
    )
    .environment(PersonalRatingsStore(fileStore: nil))
    .environment(SpinHistoryStore(fileStore: nil))
    .environment(CommunityService.preview())
}
