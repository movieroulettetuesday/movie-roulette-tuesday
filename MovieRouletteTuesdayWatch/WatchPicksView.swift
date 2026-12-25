import SwiftUI
import MRTCore

struct WatchPicksView: View {
    let catalogStore: WatchCatalogStore
    let personalStore: WatchPersonalRatingsStore
    @Binding var deepLinkedMovieID: String?

    init(
        catalogStore: WatchCatalogStore,
        personalStore: WatchPersonalRatingsStore,
        deepLinkedMovieID: Binding<String?> = .constant(nil)
    ) {
        self.catalogStore = catalogStore
        self.personalStore = personalStore
        self._deepLinkedMovieID = deepLinkedMovieID
    }

    private var watchlistMovies: [Movie] {
        let ids = personalStore.watchlistMovieIDs
        return catalogStore.movies
            .filter { ids.contains($0.id) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        List {
            if let pick = catalogStore.spinOfTheDay() {
                Section("Spin of the Day") {
                    NavigationLink {
                        WatchMovieDetailView(
                            movie: pick.movie,
                            category: pick.category,
                            catalogStore: catalogStore,
                            personalStore: personalStore
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            if let category = pick.category {
                                let hex = CategoryPalette.hex(forCategoryId: category.id, catalogHex: category.colorHex)
                                Text(category.displayName)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.labelColor(onHex: hex))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(hex: hex), in: Capsule())
                            }
                            Text(pick.movie.title)
                                .font(.headline)
                                .lineLimit(2)
                            Text("\(String(pick.movie.year)) • \(pick.movie.genre)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if !watchlistMovies.isEmpty {
                Section("Watchlist") {
                    ForEach(watchlistMovies.prefix(10)) { movie in
                        let category = movie.categories.first.flatMap { catalogStore.category(for: $0) }
                        NavigationLink {
                            WatchMovieDetailView(
                                movie: movie,
                                category: category,
                                catalogStore: catalogStore,
                                personalStore: personalStore
                            )
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "bookmark.fill")
                                    .font(.caption2)
                                    .foregroundStyle(WatchTheme.teal)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(movie.title)
                                        .font(.footnote.weight(.medium))
                                        .lineLimit(1)
                                    Text(String(movie.year))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }

            if !catalogStore.recentSpins.isEmpty {
                Section("Recent Picks") {
                    ForEach(catalogStore.recentSpins.prefix(10)) { spin in
                        if let movie = catalogStore.movie(for: spin.movieId) {
                            let category = catalogStore.category(for: spin.categoryId)
                            NavigationLink {
                                WatchMovieDetailView(
                                    movie: movie,
                                    category: category,
                                    catalogStore: catalogStore,
                                    personalStore: personalStore
                                )
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(Color(hex: CategoryPalette.hex(
                                            forCategoryId: spin.categoryId,
                                            catalogHex: category?.colorHex
                                        )))
                                        .frame(width: 8, height: 8)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(movie.title)
                                            .font(.footnote.weight(.medium))
                                            .lineLimit(1)
                                        Text(String(movie.year))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Section("Catalog") {
                NavigationLink {
                    WatchCatalogBrowseView(catalogStore: catalogStore, personalStore: personalStore)
                } label: {
                    HStack {
                        Label("Browse Movies", systemImage: "film.stack")
                            .font(.footnote.weight(.medium))
                        Spacer()
                        Text("\(catalogStore.movies.count)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Picks")
        .navigationDestination(item: $deepLinkedMovieID) { movieID in
            if let movie = catalogStore.movie(for: movieID) {
                let category = movie.categories.first.flatMap { catalogStore.category(for: $0) }
                WatchMovieDetailView(
                    movie: movie,
                    category: category,
                    catalogStore: catalogStore,
                    personalStore: personalStore
                )
            } else {
                Text("Movie not found")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct WatchCatalogBrowseView: View {
    let catalogStore: WatchCatalogStore
    let personalStore: WatchPersonalRatingsStore
    @State private var selectedCategoryId: String? = nil

    private var filteredMovies: [Movie] {
        let base: [Movie]
        if let selectedCategoryId {
            base = catalogStore.movies.filter { $0.categories.contains(selectedCategoryId) }
        } else {
            base = catalogStore.movies
        }
        return base.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterChip(title: "All", isSelected: selectedCategoryId == nil, hex: CleanProColors.hubTealDark) {
                            selectedCategoryId = nil
                        }
                        ForEach(catalogStore.categories) { category in
                            let hex = CategoryPalette.hex(forCategoryId: category.id, catalogHex: category.colorHex)
                            filterChip(
                                title: category.name,
                                isSelected: selectedCategoryId == category.id,
                                hex: hex
                            ) {
                                selectedCategoryId = category.id
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(Color.clear)
            }

            Section("\(filteredMovies.count) Movies") {
                ForEach(filteredMovies) { movie in
                    let category = movie.categories.first.flatMap { catalogStore.category(for: $0) }
                    NavigationLink {
                        WatchMovieDetailView(
                            movie: movie,
                            category: category,
                            catalogStore: catalogStore,
                            personalStore: personalStore
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(movie.title)
                                .font(.footnote.weight(.medium))
                                .lineLimit(2)
                            Text("\(String(movie.year)) • \(movie.genre)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Catalog")
    }

    private func filterChip(title: String, isSelected: Bool, hex: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isSelected ? Color.labelColor(onHex: hex) : .primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    isSelected ? Color(hex: hex) : WatchTheme.cardFill,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }
}

struct WatchMovieDetailView: View {
    let movie: Movie
    let category: RouletteCategory?
    let catalogStore: WatchCatalogStore
    let personalStore: WatchPersonalRatingsStore?

    init(
        movie: Movie,
        category: RouletteCategory?,
        catalogStore: WatchCatalogStore,
        personalStore: WatchPersonalRatingsStore? = nil
    ) {
        self.movie = movie
        self.category = category
        self.catalogStore = catalogStore
        self.personalStore = personalStore
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let category {
                    let hex = CategoryPalette.hex(forCategoryId: category.id, catalogHex: category.colorHex)
                    Text(category.displayName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.labelColor(onHex: hex))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(hex: hex), in: Capsule())
                }

                Text(movie.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                Text("\(String(movie.year)) • \(movie.genre)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let personalStore {
                    let onWatchlist = personalStore.status(for: movie.id) == .wantToWatch
                    Button {
                        personalStore.toggleWatchlist(for: movie.id)
                    } label: {
                        Label(
                            onWatchlist ? "On Watchlist" : "Want to Watch",
                            systemImage: onWatchlist ? "bookmark.fill" : "bookmark"
                        )
                        .font(.caption2.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(onWatchlist ? WatchTheme.teal : Color.white.opacity(0.18))
                }

                if let episodeTitle = movie.episodeTitle, !episodeTitle.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Episode")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(WatchTheme.teal)
                        Text(episodeTitle)
                            .font(.caption2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(WatchTheme.cardFill, in: RoundedRectangle(cornerRadius: 10))
                }

                if let streaming = movie.streaming, !streaming.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Where to Watch")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(WatchTheme.peach)
                        if !streaming.stream.isEmpty {
                            Text("Stream: " + streaming.stream.map(\.name).joined(separator: ", "))
                                .font(.caption2)
                        }
                        if !streaming.free.isEmpty {
                            Text("Free: " + streaming.free.map(\.name).joined(separator: ", "))
                                .font(.caption2)
                        }
                        if !streaming.rent.isEmpty {
                            Text("Rent: " + streaming.rent.map(\.name).prefix(3).joined(separator: ", "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if !streaming.buy.isEmpty {
                            Text("Buy: " + streaming.buy.map(\.name).prefix(3).joined(separator: ", "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(WatchTheme.cardFill, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
        .navigationTitle("Movie")
    }
}
