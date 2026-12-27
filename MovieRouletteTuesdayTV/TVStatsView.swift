import Charts
import SwiftUI
import MRTCore
import MRTShared

/// Stats for this Apple TV. KPI tiles, Swift Charts, poster rows, show facts,
/// and You vs. Listeners stay on screen even at 0 spins. Settings is a button
/// here, not a fifth tab. Only the last 100 spins are kept.
struct TVStatsView: View {
    let history: SpinHistoryStore
    let catalog: MovieCatalog?
    var liveEpisodeCount: Int = 0
    var onOpenMovie: (Movie) -> Void
    var onSettings: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(PersonalRatingsStore.self) private var personal
    @Environment(CommunityService.self) private var community
    @FocusState private var settingsFocused: Bool

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private var ratings: PersonalRatings { personal.ratings }
    private var stats: SpinStats { SpinStats(history: history.results, archive: history.archive) }
    private var snap: StatsCalculator.Snapshot {
        StatsCalculator.snapshot(history: history.results, catalog: catalog, archive: history.archive, recentLimit: 8)
    }
    private var mine: PersonalRatingsSummary {
        PersonalRatingsSummary(ratings: ratings, catalog: catalog, topLimit: 8)
    }
    private var progress: ShowStats.Progress {
        ShowStats.showProgress(catalog: catalog, ratings: ratings)
    }
    private var histogram: [ShowStats.HistogramBucket] {
        ShowStats.ratingHistogram(ratings: ratings)
    }
    private var decades: [ShowStats.DecadeCount] {
        ShowStats.decades(catalog: catalog, ratings: ratings, stats: stats)
    }
    private var slices: [ShowStats.CategorySlice] {
        ShowStats.categorySlices(breakdown: snap.categoryBreakdown, catalog: catalog)
    }
    private var mostSpun: [ShowStats.RankedMovie] {
        ShowStats.mostSpunMovies(stats: stats, catalog: catalog, limit: 8)
    }
    private var listenerAverages: [String: Double] { community.listenerAverages }
    private var listenerCounts: [String: Int] {
        community.ratingAggregates.mapValues(\.count)
    }
    private var showNumbers: ShowStats.ShowNumbers {
        ShowStats.showNumbers(
            catalog: catalog,
            liveEpisodeCount: liveEpisodeCount,
            listenerAverages: listenerAverages,
            listenerCounts: listenerCounts
        )
    }
    private var dinnerStats: ShowStats.DinnerStats {
        ShowStats.dinnerStats(TVDinners.shared)
    }
    private var versus: ShowStats.YouVsListeners {
        ShowStats.youVsListeners(
            ratings: ratings,
            catalog: catalog,
            listenerAverages: listenerAverages,
            listenerCounts: listenerCounts
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.xxxl) {
                    kpiRow
                    chartsRow
                    movieShelves
                    showByTheNumbers
                    youVsListeners
                }
                .padding(.bottom, DS.Space.xxl)
            }
            Text("Only the last \(SpinHistoryStore.tvDetailLimit) spins are kept on Apple TV.")
                .font(.system(size: 24))
                .foregroundStyle(theme.secondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 80)
        .padding(.top, DS.Space.m)
        .padding(.bottom, DS.Space.l)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.screen.stats")
        .defaultFocus($settingsFocused, true)
        .onAppear { TVFocus.soon { settingsFocused = true } }
        .task {
            let ids = catalog?.movies.map(\.id) ?? []
            await community.refreshAllListenerRatings(movieIds: ids)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                TVScreenTitle(text: "Stats")
                Text("This Apple TV · last \(SpinHistoryStore.tvDetailLimit) spins")
                    .font(.system(size: 30))
                    .foregroundStyle(theme.secondary)
            }
            Spacer()
            Button(action: onSettings) {
                Label("Settings", systemImage: "gearshape.fill")
                    .font(.system(size: 32, weight: .semibold))
            }
            .buttonStyle(TVPillButtonStyle(primary: false, width: 320, height: 84, fontSize: 32))
            .focused($settingsFocused)
            .accessibilityIdentifier("tv.stats.settings")
        }
    }

    // MARK: - KPI tiles

    private var kpiRow: some View {
        HStack(alignment: .top, spacing: DS.Space.l) {
            kpiTile(value: "\(snap.totalSpins)", caption: "Total Spins")
                .accessibilityIdentifier("tv.stats.spins")
            watchedTile
            kpiTile(
                value: mine.averageStars.map { String(format: "%.1f", $0) } ?? "—",
                caption: "Your Avg ★",
                star: mine.averageStars != nil
            )
            .accessibilityIdentifier("tv.stats.average")
            kpiTile(value: "\(mine.watchlistCount)", caption: "Watchlist")
                .accessibilityIdentifier("tv.stats.watchlist")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.stats.kpis")
    }

    private func kpiTile(value: String, caption: String, star: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                Text(value)
                    .font(.system(size: 52, weight: .bold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if star {
                    Image(systemName: "star.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(Brand.jackpotGold)
                }
            }
            Text(caption)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(theme.secondary)
                .lineLimit(1)
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        .accessibilityElement(children: .combine)
    }

    private var watchedTile: some View {
        HStack(spacing: DS.Space.l) {
            ShowProgressRing(progress: progress, theme: theme)
                .frame(width: 108, height: 108)
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text(progress.label)
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("Show Movies Watched")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tv.stats.watched")
        .accessibilityLabel("Show Movies Watched, \(progress.watched) of \(progress.total)")
    }

    // MARK: - Charts

    private var chartsRow: some View {
        HStack(alignment: .top, spacing: DS.Space.l) {
            chartCard(title: "Spins by Category") {
                categoryDonut
            }
            .accessibilityIdentifier("tv.stats.chart.categories")
            chartCard(title: "Your Ratings") {
                ratingHistogram
            }
            .accessibilityIdentifier("tv.stats.chart.ratings")
            chartCard(title: "Decades") {
                decadesChart
            }
            .accessibilityIdentifier("tv.stats.chart.decades")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.stats.charts")
    }

    private func chartCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text(title)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(theme.text)
            content()
                .frame(maxWidth: .infinity, minHeight: 280)
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var categoryDonut: some View {
        if slices.isEmpty {
            chartEmpty("No spins yet")
        } else {
            VStack(spacing: DS.Space.m) {
                Chart(slices) { slice in
                    SectorMark(
                        angle: .value("Spins", slice.count),
                        innerRadius: .ratio(0.58),
                        angularInset: 1.6
                    )
                    .foregroundStyle(Color(hex: slice.colorHex))
                    .cornerRadius(4)
                }
                .chartLegend(.hidden)
                .frame(height: 220)
                HStack(spacing: DS.Space.m) {
                    ForEach(slices.prefix(5)) { slice in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color(hex: slice.colorHex))
                                .frame(width: 14, height: 14)
                            Text(slice.name)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(theme.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var ratingHistogram: some View {
        let rated = histogram.contains { $0.count > 0 }
        Chart(histogram) { bucket in
            BarMark(
                x: .value("Stars", bucket.label),
                y: .value("Ratings", bucket.count)
            )
            .foregroundStyle(rated ? Brand.jackpotGold : theme.cardAlt)
            .cornerRadius(4)
        }
        .chartXAxis {
            AxisMarks { _ in
                AxisValueLabel()
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine().foregroundStyle(theme.secondary.opacity(0.25))
                AxisValueLabel()
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.secondary)
            }
        }
        .chartYScale(domain: 0...max(1, histogram.map(\.count).max() ?? 1))
        .overlay(alignment: .top) {
            if !rated {
                Text("No ratings yet")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(theme.secondary)
                    .padding(.top, DS.Space.s)
            }
        }
        .frame(height: 260)
    }

    @ViewBuilder
    private var decadesChart: some View {
        if decades.isEmpty {
            chartEmpty("No watched, spun, or rated movies yet")
        } else {
            Chart(decades) { row in
                BarMark(
                    x: .value("Decade", row.label),
                    y: .value("Movies", row.count)
                )
                .foregroundStyle(theme.teal)
                .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel()
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(theme.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(theme.secondary.opacity(0.25))
                    AxisValueLabel()
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(theme.secondary)
                }
            }
            .chartYScale(domain: 0...max(1, decades.map(\.count).max() ?? 1))
            .frame(height: 260)
        }
    }

    private func chartEmpty(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 26, weight: .medium))
            .foregroundStyle(theme.secondary)
            .frame(maxWidth: .infinity, minHeight: 260)
    }

    // MARK: - Poster shelves

    private var movieShelves: some View {
        VStack(alignment: .leading, spacing: DS.Space.xxl) {
            movieShelf(
                title: "Most Spun",
                empty: "No spins yet",
                items: mostSpun,
                idPrefix: "tv.stats.mostSpun",
                caption: { movie in movie.count.map { "×\($0)" } }
            )
            movieShelf(
                title: "Your Top Rated",
                empty: "No ratings yet",
                items: mine.topRated.map {
                    ShowStats.RankedMovie(movieId: $0.movieId, title: $0.title, halfStars: $0.halfStars)
                },
                idPrefix: "tv.stats.topRated",
                caption: { movie in movie.halfStars.map { "\(HalfStars.label($0))★" } }
            )
            recentShelf
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.stats.movies")
    }

    private func movieShelf(
        title: String,
        empty: String,
        items: [ShowStats.RankedMovie],
        idPrefix: String,
        caption: @escaping (ShowStats.RankedMovie) -> String?
    ) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text(title)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(theme.text)
            if items.isEmpty {
                Text(empty)
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: DS.Space.xl) {
                        ForEach(items) { item in
                            if let movie = catalog?.movie(withId: item.movieId) {
                                moviePosterButton(movie, caption: caption(item), id: "\(idPrefix).\(movie.id)")
                            }
                        }
                    }
                    .padding(.vertical, DS.Space.m)
                    .padding(.horizontal, DS.Space.s)
                }
                .focusSection()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(idPrefix)
    }

    private var recentShelf: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("Recent Spins")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(theme.text)
            if snap.recent.isEmpty {
                Text("No spins yet")
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: DS.Space.xl) {
                        ForEach(snap.recent) { spin in
                            if let movie = catalog?.movie(withId: spin.movieId) {
                                let category = catalog?.category(withId: spin.categoryId)
                                moviePosterButton(
                                    movie,
                                    caption: "\(category?.name ?? spin.categoryId) · \(TVFormat.spinWhen(spin.timestamp))",
                                    id: "tv.stats.spin.\(movie.id)"
                                )
                            }
                        }
                    }
                    .padding(.vertical, DS.Space.m)
                    .padding(.horizontal, DS.Space.s)
                }
                .focusSection()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.stats.recent")
    }

    private func moviePosterButton(_ movie: Movie, caption: String?, id: String) -> some View {
        let hex = movie.categories.lazy.compactMap { catalog?.category(withId: $0)?.displayHex }.first ?? "#26343A"
        return Button { onOpenMovie(movie) } label: {
            TVPosterTile(movie: movie, colorHex: hex, caption: caption, width: 180)
        }
        .buttonStyle(TVPlainButtonStyle())
        .accessibilityLabel([movie.title, caption].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier(id)
    }

    // MARK: - The Show by the Numbers

    private var showByTheNumbers: some View {
        let numbers = showNumbers
        let dinners = dinnerStats
        return VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("The Show by the Numbers")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(theme.text)
            HStack(alignment: .top, spacing: DS.Space.l) {
                factTile(value: "\(numbers.episodeCount)", caption: "Episodes")
                factTile(value: "\(numbers.movieCount)", caption: "Movies covered")
                factTile(
                    value: numbers.mostCoveredDecade?.label ?? "—",
                    caption: numbers.mostCoveredDecade.map { "Most-covered decade · \($0.count) movies" } ?? "Most-covered decade"
                )
                factTile(
                    value: numbers.mostCoveredCategory?.name ?? "—",
                    caption: numbers.mostCoveredCategory.map { "Most-covered category · \($0.count) movies" } ?? "Most-covered category"
                )
            }
            listenerLeaders(numbers.topListenerMovies)
            dinnerFacts(dinners)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.stats.showNumbers")
    }

    private func factTile(value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Text(value)
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(theme.text)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text(caption)
                .font(.system(size: 22))
                .foregroundStyle(theme.secondary)
                .lineLimit(2)
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, minHeight: 140, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func listenerLeaders(_ movies: [ShowStats.RankedMovie]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text("Top listener-rated")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(theme.text)
            if movies.isEmpty {
                Text(community.ratingAggregates.isEmpty
                     ? "Listener ratings unavailable right now."
                     : "No listener ratings yet.")
                    .font(.system(size: 26))
                    .foregroundStyle(theme.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: DS.Space.xl) {
                        ForEach(movies) { item in
                            if let movie = catalog?.movie(withId: item.movieId) {
                                let avg = item.listenerAverage.map { String(format: "%.1f★", $0) }
                                moviePosterButton(movie, caption: avg, id: "tv.stats.listeners.\(movie.id)")
                            }
                        }
                    }
                    .padding(.vertical, DS.Space.m)
                    .padding(.horizontal, DS.Space.s)
                }
                .focusSection()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.stats.listenerTop")
    }

    private func dinnerFacts(_ dinners: ShowStats.DinnerStats) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text("Dinner stats")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(theme.text)
            if dinners.facts.isEmpty {
                Text("Dinner records aren’t available.")
                    .font(.system(size: 26))
                    .foregroundStyle(theme.secondary)
            } else {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    ForEach(Array(dinners.facts.enumerated()), id: \.offset) { _, fact in
                        Text(fact)
                            .font(.system(size: 26))
                            .foregroundStyle(theme.text)
                    }
                }
            }
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.stats.dinners")
    }

    // MARK: - You vs. Listeners

    @ViewBuilder
    private var youVsListeners: some View {
        if !versus.isEmpty {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                Text("You vs. Listeners")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(theme.text)
                if versus.isSingleOverlap, let row = versus.agreement {
                    comparisonCard(title: "Your overlap", row: row, id: "tv.stats.versus.overlap")
                } else {
                    HStack(alignment: .top, spacing: DS.Space.l) {
                        if let agreement = versus.agreement {
                            comparisonCard(title: "Biggest agreement", row: agreement, id: "tv.stats.versus.agreement")
                        }
                        if let hotTake = versus.hotTake {
                            comparisonCard(title: "Biggest hot take", row: hotTake, id: "tv.stats.versus.hottake")
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tv.stats.youVsListeners")
        }
    }

    private func comparisonCard(title: String, row: ShowStats.ListenerComparison, id: String) -> some View {
        let movie = catalog?.movie(withId: row.movieId)
        return Button {
            if let movie { onOpenMovie(movie) }
        } label: {
            HStack(alignment: .center, spacing: DS.Space.l) {
                if let movie {
                    let hex = movie.categories.lazy.compactMap { catalog?.category(withId: $0)?.displayHex }.first ?? "#26343A"
                    MoviePoster(movie: movie, colorHex: hex, width: 92)
                }
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    Text(title)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(theme.secondary)
                    Text(row.headline)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(theme.text)
                        .lineLimit(3)
                }
                Spacer(minLength: 0)
            }
            .padding(DS.Space.xl)
            .frame(maxWidth: .infinity, minHeight: 160, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        }
        .buttonStyle(TVPlainButtonStyle())
        .disabled(movie == nil)
        .accessibilityIdentifier(id)
        .accessibilityLabel("\(title). \(row.headline)")
    }
}

/// Circular progress for catalog movies watched on this Apple TV.
private struct ShowProgressRing: View {
    let progress: ShowStats.Progress
    let theme: TVTheme

    var body: some View {
        ZStack {
            Circle()
                .stroke(theme.cardAlt, lineWidth: 12)
            Circle()
                .trim(from: 0, to: progress.fraction)
                .stroke(theme.teal, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int((progress.fraction * 100).rounded()))%")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(theme.text)
        }
        .accessibilityHidden(true)
    }
}
