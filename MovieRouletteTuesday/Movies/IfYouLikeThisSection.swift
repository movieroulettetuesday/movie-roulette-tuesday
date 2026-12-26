import SwiftUI
import MRTCore

/// 1.2 parity: "If You Like This" on movie and episode pages (approved
/// mockups iphone-if-you-like / ipad-if-you-like). Up to 6 catalog movies
/// from the shared related rule; shown with 1 or more, hidden when there are
/// none. Tapping a tile opens that movie's page in the same stack.
///
/// 1.3: films the hosts haven't covered (movies.json `offCatalog`) mix in by
/// relatedness (treatment A, approved Dec 10): a "Not on the show yet" strip on
/// the poster, a "Suggest it" button under the year that opens Suggest a Movie
/// with "Title (Year)" filled in, and a tap on the tile opens a small card with
/// the same button. Catalog tiles are unchanged.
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
    @State private var card: OffCatalogMovie?
    @State private var suggesting: OffCatalogMovie?
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    @ScaledMetric(relativeTo: .body) private var tileWidth: CGFloat = 104

    /// Matches the page's horizontal padding so the row runs edge to edge.
    private let bleed: CGFloat = 20

    var body: some View {
        let found = catalog.map {
            taste.related(to: movieId, catalog: $0, ratings: personal.ratings, services: MyServices(serialized: myServicesRaw))
        } ?? []
        let items = found.filter {
            if case .catalog(let id) = $0 { return catalog?.movie(withId: id) != nil }
            return true
        }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(IfYouLikeThis.title)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(IfYouLikeThis.subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, DS.Space.xs)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: DS.Space.m) {
                        ForEach(items, id: \.self) { item in
                            switch item {
                            case .catalog(let id):
                                if let movie = catalog?.movie(withId: id) { tile(movie) }
                            case .offCatalog(let film):
                                offCatalogTile(film)
                            }
                        }
                    }
                    .padding(.horizontal, bleed)
                    .padding(.vertical, DS.Space.xs)
                }
                .padding(.horizontal, -bleed)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("if-you-like-this")
            .sheet(item: $card) { film in
                OffCatalogCard(film: film, colorHex: fallbackHex, categories: catalog?.categories ?? [])
            }
            .sheet(item: $suggesting) { film in
                SuggestMovieSheet(categories: catalog?.categories ?? [], initialTitle: film.suggestionTitle)
                    .presentationDetents([.fraction(0.62), .large])
                    .dsResizableSheet()
            }
        }
    }

    /// Off-catalog posters have no category; the fallback tile uses this page's movie's category colour.
    private var fallbackHex: String {
        catalog?.movie(withId: movieId).map { ForYouShelf.colorHex($0, catalog: catalog) } ?? "#26343A"
    }

    private func offCatalogTile(_ film: OffCatalogMovie) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Button { card = film } label: {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    OffCatalogPosterView(film: film, colorHex: fallbackHex, width: tileWidth, showsStrip: true)
                        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                        .padding(.bottom, DS.Space.xs)
                    Text(film.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2, reservesSpace: false)
                        .multilineTextAlignment(.leading)
                    Text(verbatim: String(film.year))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(width: tileWidth, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(film.title), \(String(film.year)), \(OffCatalogMovie.notOnShowYet)")
            .accessibilityHint("Opens details")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("offcat-tile-\(film.tmdbId)")

            Button { suggesting = film } label: {
                Label(OffCatalogMovie.suggestIt, systemImage: "envelope")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, DS.Space.s)
                    .padding(.vertical, DS.Space.xs)
                    .dsChipTapTarget()
                    .foregroundStyle(DS.onPrimaryContainer)
                    .background(DS.primaryContainer, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Suggest \(film.suggestionTitle)")
            .accessibilityIdentifier("offcat-suggest-\(film.tmdbId)")
        }
        .frame(width: tileWidth, alignment: .leading)
    }

    private func tile(_ movie: Movie) -> some View {
        tileLink(movie) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                MoviePoster(movie: movie, colorHex: ForYouShelf.colorHex(movie, catalog: catalog), width: tileWidth)
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                    .padding(.bottom, DS.Space.xs)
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

/// Poster for a film not on the show yet: the real TMDB poster when the data has
/// one, otherwise the fallback tile (category colour plus initial), with the dark
/// "Not on the show yet" strip along the bottom edge when `showsStrip`.
struct OffCatalogPosterView: View {
    let film: OffCatalogMovie
    let colorHex: String
    var width: CGFloat
    var showsStrip = false

    var body: some View {
        let height = width / CGFloat(DesignSpec.posterAspect)
        let fallback = PosterFallbackTile(title: film.title, colorHex: colorHex, width: width)
        Group {
            switch film.poster {
            case .remote(let url):
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                            .frame(width: width, height: height)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous))
                    } else {
                        fallback
                    }
                }
            case .fallback:
                fallback
            }
        }
        .frame(width: width, height: height)
        .overlay(alignment: .bottom) {
            if showsStrip {
                Text(OffCatalogMovie.notOnShowYet)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Space.xs)
                    .background(.black.opacity(0.72))
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: DS.Radius.medium, bottomTrailingRadius: DS.Radius.medium, style: .continuous))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The small card behind an off-catalog tile (treatment B's card): poster, title,
/// year, the chip, one line of explanation and "Suggest it".
struct OffCatalogCard: View {
    let film: OffCatalogMovie
    let colorHex: String
    let categories: [RouletteCategory]
    @Environment(\.dismiss) private var dismiss
    @State private var suggesting = false

    var body: some View {
        Group {
            if suggesting {
                SuggestMovieSheet(categories: categories, initialTitle: film.suggestionTitle, onSent: { dismiss() })
                    .presentationDetents([.fraction(0.62), .large])
                    .dsResizableSheet()
            } else {
                cardBody
            }
        }
        .presentationDetents(suggesting ? [.fraction(0.62), .large] : [.medium])
        .presentationDragIndicator(.visible)
    }

    private var cardBody: some View {
        VStack(spacing: DS.Space.m) {
            OffCatalogPosterView(film: film, colorHex: colorHex, width: 120)
                .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                .padding(.top, DS.Space.xl)
            Text(film.title)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: String(film.year))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(OffCatalogMovie.notOnShowYet)
                .font(.caption.weight(.semibold))
                .foregroundStyle(DS.primary)
                .padding(.horizontal, DS.Space.s)
                .padding(.vertical, DS.Space.xs)
                .overlay(Capsule().stroke(DS.primary, lineWidth: 1))
                .accessibilityIdentifier("offcat-card-chip")
            Text(OffCatalogMovie.cardLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button { suggesting = true } label: {
                Label(OffCatalogMovie.suggestIt, systemImage: "envelope")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .foregroundStyle(DS.onPrimary)
                    .background(DS.primaryStrong, in: RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Suggest \(film.suggestionTitle)")
            .accessibilityIdentifier("offcat-card-suggest")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Space.l)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .padding(DS.Space.s)
                    .dsMinimumTapTarget()
                    .lgCircleChrome()
            }
            .buttonStyle(.plain)
            .padding(DS.Space.m)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("offcat-card-close")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("offcat-card")
    }
}
