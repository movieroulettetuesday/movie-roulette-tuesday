import SwiftUI
import MRTCore
import MRTShared

/// 1.2 "For You" on the Apple TV Movies tab (approved mockup for-you.png, Apple TV frame):
/// the top 10 from the shared taste model with the first reason under each poster, then
/// "Because You Liked X". Long-press Select on a poster for Watchlist, Mark Watched, Why This?
/// and Not for Me (the iOS long-press menu). Worked out on this Apple TV; nothing is sent.
struct TVForYouShelf: View {
    let catalog: MovieCatalog
    let shelf: TasteStore.Shelf
    let ratings: PersonalRatings
    let episodesByGUID: [String: PodcastEpisode]
    var open: (Movie) -> Void
    var toggleWatchlist: (String) -> Void
    var toggleWatched: (String) -> Void
    var notForMe: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var whyFor: TasteRanked?

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    static let tileWidth: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if !shelf.forYou.isEmpty {
                section(title: "For You", subtitle: "Picked from your ratings and the show’s latest episodes",
                        items: shelf.forYou.prefix(10).map { ($0.movieId, Optional($0)) }, id: "tv.foryou")
            }
            if let anchor = shelf.anchorId, let title = catalog.movie(withId: anchor)?.title, !shelf.related.isEmpty {
                section(title: "Because You Liked \(title)", subtitle: nil,
                        items: shelf.related.map { ($0, nil) }, id: "tv.becauseyouliked")
            }
        }
        .sheet(item: $whyFor) { item in
            TVWhyThisView(catalog: catalog, item: item, lookup: lookup,
                          onWatchlist: ratings.status(for: item.movieId) == .wantToWatch,
                          toggleWatchlist: { toggleWatchlist(item.movieId) },
                          notForMe: { whyFor = nil; notForMe(item.movieId) },
                          close: { whyFor = nil })
        }
    }

    private func section(title: String, subtitle: String?, items: [(String, TasteRanked?)], id: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(theme.text)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 24))
                        .foregroundStyle(theme.secondary)
                }
                Capsule()
                    .fill(LinearGradient(colors: [DS.brass, DS.brassLight], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 48, height: 3)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 36) {
                    ForEach(items, id: \.0) { movieId, ranked in
                        if let movie = catalog.movie(withId: movieId) { tile(movie, ranked) }
                    }
                }
                .padding(.vertical, 24)
                .padding(.horizontal, 8)
            }
            .focusSection()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    private func tile(_ movie: Movie, _ ranked: TasteRanked?) -> some View {
        let caption = ranked.flatMap { TasteReasonText.first($0.reasons, lookup) }
        return Button { open(movie) } label: {
            TVPosterTile(movie: movie, colorHex: colorHex(movie), caption: caption, width: Self.tileWidth)
        }
        .buttonStyle(TVPlainButtonStyle())
        .accessibilityLabel([movie.title, String(movie.year), caption].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("tv.foryou.\(movie.id)")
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

    private func colorHex(_ movie: Movie) -> String {
        movie.categories.lazy.compactMap { id in catalog.categories.first { $0.id == id }?.displayHex }.first ?? "#26343A"
    }

    private var lookup: TasteReasonText.Lookup {
        let titles = Dictionary(catalog.movies.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let stars = Dictionary(ratings.entries.compactMap { k, v in v.halfStars.map { (k, $0) } }, uniquingKeysWith: { a, _ in a })
        let cats = Dictionary(catalog.categories.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let eps = episodesByGUID.mapValues(\.title)
        return .init(movieTitle: { titles[$0] }, halfStars: { stars[$0] }, categoryName: { cats[$0] }, episodeTitle: { eps[$0] })
    }
}

/// Poster, "On the show" tag, title and an optional reason line. Grows on focus.
struct TVPosterTile: View {
    let movie: Movie
    let colorHex: String
    var caption: String?
    var width: CGFloat

    @Environment(\.isFocused) private var isFocused
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = TVTheme(scheme: scheme)
        VStack(alignment: .leading, spacing: 10) {
            MoviePoster(movie: movie, colorHex: colorHex, width: width)
                .overlay(alignment: .bottomLeading) {
                    if !movie.episodeIds.isEmpty {
                        Label("On the show", systemImage: "mic.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(.black.opacity(0.6), in: Capsule())
                            .foregroundStyle(.white)
                            .padding(8)
                            .accessibilityHidden(true)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous)
                        .strokeBorder(isFocused ? DS.brassLight : .clear, lineWidth: 4)
                )
                .shadow(color: .black.opacity(isFocused ? 0.5 : 0), radius: isFocused ? 20 : 0, y: 10)
            Text(movie.title)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(theme.text)
                .lineLimit(1)
            if let caption {
                Text(caption)
                    .font(.system(size: 20))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(2)
            }
        }
        .frame(width: width, alignment: .leading)
        .scaleEffect(isFocused ? 1.08 : 1, anchor: .top)
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// "Why This?": the fixed reasons, then Watchlist / Not for Me. No generated text in 1.2.
private struct TVWhyThisView: View {
    let catalog: MovieCatalog
    let item: TasteRanked
    let lookup: TasteReasonText.Lookup
    @State var onWatchlist: Bool
    var toggleWatchlist: () -> Void
    var notForMe: () -> Void
    var close: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = TVTheme(scheme: scheme)
        let movie = catalog.movie(withId: item.movieId)
        HStack(alignment: .top, spacing: 60) {
            if let movie {
                MoviePoster(movie: movie, colorHex: "#26343A", width: 300)
            }
            VStack(alignment: .leading, spacing: 22) {
                Text("Why This?")
                    .font(.system(size: 56, weight: .bold))
                    .foregroundStyle(theme.text)
                if let movie {
                    Text(verbatim: "\(movie.title) · \(String(movie.year))")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(theme.secondary)
                }
                ForEach(Array(item.reasons.compactMap { TasteReasonText.text($0, lookup) }.enumerated()), id: \.offset) { _, line in
                    Label(line, systemImage: "checkmark.circle")
                        .font(.system(size: 30))
                        .foregroundStyle(theme.text)
                }
                HStack(spacing: 24) {
                    Button(onWatchlist ? "Remove from Watchlist" : "Add to Watchlist") {
                        toggleWatchlist(); onWatchlist.toggle()
                    }
                    .accessibilityIdentifier("tv.why.watchlist")
                    Button("Not for Me", role: .destructive, action: notForMe)
                        .accessibilityIdentifier("tv.why.notforme")
                }
                .padding(.top, 12)
                Text("Worked out on your Apple TV from your ratings. Nothing is sent.")
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
            }
        }
        .padding(80)
        .onExitCommand(perform: close)
        .accessibilityIdentifier("tv.why")
    }
}

extension TasteRanked: @retroactive Identifiable {
    public var id: String { movieId }
}

/// "How was it?" after Mark Watched on an unrated movie (1.2 rate after watching, approved
/// mockup rate-after-watching.png adapted to the remote): Select a star to save, or Not Now.
/// Saved on this Apple TV only; it tunes For You.
struct TVRateAfterWatchingView: View {
    let movie: Movie
    var save: (_ halfStars: Int) -> Void
    var close: () -> Void

    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Int?

    var body: some View {
        let theme = TVTheme(scheme: scheme)
        VStack(spacing: 30) {
            Text("How Was \(movie.title)?")
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
            Text("Your rating tunes For You. It stays on this Apple TV.")
                .font(.system(size: 28))
                .foregroundStyle(theme.secondary)
            HStack(spacing: 18) {
                ForEach(1...5, id: \.self) { star in
                    Button { save(star * 2); close() } label: {
                        Image(systemName: star <= (focused ?? 0) ? "star.fill" : "star")
                            .font(.system(size: 64))
                            .foregroundStyle(star <= (focused ?? 0) ? Brand.jackpotGold : theme.secondary)
                            .frame(width: 96, height: 96)
                    }
                    .buttonStyle(TVPlainButtonStyle())
                    .focused($focused, equals: star)
                    .accessibilityLabel("\(star) \(star == 1 ? "star" : "stars")")
                    .accessibilityIdentifier("tv.rateAfter.star.\(star)")
                }
            }
            .focusSection()
            Button("Not Now", action: close)
                .accessibilityIdentifier("tv.rateAfter.notNow")
        }
        .padding(80)
        .onExitCommand(perform: close)
        .accessibilityIdentifier("tv.rateAfter")
    }
}
