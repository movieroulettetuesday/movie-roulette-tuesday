import SwiftUI
import MRTCore
import MRTShared

/// Movie page (mockup 08). Where-to-watch tries provider apps. Stars: swipe changes,
/// click submits the personal rating and the anonymous listener rating.
/// Poll, watchlist, and Suggest live in the right column. The tab bar stays hidden.
struct TVMoviePageView: View {
    let movie: Movie
    let catalog: MovieCatalog?
    let episodesByGUID: [String: PodcastEpisode]
    var breadcrumb: String
    var onSuggest: () -> Void
    /// Opens a movie from If You Like This (1.2 parity).
    var onOpenRelated: (Movie) -> Void = { _ in }
    /// 1.3: Select on a synopsis tag chip opens the Movies tab filtered by that tag.
    var onSelectTag: (String) -> Void = { TVTagFilterRoute.open($0) }
    var onBack: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @Environment(PersonalRatingsStore.self) private var personal
    @Environment(CommunityService.self) private var community
    @FocusState private var providerFocus: Int?
    @State private var providerNote: String?
    @State private var savedNote: String?

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private var posterHex: String {
        movie.categories.lazy.compactMap { catalog?.category(withId: $0)?.displayHex }.first ?? "#26343A"
    }
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    /// 1.2 Where to Watch rows (shared rule with iOS/Android): On Your Services, Free, Stream, then
    /// Rent or Buy, one tile per brand, with badges. No prices.
    private var built: WhereToWatchRows {
        WhereToWatchRows(movie: movie, services: MyServices(serialized: myServicesRaw), offerLinks: catalog?.offerLinks ?? [:])
    }
    private func rowTiles(_ r: WhereToWatchRows.Row) -> [StreamingInfo.Provider] {
        Array(StreamingCatalog.collapsingParamountPlusDuplicates(r.tiles.map(\.provider)).prefix(6))
    }
    /// Rows whose tiles open the provider app. Apple TV can't show web pages, so a Stream row
    /// (a service you don't have) opens the app to subscribe instead of the official offer page.
    /// Rent or Buy has no link (shared rule).
    private func opens(_ kind: WhereToWatchRows.Kind) -> Bool { kind != .rentOrBuy }
    /// Focusable tiles in row order (the movie page's first focus).
    private var providers: [StreamingInfo.Provider] {
        var seen = Set<Int>()
        return built.rows.filter { opens($0.kind) }.flatMap(rowTiles).filter { seen.insert($0.id).inserted }
    }
    private var episode: PodcastEpisode? {
        movie.episodeIds.compactMap { episodesByGUID[$0] }.first
    }
    /// Episodes that discussed this movie and have a playable audio URL.
    private var discussedEpisodes: [PodcastEpisode] {
        movie.episodeIds.compactMap { episodesByGUID[$0] }
            .filter { EpisodePlaybackCore.audioURL(for: $0) != nil }
    }
    private var poll: PollDefinition? {
        guard let guid = movie.episodeIds.first else { return nil }
        return community.poll(forEpisode: guid, show: catalog?.showInfo ?? .mrt)
    }

    var body: some View {
        // 1.2 parity: the page scrolls so If You Like This can sit below the ratings; focus moving
        // Down from the rating cards scrolls it into view.
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                TVBackHeader(title: breadcrumb, action: onBack)
                HStack(alignment: .top, spacing: 56) {
                    // 1.2 posters: TMDB art when the catalog has posterPath, else the fallback tile.
                    MoviePoster(movie: movie, colorHex: posterHex, width: 260)
                        .dsHeroShadow()
                        .accessibilityIdentifier("tv.movie.poster")
                    leftColumn
                    rightColumn
                        .frame(width: 520)
                }
                // 1.3 Synopsis (high + medium enrichment only) sits under the header columns,
                // before If You Like This. Hidden entries render nothing.
                TVSynopsisCard(movieID: movie.id, onSelectTag: onSelectTag)
                    .padding(.top, DS.Space.m)
                TVIfYouLikeThisRow(movieId: movie.id, catalog: catalog, onOpen: onOpenRelated)
                    .padding(.top, DS.Space.xl)
            }
            .padding(.horizontal, 80)
            .padding(.top, DS.Space.xxl)
            .padding(.bottom, DS.Space.xxxl)
        }
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.screen.movie")
        .defaultFocus($providerFocus, providers.first?.id)
        .onExitCommand(perform: onBack)
        .task(id: movie.id) { await community.loadRating(movieId: movie.id) }
        .task(id: poll?.id) {
            if let poll { await community.loadPoll(poll) }
        }
        .onAppear {
            if providerNote == nil { providerNote = providers.first.map { TVProviderLaunching.launch(for: $0, movie: movie).hint } }
            TVFocus.soon { if providerFocus == nil { providerFocus = providers.first?.id } }
        }
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text(movie.title)
                .font(.system(size: 72, weight: .bold))
                .foregroundStyle(theme.text)
                .lineLimit(2)
                .minimumScaleFactor(0.45)
                .accessibilityIdentifier("tv.movie.title")
            HStack(spacing: DS.Space.l) {
                // verbatim: avoid locale grouping ("2,014"). Same as the iOS movie page.
                Text(verbatim: "\(String(movie.year)) · \(movie.genre)")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("tv.movie.yearGenre")
                ForEach(movie.categories, id: \.self) { id in
                    if let category = catalog?.category(withId: id) {
                        TVCategoryChip(category: category, text: category.displayName, size: 26)
                    }
                }
            }
            if let title = movie.episodeTitle ?? episode?.title {
                Text("Discussed in the episode “\(title)”")
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(2)
            }
            // In-app playback for the episode(s) that discussed this movie.
            // Primary action is a clear "Play Episode" control so listeners
            // don't have to jump to the Episodes tab.
            if !discussedEpisodes.isEmpty {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    ForEach(Array(discussedEpisodes.enumerated()), id: \.element.guid) { index, ep in
                        HStack(spacing: DS.Space.xl) {
                            if index == 0 {
                                TVMoviePlayEpisodeButton(episode: ep)
                            } else {
                                TVEpisodePlayButton(episode: ep)
                            }
                            if discussedEpisodes.count > 1 {
                                Text(ep.seasonEpisodeLabel ?? ep.title)
                                    .font(.system(size: 26, weight: .medium))
                                    .foregroundStyle(theme.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .accessibilityElement(children: .contain)
                    }
                }
                .focusSection()
            }
            whereToWatch
            // Your Rating is on the left, under the first Where to Watch tile.
            // Measured frames: Prime Video is x=160–278, and the right-hand
            // rating card started at x=682, so Down from the initial focus had
            // no button beneath it. The listener card that used to occupy
            // x=160 is not focusable. Swapping the cards puts star 1 in that
            // column. Up from the star returns to that same tile.
            HStack(alignment: .top, spacing: DS.Space.xl) {
                ratingCard
                listenerCard
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var whereToWatch: some View {
        let display = WhereToWatchDisplay(movie: movie)
        let rows = built.rows
        let firstKind = Dictionary(rows.filter { opens($0.kind) }.flatMap { r in rowTiles(r).map { ($0.id, r.kind) } },
                                   uniquingKeysWith: { a, _ in a })
        return VStack(alignment: .leading, spacing: DS.Space.m) {
            Text("Where to watch · \(display.region)")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(theme.secondary)
            if display.showsEmptyMessage || rows.isEmpty {
                Text(WhereToWatchDisplay.emptyMessage)
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("tv.movie.streamingEmpty")
            } else {
                ForEach(rows, id: \.kind) { r in
                    let tiles = rowTiles(r)
                    HStack(alignment: .center, spacing: DS.Space.s) {
                        VStack(alignment: .leading, spacing: DS.Space.s) {
                            ForEach(Array(stride(from: 0, to: tiles.count, by: 3)), id: \.self) { start in
                                HStack(spacing: DS.Space.s) {
                                    ForEach(Array(tiles[start..<min(start + 3, tiles.count)]), id: \.id) { provider in
                                        if opens(r.kind) && firstKind[provider.id] == r.kind {
                                            TVProviderButton(provider: provider, movie: movie, side: 150) { launch in
                                                providerNote = launch.hint
                                                TVOpen.first(of: launch.urls, with: openURL, failure: "Couldn’t open \(launch.appName).") {
                                                    providerNote = $0
                                                }
                                            }
                                            .focused($providerFocus, equals: provider.id)
                                        } else {
                                            TVProviderStaticTile(provider: provider, movie: movie, side: 150)
                                        }
                                    }
                                }
                            }
                        }
                        // Label trails the tiles so the first tile stays at the left edge, above
                        // star 1 (Down from the initial focus reaches the rating card).
                        VStack(alignment: .leading, spacing: DS.Space.s) {
                            Text(r.kind.title)
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(theme.text)
                            if let badge = r.badge {
                                Text(badge)
                                    .font(.system(size: 23, weight: .bold))
                                    .foregroundStyle(r.kind == .yours ? DS.onPrimary : theme.text)
                                    .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.xs)
                                    .lineLimit(2)
                                    .background(Capsule().fill(r.kind == .yours ? DS.primaryStrong : theme.cardAlt))
                                    .accessibilityIdentifier("tv.movie.badge.\(r.kind.rawValue)")
                            }
                        }
                        .frame(width: 230, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("tv.movie.row.\(r.kind.rawValue)")
                }
                .focusSection()
                Text([providerCaption, display.footer, built.staleAsOf.map { "Badges as of \($0)" }]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("tv.movie.providerHint")
            }
        }
        .padding(.top, DS.Space.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.movie.whereToWatch")
        .onChange(of: providerFocus) { _, id in
            guard let id, let provider = providers.first(where: { $0.id == id }) else { return }
            providerNote = TVProviderLaunching.launch(for: provider, movie: movie).hint
        }
    }

    private var providerCaption: String {
        providerNote ?? "Select a service to open its app"
    }

    private var listenerCard: some View {
        let aggregate = community.ratingAggregates[movie.id]
        return VStack(alignment: .leading, spacing: DS.Space.s) {
            Text("LISTENER AVERAGE")
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(theme.secondary)
            if let aggregate, let average = aggregate.average {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                    Text(average, format: .number.precision(.fractionLength(1)))
                        .font(.system(size: 64, weight: .bold))
                        .foregroundStyle(theme.text)
                    Image(systemName: "star.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(Brand.jackpotGold)
                }
                Text(aggregate.count == 1 ? "1 rating" : "\(aggregate.count) ratings")
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
            } else if community.errors[movie.id] != nil {
                Text("Couldn’t load listener ratings")
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
            } else if aggregate == nil {
                Text("Loading…")
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
            } else {
                Text("No listener ratings yet")
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
            }
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tv.movie.listenerAverage")
    }

    private var ratingCard: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text("YOUR RATING")
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(theme.secondary)
            TVStarRater(movieId: movie.id) { note in savedNote = note }
            Text(savedNote ?? "Swipe to change · Click to submit")
                .font(.system(size: 23))
                .foregroundStyle(theme.secondary)
                .lineLimit(2)
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.movie.yourRating")
    }

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            if let poll {
                TVPollCard(poll: poll)
            }
            watchlistButton
            Button(action: onSuggest) {
                HStack(spacing: DS.Space.l) {
                    Image(systemName: "qrcode")
                        .font(.system(size: 36, weight: .semibold))
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text("Suggest a movie")
                            .font(.system(size: 32, weight: .bold))
                        Text("Scan on your phone")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(theme.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 24, weight: .bold))
                }
            }
            .buttonStyle(TVRowButtonStyle())
            .accessibilityIdentifier("tv.movie.suggest")
        }
    }

    private var watchlistButton: some View {
        let onList = personal.status(for: movie.id) == .wantToWatch
        return Button {
            if onList {
                let rated = personal.halfStars(for: movie.id) != nil
                personal.setStatus(rated ? .watched : nil, for: movie.id)
            } else {
                personal.setStatus(.wantToWatch, for: movie.id)
            }
        } label: {
            Label(onList ? "On Watchlist" : "Add to Watchlist", systemImage: onList ? "checkmark" : "plus")
                .font(.system(size: 34, weight: .bold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(TVPillButtonStyle(primary: false, width: 520, height: 100, fontSize: 34))
        .accessibilityIdentifier("tv.movie.watchlist")
        .accessibilityValue(onList ? "On" : "Off")
    }
}

/// Five stars. Moving focus previews the rating; Select saves it on this Apple TV
/// and submits it as the anonymous listener rating.
private struct TVStarRater: View {
    let movieId: String
    var onNote: (String) -> Void

    @Environment(PersonalRatingsStore.self) private var personal
    @Environment(CommunityService.self) private var community
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Int?

    private var savedStars: Int {
        personal.halfStars(for: movieId).map { HalfStars.roundedStars($0) } ?? 0
    }

    var body: some View {
        let shown = focused ?? savedStars
        VStack(alignment: .leading, spacing: 0) {
            // tvOS drops an identifier on the star HStack. This sibling is the
            // row the tests look up; each star stays its own focusable button.
            let savedHalf = personal.halfStars(for: movieId)
            Color.clear
                .frame(width: 280, height: 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Your rating")
                .accessibilityValue(savedHalf.map { "\(HalfStars.label($0)) of 5 stars" } ?? "Not rated")
                .accessibilityIdentifier("tv.movie.stars")
            HStack(spacing: DS.Space.s) {
                ForEach(1...5, id: \.self) { star in
                    Button { submit(star) } label: {
                        Image(systemName: star <= shown ? "star.fill" : "star")
                            .font(.system(size: 40))
                            .foregroundStyle(star <= shown ? Brand.jackpotGold : TVTheme(scheme: scheme).secondary)
                            .frame(width: 56, height: 56)
                    }
                    .buttonStyle(TVPlainButtonStyle())
                    .focused($focused, equals: star)
                    .accessibilityLabel("\(star) \(star == 1 ? "star" : "stars")")
                    .accessibilityHint("Saves your rating and shares it with listeners")
                    .accessibilityIdentifier("tv.movie.star.\(star)")
                }
            }
            // Sibling of the stars, not inside the identifier-only spacer.
            // Select on the remote runs the button. There is no `.tap()` here.
            if personal.halfStars(for: movieId) != nil {
                Button(action: clear) {
                    Text(RatingClearAction.title)
                        .font(.system(size: 28, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
                }
                .buttonStyle(TVRowButtonStyle())
                .padding(.top, DS.Space.m)
                .accessibilityLabel(RatingClearAction.accessibilityLabel)
                .accessibilityHint(RatingClearAction.accessibilityHint)
                .accessibilityIdentifier(RatingClearAction.tvAccessibilityIdentifier)
            }
        }
        // Stars and Clear rating are one vertical focus group. Down from a star
        // lands on Clear. A fixed-width pill was skipped by the focus engine.
        .focusSection()
    }

    /// `savedStars == 0` above is only the empty star row. This stores nil, not 0.
    private func clear() {
        personal.setHalfStars(nil, for: movieId)
        onNote("Rating cleared")
        Task { await community.withdrawListenerRating(movieId: movieId) }
    }

    private func submit(_ stars: Int) {
        let half = stars * 2
        personal.setHalfStars(half, for: movieId)
        onNote("Saving…")
        Task {
            await community.submitListenerRating(movieId: movieId, halfStars: half)
            if let error = community.errors[movieId] {
                onNote("Saved on this Apple TV. \(error)")
            } else if community.accountStatus.canWrite {
                onNote("Saved on this Apple TV and shared with listeners")
            } else {
                onNote("Saved on this Apple TV. \(community.accountMessage ?? "Couldn’t share it with the show’s server.")")
            }
        }
    }
}

private struct TVPollCard: View {
    let poll: PollDefinition
    @Environment(CommunityService.self) private var community
    @Environment(\.colorScheme) private var scheme

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private var myVote: String? { community.myVote(for: poll) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("EPISODE POLL")
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(theme.teal)
            Text(poll.question)
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if community.canSeeResults(poll), let results = community.pollResults[poll.id] {
                ForEach(results.rows, id: \.option.id) { row in
                    resultRow(row)
                }
                Text(results.total == 1 ? "1 vote" : "\(results.total) votes")
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
            } else {
                ForEach(poll.options) { option in
                    Button {
                        Task { await community.vote(poll, option: option) }
                    } label: {
                        Text(option.label)
                            .font(.system(size: 30, weight: .semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(TVRowButtonStyle())
                    .disabled(!community.accountStatus.canWrite || community.busy.contains(poll.id))
                    .accessibilityIdentifier("tv.poll.\(option.id)")
                }
                Text(community.accountMessage ?? "Results appear after you vote")
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
            }
            if let error = community.errors[poll.id] {
                Text(error)
                    .font(.system(size: 24))
                    .foregroundStyle(.orange)
            }
        }
        .padding(DS.Space.xl)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.movie.poll")
    }

    private func resultRow(_ row: PollResults.Row) -> some View {
        let mine = row.option.id == myVote
        return Button {
            guard !mine else { return }
            Task { await community.vote(poll, option: row.option) }
        } label: {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                HStack {
                    Text(row.option.label)
                        .font(.system(size: 28, weight: mine ? .bold : .regular))
                    if mine {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Brand.teal)
                    }
                    Spacer()
                    Text(row.fraction, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 28, weight: .semibold))
                }
                ProgressView(value: row.fraction)
                    .tint(mine ? Brand.teal : Brand.peach)
            }
        }
        .buttonStyle(TVRowButtonStyle())
        .accessibilityIdentifier("tv.poll.\(row.option.id)")
    }
}
