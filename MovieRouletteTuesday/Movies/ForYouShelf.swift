import SwiftUI
import MRTCore

/// 1.2 "For you" shelf on the Movies tab (approved mockup for-you.png): the top 10 from the shared taste
/// model with the first fixed reason under each tile, then "Because you liked X". Posters use the spec
/// fallback tile until the catalog carries `posterPath`.
struct ForYouShelf: View {
    let catalog: MovieCatalog
    let shelf: TasteStore.Shelf
    let ratings: PersonalRatings
    let episodesByGUID: [String: PodcastEpisode]
    var open: (String) -> Void
    /// "See All" on the For You header opens the full For You page (1.2 parity).
    var seeAll: (() -> Void)? = nil
    var toggleWatchlist: (String) -> Void
    var toggleWatched: (String) -> Void
    var notForMe: (String) -> Void

    @State private var whyFor: TasteRanked?
    @ScaledMetric(relativeTo: .body) private var tileWidth: CGFloat = 112

    var body: some View {
        if !shelf.forYou.isEmpty {
            Section {
                row(shelf.forYou.map { ($0.movieId, $0) })
            } header: {
                header("For You", subtitle: "Picked from your ratings and the show’s latest episodes", seeAll: seeAll)
            }
            .sheet(item: $whyFor) { item in
                WhyThisSheet(catalog: catalog, item: item, lookup: lookup, open: { whyFor = nil; open($0) },
                             toggleWatchlist: toggleWatchlist, notForMe: { whyFor = nil; notForMe($0) },
                             onWatchlist: ratings.status(for: item.movieId) == .wantToWatch)
                    .presentationDetents([.medium, .large])
                    .dsResizableSheet()
            }
        }
        if let anchor = shelf.anchorId, let title = catalog.movie(withId: anchor)?.title, !shelf.related.isEmpty {
            Section {
                row(shelf.related.map { ($0, nil) })
            } header: {
                header("Because You Liked \(title)", subtitle: nil)
            }
        }
    }

    private func header(_ title: String, subtitle: String?, seeAll: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(.primary).textCase(nil)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: DS.Space.s)
                if let seeAll {
                    Button("See All", action: seeAll)
                        .font(.subheadline)
                        .textCase(nil)
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("foryou-see-all")
                }
            }
            if let subtitle {
                Text(subtitle).font(.footnote).foregroundStyle(.secondary).textCase(nil)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func row(_ items: [(String, TasteRanked?)]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: DS.Space.m) {
                ForEach(items, id: \.0) { id, ranked in
                    if let movie = catalog.movie(withId: id) { tile(movie, ranked) }
                }
            }
            .padding(.horizontal, DS.Space.l)
        }
        .listRowInsets(EdgeInsets(top: DS.Space.s, leading: 0, bottom: DS.Space.s, trailing: 0))
        .listRowBackground(Color.clear)
    }

    private func tile(_ movie: Movie, _ ranked: TasteRanked?) -> some View {
        let caption = ranked.flatMap { TasteReasonText.first($0.reasons, lookup) }
        return Button { open(movie.id) } label: {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                MoviePoster(movie: movie, colorHex: colorHex(movie), width: tileWidth)
                    .overlay(alignment: .bottomLeading) {
                        if !movie.episodeIds.isEmpty {
                            Label("On the show", systemImage: "mic.fill")
                                .font(.caption2.weight(.medium))
                                .labelStyle(.titleAndIcon)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, DS.Space.s).padding(.vertical, DS.Space.xs)
                                .background(.black.opacity(0.55), in: Capsule())
                                .foregroundStyle(.white)
                                .padding(DS.Space.xs)
                                .accessibilityHidden(true)
                        }
                    }
                Text(movie.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                if let caption {
                    Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(width: tileWidth, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([movie.title, String(movie.year), caption].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("foryou-\(movie.id)")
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

    /// Poster fallback colour: the movie's first category colour.
    static func colorHex(_ movie: Movie, catalog: MovieCatalog?) -> String {
        movie.categories.lazy.compactMap { id in catalog?.categories.first { $0.id == id }?.displayHex }.first ?? "#26343A"
    }

    private var lookup: TasteReasonText.Lookup {
        Self.lookup(catalog: catalog, ratings: ratings, episodesByGUID: episodesByGUID)
    }

    static func lookup(catalog: MovieCatalog, ratings: PersonalRatings, episodesByGUID: [String: PodcastEpisode]) -> TasteReasonText.Lookup {
        let titles = Dictionary(catalog.movies.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let stars = Dictionary(ratings.entries.compactMap { k, v in v.halfStars.map { (k, $0) } }, uniquingKeysWith: { a, _ in a })
        let cats = Dictionary(catalog.categories.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let eps = episodesByGUID.mapValues(\.title)
        return .init(movieTitle: { titles[$0] }, halfStars: { stars[$0] }, categoryName: { cats[$0] }, episodeTitle: { eps[$0] })
    }
}

extension TasteRanked: @retroactive Identifiable {
    public var id: String { movieId }
}

/// "Why this?" sheet: the fixed reasons, then Watchlist / Not for Me. No generated text in 1.2.
private struct WhyThisSheet: View {
    let catalog: MovieCatalog
    let item: TasteRanked
    let lookup: TasteReasonText.Lookup
    var open: (String) -> Void
    var toggleWatchlist: (String) -> Void
    var notForMe: (String) -> Void
    @State var onWatchlist: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let movie = catalog.movie(withId: item.movieId)
        NavigationStack {
            List {
                if let movie {
                    Section {
                        Button { open(movie.id) } label: {
                            HStack(spacing: DS.Space.m) {
                                MoviePoster(movie: movie, colorHex: "#26343A", width: 48)
                                VStack(alignment: .leading) {
                                    Text(movie.title).font(.headline)
                                    Text("\(String(movie.year)) · \(movie.genre)").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section("Why This?") {
                    ForEach(Array(item.reasons.compactMap { TasteReasonText.text($0, lookup) }.enumerated()), id: \.offset) { _, line in
                        Text(line)
                    }
                }
                Section {
                    Button(onWatchlist ? "Remove from Watchlist" : "Add to Watchlist") {
                        toggleWatchlist(item.movieId); onWatchlist.toggle()
                    }
                    Button("Not for Me", role: .destructive) { notForMe(item.movieId) }
                } footer: {
                    Text("Worked out on your device from your ratings. Nothing is sent.")
                }
            }
            .navigationTitle("Why This?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    SheetDoneButton { dismiss() }
                }
            }
        }
        .dsResizableSheet()
    }
}
