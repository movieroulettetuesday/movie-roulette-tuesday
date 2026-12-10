import SwiftUI
import MRTCore
import MRTShared

/// 1.2 parity: "If You Like This" on movie and episode pages (approved
/// mockups iphone-if-you-like / ipad-if-you-like). Up to 6 catalog movies
/// from the shared related rule; shown with 1 or more, hidden when there are
/// none. Tapping a tile opens that movie's page in the same stack.
struct IfYouLikeThisSection: View {
    let movieId: String
    let catalog: MovieCatalog?
    var episodesByGUID: [String: PodcastEpisode] = [:]
    var showArtworkURL: URL? = nil
    /// Context for the pushed movie page (episode rows link only where the
    /// host stack can show `MoviesRoute.episode`).
    var context: MoviePageContext = .episodeDetail

    @Environment(PersonalRatingsStore.self) private var personal
    @State private var taste = TasteStore.shared
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    @ScaledMetric(relativeTo: .body) private var tileWidth: CGFloat = 104

    /// Matches the page's horizontal padding so the row runs edge to edge.
    private let bleed: CGFloat = 20

    var body: some View {
        let ids = catalog.map {
            taste.related(to: movieId, catalog: $0, ratings: personal.ratings, services: MyServices(serialized: myServicesRaw))
        } ?? []
        let movies = ids.compactMap { catalog?.movie(withId: $0) }
        if !movies.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(IfYouLikeThis.title)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(IfYouLikeThis.subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: DS.Space.m) {
                        ForEach(movies) { tile($0) }
                    }
                    .padding(.horizontal, bleed)
                    .padding(.vertical, 2)
                }
                .padding(.horizontal, -bleed)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("if-you-like-this")
        }
    }

    private func tile(_ movie: Movie) -> some View {
        tileLink(movie) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                MoviePoster(movie: movie, colorHex: ForYouShelf.colorHex(movie, catalog: catalog), width: tileWidth)
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                    .padding(.bottom, 2)
                Text(movie.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2, reservesSpace: false)
                    .multilineTextAlignment(.leading)
                Text(verbatim: String(movie.year))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: tileWidth, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(movie.title), \(String(movie.year))")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("related-\(movie.id)")
    }

    /// Route stacks (Movies tab, reveal sheet, Spin History) get a value link so
    /// the pushed page is in the stack's path; the Episodes tab keeps a plain push.
    @ViewBuilder
    private func tileLink<Label: View>(_ movie: Movie, @ViewBuilder label: () -> Label) -> some View {
        if context.pushesRelatedMoviesByRoute {
            NavigationLink(value: MoviesRoute.movie(movie.id), label: label)
        } else {
            NavigationLink {
                MoviePageView(movie: movie, catalog: catalog, episodesByGUID: episodesByGUID,
                              showArtworkURL: showArtworkURL, context: context)
            } label: {
                label()
            }
        }
    }
}
