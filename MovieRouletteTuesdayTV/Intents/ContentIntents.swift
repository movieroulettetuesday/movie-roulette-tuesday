import AppIntents
import SwiftUI
import MRTCore
import MRTShared

// MARK: - Open Movie

struct OpenMovieIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Movie"
    static let description = IntentDescription(
        "Opens a movie in Movie Roulette Tuesday.",
        categoryName: "Movies"
    )
    static let openAppWhenRun = true
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Movie")
    var movie: MovieEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$movie)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let catalog = try await IntentCatalog.load()
        let movie = try IntentCatalog.movie(self.movie.id, in: catalog)
        IntentRuntime.router().open(.movie(id: movie.id))
        return .result(dialog: IntentDialog(stringLiteral: "Opening \(movie.title)."))
    }
}

// MARK: - Latest episode

struct LatestEpisodeIntent: ForegroundContinuableIntent {
    static let title: LocalizedStringResource = "Latest Episode"
    static let description = IntentDescription(
        "Opens the newest episode and offers to listen in Podcasts.",
        categoryName: "Episodes"
    )
    /// The episode page opens only when the cache has one. An empty cache
    /// stays here and offers an Open button instead.
    static let openAppWhenRun = false
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.dynamic) }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        do {
            let pick = try LatestEpisodeLogic.pick(
                episodes: IntentRuntime.episodes(),
                trackIDs: IntentRuntime.appleTrackIDs()
            )
            let link = DeepLink.episode(guid: pick.episode.guid)
            IntentRuntime.router().open(link)
            if IntentRuntime.opensApp {
                await comeForward()
            }
            return .result(
                dialog: IntentDialog(stringLiteral: pick.speech),
                view: LatestEpisodeSnippet(pick: pick)
            )
        } catch is LatestEpisodeFailure {
            return .result(
                dialog: IntentDialog(stringLiteral: LatestEpisodeLogic.emptySpeech),
                view: LatestEpisodeOfferView()
            )
        }
    }

    /// iOS 26 uses `continueInForeground`. Earlier systems use the
    /// foreground-continuable request. A refusal still leaves the route set.
    @MainActor
    private func comeForward() async {
        if #available(iOS 26.0, tvOS 26.0, *) {
            try? await continueInForeground(alwaysConfirm: false)
        } else {
            try? await requestToContinueInForeground()
        }
    }
}

/// Hidden. The empty-cache snippet's button.
struct OpenEpisodesTabIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Movie Roulette"
    static let openAppWhenRun = true
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRuntime.router().open(.episodes)
        return .result()
    }
}

/// Hidden. The latest-episode snippet's "Listen in Apple Podcasts" button. Intent metadata must not contain "Apple" (ASC 90626).
/// Uses the cached iTunes lookup: the exact episode when the GUID is known,
/// otherwise the show page.
struct ListenInPodcastsIntent: AppIntent {
    static let title: LocalizedStringResource = "Listen in Podcasts"
    static let openAppWhenRun = true
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }
    static let isDiscoverable = false

    @Parameter(title: "Episode")
    var episodeGUID: String

    init() { episodeGUID = "" }
    init(episodeGUID: String) { self.episodeGUID = episodeGUID }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let link = AppleEpisodeLookup.link(forGUID: episodeGUID, in: IntentRuntime.appleTrackIDs())
        guard let url = link?.url else { throw IntentError.noProviderLink }
        let accepted = await IntentRuntime.openURL(url)
        let which = (link?.isExactEpisode ?? false) ? "that episode" : "the show"
        let speech = accepted ? "Opening \(which) in Apple Podcasts." : "Couldn’t open Apple Podcasts."
        return .result(dialog: IntentDialog(stringLiteral: speech))
    }
}

private struct LatestEpisodeSnippet: View {
    let pick: LatestEpisodePick

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text("LATEST EPISODE").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(pick.episode.title).font(.headline)
            if let label = pick.episode.seasonEpisodeLabel {
                Text(label).font(.subheadline).foregroundStyle(.secondary)
            }
            if let date = pick.episode.pubDate {
                Text(date.formatted(date: .long, time: .omitted))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if pick.listenURL != nil {
                Button(intent: ListenInPodcastsIntent(episodeGUID: pick.episode.guid)) {
                    Text("Listen in Apple Podcasts")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DS.Space.s)
                        .background(Brand.teal.opacity(0.18), in: Capsule())
                        .foregroundStyle(Brand.teal)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LatestEpisodeOfferView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text("No saved episodes yet.").font(.headline)
            Text("Open the app to refresh the show.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button(intent: OpenEpisodesTabIntent()) {
                Text("Open Movie Roulette")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Space.s)
                    .background(Brand.teal.opacity(0.18), in: Capsule())
                    .foregroundStyle(Brand.teal)
            }
            .buttonStyle(.plain)
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Watchlist

struct ShowWatchlistIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Watchlist"
    static let description = IntentDescription(
        "Lists movies you marked Want to watch.",
        categoryName: "Watchlist"
    )
    static let openAppWhenRun = false
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let catalog = try await IntentCatalog.load()
        let movies = WatchlistReading.wantToWatch(in: IntentRuntime.ratings().ratings, catalog: catalog)
        return .result(
            dialog: IntentDialog(stringLiteral: WatchlistReading.speech(for: movies)),
            view: WatchlistSnippetView(movies: movies)
        )
    }
}

struct AddToWatchlistIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Watchlist"
    static let description = IntentDescription(
        "Marks a movie as Want to watch. Does not change your rating.",
        categoryName: "Watchlist"
    )
    static let openAppWhenRun = false
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "Movie")
    var movie: MovieEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$movie) to my watchlist")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let catalog = try await IntentCatalog.load()
        let movie = try IntentCatalog.movie(self.movie.id, in: catalog)
        let store = IntentRuntime.ratings()
        let already = store.status(for: movie.id) == .wantToWatch
        store.edit { ratings in
            WatchlistEditing.add(movieID: movie.id, ratings: &ratings)
        }
        return .result(dialog: IntentDialog(stringLiteral: WatchlistEditing.addSpeech(movie: movie, alreadyOnList: already)))
    }
}

struct MarkWatchedIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark Watched"
    static let description = IntentDescription(
        "Marks a movie as watched. Does not add a star rating.",
        categoryName: "Watchlist"
    )
    static let openAppWhenRun = false
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "Movie")
    var movie: MovieEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Mark \(\.$movie) as watched")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let catalog = try await IntentCatalog.load()
        let movie = try IntentCatalog.movie(self.movie.id, in: catalog)
        IntentRuntime.ratings().edit { ratings in
            WatchlistEditing.markWatched(movieID: movie.id, ratings: &ratings)
        }
        return .result(dialog: IntentDialog(stringLiteral: WatchlistEditing.watchedSpeech(movie: movie)))
    }
}

private struct WatchlistSnippetView: View {
    let movies: [Movie]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Text("WANT TO WATCH").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if movies.isEmpty {
                Text("Nothing saved yet.")
            } else {
                ForEach(Array(movies.prefix(8))) { movie in
                    Text("\(movie.title)  ·  \(String(movie.year))")
                        .font(.subheadline.weight(.semibold))
                }
                if movies.count > 8 {
                    Text("And \(movies.count - 8) more").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Where to watch

struct WhereToWatchIntent: AppIntent {
    static let title: LocalizedStringResource = "Where to Watch"
    static let description = IntentDescription(
        "Says where a movie is streaming, your services first.",
        categoryName: "Movies"
    )
    static let openAppWhenRun = false
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "Movie")
    var movie: MovieEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Where to watch \(\.$movie)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let catalog = try await IntentCatalog.load()
        let movie = try IntentCatalog.movie(self.movie.id, in: catalog)
        let services = MyServices(serialized: IntentRuntime.defaults().string(forKey: MyServices.storageKey) ?? "")
        let line = WhereToWatchSpeech.line(for: movie, services: services)
        return .result(
            dialog: IntentDialog(stringLiteral: line.spoken),
            view: WhereToWatchSnippetView(title: movie.title, names: line.providerNames)
        )
    }
}

struct OpenOnProviderIntent: AppIntent {
    static let title: LocalizedStringResource = "Open on Provider"
    static let description = IntentDescription(
        "Opens a movie in a streaming app, or on the web if that app isn’t installed.",
        categoryName: "Movies"
    )
    static let openAppWhenRun = true
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Movie")
    var movie: MovieEntity

    @Parameter(title: "Service")
    var provider: StreamingProviderOption

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$movie) on \(\.$provider)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let catalog = try await IntentCatalog.load()
        let movie = try IntentCatalog.movie(self.movie.id, in: catalog)
        let choice = ProviderOpenPlan.choice(for: provider, movie: movie, canOpen: IntentRuntime.canOpenURL)
        guard !choice.urls.isEmpty else { throw IntentError.noProviderLink }
        let result = await ProviderOpening.openFirst(choice.urls)
        switch result {
        case .opened(let url):
            let native = choice.destination.appURL == url
            let whereText = native ? choice.destination.appName : "\(choice.destination.appName) on the web"
            return .result(dialog: IntentDialog(stringLiteral: "Opening \(movie.title) on \(whereText)."))
        case .declined:
            return .result(dialog: IntentDialog(stringLiteral: "Couldn’t open \(choice.destination.appName)."))
        case .none:
            throw IntentError.noProviderLink
        }
    }
}

private struct WhereToWatchSnippetView: View {
    let title: String
    let names: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Text(title).font(.headline)
            if names.isEmpty {
                Text(WhereToWatchDisplay.emptyMessage).foregroundStyle(.secondary)
            } else {
                ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                    Text(name).font(.subheadline)
                }
            }
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Find movie / episode (1.1 search)

/// "Find The Devil's Rain in Movie Roulette Tuesday". Siri resolves the name
/// through `MovieEntityQuery`, so it uses the same matcher as the lists
/// (title, year, S#E#, genre, category, then provider). Shows the movie and
/// stays in Siri; the snippet can open the movie or its episode.
struct FindMovieIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Movie"
    static let description = IntentDescription(
        "Finds a movie by title, year, episode (like S4E39), genre, or streaming service.",
        categoryName: "Movies"
    )
    static let openAppWhenRun = false
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "Movie")
    var movie: MovieEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Find \(\.$movie)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let catalog = try await IntentCatalog.load()
        let movie = try IntentCatalog.movie(self.movie.id, in: catalog)
        let episodes = IntentRuntime.episodes()
        let found = FindResult.movie(movie, catalog: catalog, episodes: episodes)
        return .result(dialog: IntentDialog(stringLiteral: found.speech), view: FoundSnippetView(found: found))
    }
}

/// Finds an episode by title, S#E#, episode number, or the movie it covers.
/// A Shortcuts action (no App Shortcut phrase: the app is at the 10-phrase cap).
struct FindEpisodeIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Episode"
    static let description = IntentDescription(
        "Finds an episode by title, season and episode (like S4E39), or the movie it covers.",
        categoryName: "Episodes"
    )
    static let openAppWhenRun = false
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "Episode")
    var episode: EpisodeEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Find \(\.$episode)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let episodes = IntentRuntime.episodes()
        guard let cached = episodes.first(where: { $0.guid == episode.id }) else { throw IntentError.noEpisodes }
        let catalog = try? await IntentCatalog.load()
        let found = FindResult.episode(cached, catalog: catalog)
        return .result(dialog: IntentDialog(stringLiteral: found.speech), view: FoundSnippetView(found: found))
    }
}

/// Hidden. The Find snippet's "Open Episode" button.
struct OpenFoundEpisodeIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Episode in Movie Roulette"
    static let openAppWhenRun = true
    @available(iOS 26.0, tvOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }
    static let isDiscoverable = false

    @Parameter(title: "Episode ID")
    var episodeGUID: String

    init() { episodeGUID = "" }
    init(episodeGUID: String) { self.episodeGUID = episodeGUID }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRuntime.router().open(.episode(guid: episodeGUID))
        return .result()
    }
}

/// What a Find intent says and shows. Public catalog and RSS fields only.
struct FindResult: Equatable, Sendable {
    var title: String
    var subtitle: String
    var speech: String
    var movieID: String?
    var episodeGUID: String?

    static func movie(_ movie: Movie, catalog: MovieCatalog, episodes: [PodcastEpisode]) -> FindResult {
        let byGUID = EpisodeCacheReader.byGUID(episodes)
        let entity = MovieEntity(movie: movie, catalog: catalog, episodesByGUID: byGUID)
        let linked = movie.episodeIds.first { byGUID[$0] != nil }
        var speech = "Found \(movie.title), from \(String(movie.year)), \(movie.genre)"
        if let label = entity.episodeLabel { speech += ". Discussed in \(label)" }
        return FindResult(
            title: movie.title, subtitle: entity.subtitle, speech: speech + ".",
            movieID: movie.id, episodeGUID: linked
        )
    }

    static func episode(_ episode: PodcastEpisode, catalog: MovieCatalog?) -> FindResult {
        let entity = EpisodeEntity(episode: episode)
        let movie = catalog?.movie(forEpisodeGuid: episode.guid)
        var speech = "Found \(episode.title)"
        if let label = episode.seasonEpisodeLabel { speech += ", \(label)" }
        if !entity.dateDescription.isEmpty { speech += ", from \(entity.dateDescription)" }
        if let movie, CatalogSearch.fold(movie.title) != CatalogSearch.fold(episode.title) {
            speech += ". It covers \(movie.title)"
        }
        return FindResult(
            title: episode.title, subtitle: entity.subtitle, speech: speech + ".",
            movieID: movie?.id, episodeGUID: episode.guid
        )
    }
}

private struct FoundSnippetView: View {
    let found: FindResult

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text("FOUND IN MOVIE ROULETTE").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(found.title).font(.headline)
            if !found.subtitle.isEmpty {
                Text(found.subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: DS.Space.m) {
                if let id = found.movieID {
                    Button(intent: OpenSpunMovieIntent(movieID: id)) {
                        Text("Open Movie")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Space.s)
                            .background(Brand.teal.opacity(0.18), in: Capsule())
                            .foregroundStyle(Brand.teal)
                    }
                    .buttonStyle(.plain)
                }
                if let guid = found.episodeGUID {
                    Button(intent: OpenFoundEpisodeIntent(episodeGUID: guid)) {
                        Text("Open Episode")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Space.s)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
