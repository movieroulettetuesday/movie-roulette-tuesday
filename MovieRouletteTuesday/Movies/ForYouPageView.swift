import SwiftUI
import MRTCore

/// 1.2 parity: the full For You page, opened from "See All" on the For You
/// shelf (approved mockups iphone-for-you-rewatch / ipad-for-you-rewatch).
/// "New to Me" is the normal ranking (up to 40); "Rewatch Favorites" is
/// watched movies you rated 4 stars or more. Same rules as Android.
/// Tiles push `MoviesRoute.movie` in the host stack (iPhone stack or the
/// iPad detail column).
struct ForYouPageView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case newToMe, rewatch
        var id: String { rawValue }
        var title: String { self == .newToMe ? "New to Me" : "Rewatch Favorites" }
        var subtitle: String {
            self == .newToMe ? "Movies you haven’t seen, picked from your taste" : "Movies you’ve watched and rated 4 stars or more"
        }
        var emptyText: String {
            self == .newToMe ? "Rate a few movies and For You fills in." : "Rate a movie 4 stars or more and it’ll wait for you here."
        }
        var emptySymbol: String { self == .newToMe ? "sparkles" : "star.fill" }
    }

    let catalog: MovieCatalog
    let history: SpinHistoryStore
    var episodesByGUID: [String: PodcastEpisode] = [:]

    @Environment(PersonalRatingsStore.self) private var personal
    @State private var taste = TasteStore.shared
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    @SceneStorage("forYouPage.tab") private var tab: Tab = .newToMe
    @ScaledMetric(relativeTo: .body) private var minTile: CGFloat = 150

    private var services: MyServices { MyServices(serialized: myServicesRaw) }

    var body: some View {
        let page = taste.page(catalog: catalog, ratings: personal.ratings, recentSpins: history.results, services: services)
        let items = tab == .newToMe ? page.newToMe : page.rewatch
        GeometryReader { proxy in
            let layout = gridLayout(width: proxy.size.width)
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    Picker("For You", selection: $tab) {
                        ForEach(Tab.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("foryou-page-tabs")

                    Text(tab.subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("foryou-page-subtitle")

                    if items.isEmpty {
                        empty
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(layout.tile), spacing: layout.spacing, alignment: .top),
                                                 count: layout.columns),
                                  alignment: .leading, spacing: DS.Space.l) {
                            ForEach(items) { ranked in
                                if let movie = catalog.movie(withId: ranked.movieId) {
                                    tile(movie, ranked, width: layout.tile)
                                }
                            }
                        }
                        .accessibilityIdentifier("foryou-page-grid")
                    }
                }
                .padding(.horizontal, DS.Space.l)
                .padding(.top, DS.Space.s)
                .padding(.bottom, DS.Space.xl)
            }
        }
        .background { CleanProBackground() }
        .navigationTitle("For You")
        .navigationBarTitleDisplayMode(.large)
        .accessibilityIdentifier("foryou-page")
    }

    private func gridLayout(width: CGFloat) -> (columns: Int, tile: CGFloat, spacing: CGFloat) {
        let spacing = DS.Space.m
        let inner = max(width - DS.Space.l * 2, minTile)
        let columns = max(2, Int((inner + spacing) / (minTile + spacing)))
        let tile = floor((inner - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        return (columns, tile, spacing)
    }

    private var empty: some View {
        VStack(spacing: DS.Space.m) {
            Image(systemName: tab.emptySymbol)
                .font(.title2)
                .foregroundStyle(Color.orange)
                .frame(width: 56, height: 56)
                .background(Color.orange.opacity(0.14), in: Circle())
            Text(tab.emptyText)
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 72)
        .padding(.horizontal, DS.Space.l)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("foryou-page-empty")
    }

    private func tile(_ movie: Movie, _ ranked: TasteRanked, width: CGFloat) -> some View {
        let rewatch = tab == .rewatch
        let halfStars = personal.halfStars(for: movie.id)
        let line: String? = rewatch
            ? ForYouPage.whereLine(movie, services: TasteInputs.serviceNames(services, catalog: catalog))
            : TasteReasonText.first(ranked.reasons, ForYouShelf.lookup(catalog: catalog, ratings: personal.ratings, episodesByGUID: episodesByGUID))
        return NavigationLink(value: MoviesRoute.movie(movie.id)) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                MoviePoster(movie: movie, colorHex: ForYouShelf.colorHex(movie, catalog: catalog), width: width)
                    .overlay(alignment: .bottomLeading) { badge(rewatch: rewatch, onShow: !movie.episodeIds.isEmpty) }
                    .padding(.bottom, DS.Space.xs)
                Text(movie.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                if rewatch, let halfStars {
                    HStack(spacing: 4) {
                        Text("You rated").font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 1) {
                            ForEach(1...5, id: \.self) { star in
                                let fill = HalfStars.fill(star: star, halfStars: halfStars)
                                Image(systemName: fill >= 1 ? "star.fill" : (fill > 0 ? "star.leadinghalf.filled" : "star"))
                                    .foregroundStyle(fill > 0 ? Color.orange : Color.secondary.opacity(0.5))
                            }
                        }
                        .font(.caption2)
                    }
                }
                if let line {
                    Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(movie, rewatch: rewatch, halfStars: halfStars, line: line))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("foryou-page-\(movie.id)")
    }

    @ViewBuilder
    private func badge(rewatch: Bool, onShow: Bool) -> some View {
        if rewatch || onShow {
            Label(rewatch ? "Rewatch" : "On the show", systemImage: rewatch ? "arrow.counterclockwise" : "mic.fill")
                .font(.caption2.weight(.medium))
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .padding(.horizontal, DS.Space.s).padding(.vertical, DS.Space.xs)
                .background(.black.opacity(0.55), in: Capsule())
                .foregroundStyle(.white)
                .padding(DS.Space.xs)
                .accessibilityHidden(true)
        }
    }

    private func accessibilityLabel(_ movie: Movie, rewatch: Bool, halfStars: Int?, line: String?) -> String {
        var parts = [movie.title, String(movie.year)]
        if rewatch, let halfStars {
            parts.append("You rated \(HalfStars.stars(halfStars).formatted()) stars")
        }
        if let line { parts.append(line) }
        return parts.joined(separator: ", ")
    }
}
