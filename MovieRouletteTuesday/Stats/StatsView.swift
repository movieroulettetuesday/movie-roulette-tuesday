import Charts
import SwiftUI
import MRTCore

struct StatsView: View {
    let history: SpinHistoryStore
    let catalog: MovieCatalog?
    var episodesByGUID: [String: PodcastEpisode] = [:]
    var showArtworkURL: URL? = nil
    var liveEpisodeCount: Int = 0

    @Environment(PersonalRatingsStore.self) private var personal
    @Environment(CommunityService.self) private var community
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var path: [MoviesRoute] = []
    @State private var shareImage: Image?

    private var usesGrid: Bool { horizontalSizeClass == .regular }

    private var mine: PersonalRatingsSummary {
        PersonalRatingsSummary(ratings: personal.ratings, catalog: catalog)
    }

    private var snap: StatsCalculator.Snapshot {
        StatsCalculator.snapshot(history: history.results, catalog: catalog, archive: history.archive)
    }

    private var progress: ShowProgress {
        PersonalShowStats.showProgress(ratings: personal.ratings, catalog: catalog)
    }

    private var ratingHistogram: [RatingBucket] {
        PersonalShowStats.ratingHistogram(ratings: personal.ratings)
    }

    private var personalMovieIDs: Set<String> {
        PersonalShowStats.personalMovieIDs(
            ratings: personal.ratings,
            spinStats: history.stats,
            catalog: catalog
        )
    }

    private var personalDecades: [CountedDecade] {
        PersonalShowStats.decadeHistogram(movieIDs: personalMovieIDs, catalog: catalog)
    }

    private var dinners: DinnerCatalog { AppDinners.shared }

    private var showNumbers: ShowByTheNumbers {
        ShowByTheNumbers.compute(catalog: catalog, liveEpisodeCount: liveEpisodeCount, dinners: dinners)
    }

    private var dinnerStats: DinnerStats {
        DinnerStats.compute(dinners)
    }

    private var listenerTop: [ListenerMovieRank] {
        ListenerStats.topRated(aggregates: community.ratingAggregates, catalog: catalog)
    }

    private var youVsListeners: YouVsListeners? {
        YouVsListeners.compute(
            ratings: personal.ratings,
            aggregates: community.ratingAggregates,
            catalog: catalog
        )
    }

    private var shareFacts: StatsShareFacts {
        StatsShareFacts.make(
            catalog: catalog,
            ratings: personal.ratings,
            history: history.results,
            archive: history.archive
        )
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { proxy in
                let columns = StatsGridLayout.columnCount(forWidth: proxy.size.width, isRegularWidth: usesGrid)
                ScrollView {
                    VStack(alignment: .leading, spacing: CleanPro.spacing) {
                        kpiSection(width: proxy.size.width)
                        chartsSection(columns: columns)
                        personalRows
                        showByTheNumbers
                        if let comparison = youVsListeners {
                            youVsListenersSection(comparison)
                        }
                        shareCardSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { CleanProBackground() }
            .navigationTitle("Stats")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    shareToolbarButton
                }
            }
            .navigationDestination(for: MoviesRoute.self) { route in
                destination(for: route)
            }
        }
        .onAppear { renderShareImage() }
        .onChange(of: colorScheme) { _, _ in renderShareImage() }
        .onChange(of: history.results.count) { _, _ in renderShareImage() }
        .onChange(of: personal.ratings) { _, _ in renderShareImage() }
        .task {
            await community.refreshAllListenerRatings(movieIds: catalog?.movies.map(\.id) ?? [])
        }
        .accessibilityIdentifier("stats-tab")
    }

    @ViewBuilder
    private func destination(for route: MoviesRoute) -> some View {
        switch route {
        case .movie(let id):
            if let movie = catalog?.movie(withId: id) {
                MoviePageView(
                    movie: movie,
                    catalog: catalog,
                    episodesByGUID: episodesByGUID,
                    showArtworkURL: showArtworkURL,
                    context: .stats
                )
            } else {
                ContentUnavailableView("Movie Not Found", systemImage: "film")
            }
        case .episode(let guid):
            if let episode = episodesByGUID[guid] {
                EpisodeDetailView(
                    episode: episode,
                    catalog: catalog,
                    show: catalog?.showInfo ?? .mrt,
                    showArtworkURL: showArtworkURL,
                    episodesByGUID: episodesByGUID
                )
            } else {
                ContentUnavailableView("Episode Not Found", systemImage: "mic.slash")
            }
        case .forYou:
            EmptyView()
        }
    }

    // MARK: - KPI tiles

    private func kpiSection(width: CGFloat) -> some View {
        let fourUp = usesGrid && width >= 640 && !dynamicTypeSize.isAccessibilitySize
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
            count: fourUp ? 4 : 2
        )
        return LazyVGrid(columns: columns, spacing: 12) {
            kpiTile(title: "Total Spins", value: "\(snap.totalSpins)", symbol: "arrow.triangle.2.circlepath")
            progressTile
            kpiTile(
                title: "Your Avg ★",
                value: mine.averageStars.map { HalfStars.label(stars: $0) } ?? "—",
                symbol: "star.fill"
            )
            kpiTile(title: "Watchlist", value: "\(mine.watchlistCount)", symbol: "bookmark.fill")
        }
        .accessibilityIdentifier("stats-kpis")
    }

    private func kpiTile(title: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.title.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .cleanProCard(padding: 14)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(value)")
    }

    private var progressTile: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Show Movies Watched")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            HStack(spacing: 10) {
                ShowProgressRing(progress: progress)
                    .frame(width: 44, height: 44)
                Text(progress.label)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .cleanProCard(padding: 14)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Show Movies Watched, \(progress.watched) of \(progress.total)")
    }

    // MARK: - Charts

    private var populatedChartKinds: Set<StatsChartKind> {
        var kinds: Set<StatsChartKind> = []
        if !snap.categoryBreakdown.isEmpty { kinds.insert(.category) }
        if PersonalShowStats.hasAnyRatings(ratingHistogram) { kinds.insert(.rating) }
        if !personalDecades.isEmpty { kinds.insert(.decade) }
        return kinds
    }

    @ViewBuilder
    private func chartsSection(columns: Int) -> some View {
        if columns >= 2 {
            // Empty charts leave the two-column grid and become full-width
            // notes, so a short empty card never sits beside a tall chart.
            ForEach(Array(StatsChartLayout.plan(populated: populatedChartKinds).enumerated()), id: \.offset) { _, block in
                chartBlock(block)
            }
        } else {
            categoryChart
            ratingChart
            decadeChart
        }
    }

    @ViewBuilder
    private func chartBlock(_ block: StatsChartLayout.Block) -> some View {
        switch block {
        case .emptyNote(let kind):
            emptyChartNote(kind)
        case .row(let kinds):
            if kinds.count == 1, let kind = kinds.first {
                chartView(kind)
            } else {
                HStack(alignment: .top, spacing: CleanPro.spacing) {
                    ForEach(kinds, id: \.self) { kind in
                        chartView(kind)
                            .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func chartView(_ kind: StatsChartKind) -> some View {
        switch kind {
        case .category: categoryChart
        case .rating: ratingChart
        case .decade: decadeChart
        }
    }

    @ViewBuilder
    private func emptyChartNote(_ kind: StatsChartKind) -> some View {
        switch kind {
        case .category:
            CleanProSection("By Category") {
                chartNote("Spin the wheel to see your category mix.")
            }
            .accessibilityIdentifier("stats-category-chart")
        case .rating:
            CleanProSection("Rating Distribution") {
                chartNote("Rate a movie to see your rating spread.")
            }
            .accessibilityIdentifier("stats-rating-chart")
        case .decade:
            CleanProSection("Decades") {
                chartNote("Spin, watch, or rate a movie to see your decades.")
            }
            .accessibilityIdentifier("stats-decade-chart")
        }
    }

    private var categoryChart: some View {
        CleanProSection("By Category") {
            if snap.categoryBreakdown.isEmpty {
                chartNote("Spin the wheel to see your category mix.")
            } else {
                let rows = categoryChartRows
                Chart(rows) { row in
                    SectorMark(
                        angle: .value("Spins", row.count),
                        innerRadius: .ratio(0.58),
                        angularInset: 1.4
                    )
                    .foregroundStyle(row.color)
                    .cornerRadius(3)
                }
                .chartLegend(.hidden)
                .frame(height: 176)
                .accessibilityLabel("Category donut chart")

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rows) { row in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(row.color)
                                .frame(width: 10, height: 10)
                            Text(row.name)
                                .lineLimit(1)
                            Spacer()
                            Text("×\(row.count)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
        .accessibilityIdentifier("stats-category-chart")
    }

    private var categoryChartRows: [CategoryChartRow] {
        snap.categoryBreakdown.map { item in
            let category = catalog?.category(withId: item.id)
            return CategoryChartRow(
                id: item.id,
                name: category?.displayName ?? item.id,
                count: item.count,
                color: CleanPro.category(category)
            )
        }
    }

    private var ratingChart: some View {
        CleanProSection("Rating Distribution") {
            if !PersonalShowStats.hasAnyRatings(ratingHistogram) {
                chartNote("Rate a movie to see your rating spread.")
            } else {
                Chart(ratingHistogram) { bucket in
                    BarMark(
                        x: .value("Stars", bucket.label),
                        y: .value("Movies", bucket.count)
                    )
                    .foregroundStyle(Brand.accentTeal)
                    .cornerRadius(4)
                }
                .chartXAxis {
                    AxisMarks(values: ratingHistogram.map(\.label)) { value in
                        AxisValueLabel {
                            if let label = value.as(String.self) {
                                Text(label)
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
                .frame(height: 180)
                .accessibilityLabel("Rating distribution histogram")
            }
        }
        .accessibilityIdentifier("stats-rating-chart")
    }

    private var decadeChart: some View {
        CleanProSection("Decades") {
            if personalDecades.isEmpty {
                chartNote("Spin, watch, or rate a movie to see your decades.")
            } else {
                Chart(personalDecades) { row in
                    BarMark(
                        x: .value("Decade", row.decade),
                        y: .value("Movies", row.count)
                    )
                    .foregroundStyle(Brand.accentPeach)
                    .cornerRadius(4)
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
                .frame(height: 180)
                .accessibilityLabel("Decades bar chart")
            }
        }
        .accessibilityIdentifier("stats-decade-chart")
    }

    private func chartNote(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
    }

    // MARK: - Personal rows

    @ViewBuilder
    private var personalRows: some View {
        if !snap.mostSpunMovies.isEmpty {
            mostSpun
        }
        if !mine.topRated.isEmpty {
            topRated
        }
        if !snap.recent.isEmpty {
            recent
        }
        if !snap.genreBreakdown.isEmpty {
            genres
        }
        if mine.ratedCount > 0 || mine.watchlistCount > 0 || mine.watchedCount > 0 {
            yourRatings
        }
    }

    private var mostSpun: some View {
        CleanProSection("Most Spun") {
            ForEach(snap.mostSpunMovies.prefix(5), id: \.id) { row in
                movieRow(
                    movieId: row.id,
                    subtitle: catalog?.movie(withId: row.id).map { "\($0.year) · \($0.genre)" },
                    trailing: "×\(row.count)"
                )
            }
            if let top = snap.mostSpunCategory {
                HStack(spacing: 8) {
                    Circle()
                        .fill(CleanPro.category(catalog?.category(withId: top.id)))
                        .frame(width: 10, height: 10)
                    Text("Top category")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(catalog?.category(withId: top.id)?.displayName ?? top.id)
                    Text("×\(top.count)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .font(.subheadline)
            }
        }
        .accessibilityIdentifier("stats-most-spun")
    }

    private var topRated: some View {
        CleanProSection("Your Top Rated", footer: "Your top-rated movies.") {
            ForEach(mine.topRated, id: \.movieId) { rated in
                movieRow(
                    movieId: rated.movieId,
                    subtitle: catalog?.movie(withId: rated.movieId).map { "\($0.year) · \($0.genre)" },
                    trailingStars: rated.halfStars
                )
            }
        }
        .accessibilityIdentifier("stats-top-rated")
    }

    private var recent: some View {
        CleanProSection("Recent Spins") {
            ForEach(snap.recent) { spin in
                movieRow(
                    movieId: spin.movieId,
                    subtitle: catalog?.category(withId: spin.categoryId)?.displayName ?? spin.categoryId,
                    trailing: spin.timestamp.formatted(.relative(presentation: .named))
                )
            }
        }
        .accessibilityIdentifier("stats-recent")
    }

    private var genres: some View {
        CleanProSection("By Genre") {
            ForEach(snap.genreBreakdown.prefix(12), id: \.genre) { row in
                LabeledContent(row.genre, value: "×\(row.count)")
            }
        }
    }

    private var yourRatings: some View {
        CleanProSection("Your Ratings") {
            LabeledContent("Movies rated", value: "\(mine.ratedCount)")
            if let average = mine.averageStars {
                LabeledContent("Your average") {
                    Text("\(HalfStars.label(stars: average)) ★")
                }
            }
            LabeledContent("Watched", value: "\(mine.watchedCount)")
            LabeledContent("On your watchlist", value: "\(mine.watchlistCount)")
        }
    }

    @ViewBuilder
    private func movieRow(
        movieId: String,
        subtitle: String?,
        trailing: String? = nil,
        trailingStars: Int? = nil
    ) -> some View {
        let movie = catalog?.movie(withId: movieId)
        let row = HStack(spacing: 12) {
            if let movie {
                MoviePoster(
                    movie: movie,
                    colorHex: ForYouShelf.colorHex(movie, catalog: catalog),
                    width: 36
                )
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.secondary.opacity(0.15))
                    .frame(width: 36, height: 36 / CGFloat(DesignSpec.posterAspect))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(movie?.title ?? movieId)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let trailingStars {
                StarRatingView(halfStars: trailingStars, font: .caption, tint: .orange)
            } else if let trailing {
                Text(trailing)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .frame(minHeight: 44)

        if movie != nil {
            NavigationLink(value: MoviesRoute.movie(movieId)) { row }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the movie page")
        } else {
            row
        }
    }

    // MARK: - Show by the numbers

    private var showByTheNumbers: some View {
        CleanProSection(
            "The Show by the Numbers",
            footer: "Catalog and dinner facts from the show, plus listener ratings when they are available."
        ) {
            LabeledContent("Episodes", value: "\(showNumbers.episodeCount)")
            LabeledContent("Movies covered", value: "\(showNumbers.movieCount)")
            if let decade = showNumbers.mostCoveredDecade {
                LabeledContent("Most-covered decade", value: "\(decade.decade) · \(decade.count)")
            }
            if let category = showNumbers.mostCoveredCategory {
                LabeledContent("Most-covered category") {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(CleanPro.category(catalog?.category(withId: category.id)))
                            .frame(width: 10, height: 10)
                        Text(catalog?.category(withId: category.id)?.displayName ?? category.id)
                    }
                }
            }

            listenerFavorites

            dinnerFacts
        }
        .accessibilityIdentifier("stats-show-numbers")
    }

    @ViewBuilder
    private var listenerFavorites: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Top listener-rated")
                .font(.subheadline.weight(.semibold))
                .padding(.top, 4)
            if listenerTop.isEmpty {
                Text(community.ratingAggregates.isEmpty
                     ? "Listener ratings appear here when the show’s server is reachable."
                     : "Listener favorites show up once a movie has a few ratings.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(listenerTop) { row in
                    movieRow(
                        movieId: row.movieId,
                        subtitle: "\(row.count) listener ratings",
                        trailing: "\(HalfStars.label(stars: row.average)) ★"
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var dinnerFacts: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Dinner stats")
                .font(.subheadline.weight(.semibold))
                .padding(.top, 4)
            if dinnerStats.loggedCount == 0 {
                Text("Dinner notes from the show will appear here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                LabeledContent("Dinners logged", value: "\(dinnerStats.loggedCount)")
                LabeledContent("With a main", value: "\(dinnerStats.withMainCount)")
                LabeledContent("With dessert", value: "\(dinnerStats.withDessertCount)")
                if let dish = dinnerStats.topDish {
                    LabeledContent("Most logged dish", value: "\(dish.name) · \(dish.count)")
                }
                if let main = dinnerStats.topMain, main.name.localizedCaseInsensitiveCompare(dinnerStats.topDish?.name ?? "") != .orderedSame {
                    LabeledContent("Most logged main", value: "\(main.name) · \(main.count)")
                }
            }
        }
    }

    // MARK: - You vs listeners

    private func youVsListenersSection(_ comparison: YouVsListeners) -> some View {
        CleanProSection(
            "You vs. Listeners",
            footer: "Listener averages use movies with at least \(ListenerStats.minimumVotes) ratings."
        ) {
            if let agreement = comparison.agreement {
                comparisonRow(
                    title: "Biggest agreement",
                    comparison: agreement
                )
            }
            if let hotTake = comparison.hotTake {
                if comparison.agreement?.movieId != hotTake.movieId {
                    comparisonRow(
                        title: "Biggest hot take",
                        comparison: hotTake
                    )
                } else if comparison.comparisons.count == 1 {
                    Text("That’s the only movie with both your rating and enough listener votes.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("stats-you-vs-listeners")
    }

    private func comparisonRow(title: String, comparison: YouVsListeners.Comparison) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            movieRow(
                movieId: comparison.movieId,
                subtitle: "You rated \(HalfStars.label(comparison.yourHalfStars))★ · listeners average \(HalfStars.label(stars: comparison.listenerAverage))★",
                trailing: nil
            )
        }
    }

    // MARK: - Share

    private var shareCardSection: some View {
        CleanProSection("Share your stats") {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("MRT Stats Card")
                        .font(.headline)
                    Text("Top category, favorite decade, movies watched, and your average.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                shareLink(label: "Share")
            }
        }
        .accessibilityIdentifier("stats-share-card")
    }

    @ViewBuilder
    private var shareToolbarButton: some View {
        shareLink(label: "Share stats")
            .accessibilityIdentifier("stats-share")
    }

    @ViewBuilder
    private func shareLink(label: String) -> some View {
        if let shareImage {
            ShareLink(
                item: shareImage,
                subject: Text("My Movie Roulette Tuesday stats"),
                preview: SharePreview("My MRT Stats", image: shareImage)
            ) {
                Label(label, systemImage: "square.and.arrow.up")
            }
        } else {
            Button(action: {}) {
                Label(label, systemImage: "square.and.arrow.up")
            }
            .disabled(true)
        }
    }

    private func renderShareImage() {
        shareImage = StatsShareCardRenderer.image(
            facts: shareFacts,
            categories: catalog?.categories ?? [],
            scheme: colorScheme
        )
    }
}

private struct CategoryChartRow: Identifiable {
    let id: String
    let name: String
    let count: Int
    let color: Color
}

private struct ShowProgressRing: View {
    let progress: ShowProgress

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.22), lineWidth: 6)
            Circle()
                .trim(from: 0, to: progress.fraction)
                .stroke(Brand.accentTeal, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(progress.total == 0 ? "—" : "\(Int((progress.fraction * 100).rounded()))%")
                .font(.caption2.weight(.bold).monospacedDigit())
                .minimumScaleFactor(0.6)
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    StatsView(history: SpinHistoryStore(fileStore: nil), catalog: nil)
        .environment(PersonalRatingsStore(fileStore: nil))
        .environment(CommunityService.preview())
}
