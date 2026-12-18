import XCTest
@testable import MovieRouletteTuesdayTV
import MRTCore

/// 1.2 parity on Apple TV: the For You page and If You Like This use the same shared rules as
/// iPhone and Android. Letterboxd import is iPhone and iPad only.
@MainActor
final class TVParityTests: XCTestCase {
    private let movies = [
        Movie(id: "a", title: "Alpha", year: 1980, genre: "Horror", categories: ["h"]),
        Movie(id: "b", title: "Beta", year: 1981, genre: "Horror", categories: ["h"]),
        Movie(id: "c", title: "Gamma", year: 2020, genre: "Comedy", categories: ["c"]),
    ]

    func testRewatchFavoritesOnTV() {
        var ratings = PersonalRatings()
        ratings.setHalfStars(9, for: "a")
        ratings.setHalfStars(5, for: "b")
        let catalog = MovieCatalog(categories: [], movies: movies)
        let st = TasteInputs.state(local: TasteLocalState(), ratings: ratings, recentSpins: [], serviceNames: [], now: Date())
        let page = ForYouPage.build(TasteInputs.catalog(catalog), st, ratings: ratings, nowDay: 20_000)
        XCTAssertEqual(page.rewatch.map(\.movieId), ["a"])
        XCTAssertFalse(page.newToMe.contains { $0.movieId == "a" || $0.movieId == "b" })
    }

    func testIfYouLikeThisShowsWithOneMatch() {
        let store = TasteStore(defaults: nil)
        let ids = store.related(to: "a", catalog: MovieCatalog(categories: [], movies: Array(movies.prefix(2))),
                                ratings: PersonalRatings(), services: MyServices())
        XCTAssertEqual(ids, [.catalog("b")])
        XCTAssertLessThanOrEqual(store.related(to: "a", catalog: MovieCatalog(categories: [], movies: movies),
                                               ratings: PersonalRatings(), services: MyServices()).count, 6)
    }

    func testForYouPageRouteIsDistinct() {
        XCTAssertNotEqual(TVRootView.Page.forYou(rewatch: false), TVRootView.Page.forYou(rewatch: true))
        XCTAssertNotEqual(TVRootView.Page.forYou(rewatch: false), TVRootView.Page.settings)
    }
}

/// 1.3 off-catalog "If You Like This" on Apple TV: the same data model, mixed order and fallback
/// colour rule as iOS (#88); strip only, Select does nothing.
@MainActor
final class TVOffCatalogTests: XCTestCase {
    private func movie(_ id: String, _ title: String, _ year: Int, _ genre: String = "Horror", _ cats: [String] = ["h"]) -> Movie {
        Movie(id: id, title: title, year: year, genre: genre, categories: cats)
    }

    /// Spec section 7 worked example: anchor Horror 2001.
    private var fixture: MovieCatalog {
        var a = movie("a", "Anchor", 2001)
        a.related = [MovieRelatedRef(tmdbId: 111), MovieRelatedRef(tmdbId: 222), MovieRelatedRef(tmdbId: 999)]
        return MovieCatalog(
            categories: [RouletteCategory(id: "h", name: "Horror", colorHex: "#7A1F1F")],
            movies: [a, movie("b", "Bee", 2004), movie("c", "Sea", 1995), movie("e", "Eee", 1985, "Comedy", ["c"])],
            offCatalog: [
                "tmdb:111": OffCatalogMovie(tmdbId: 111, title: "Midsommar", year: 2005, genre: "Horror", posterPath: "/mid.jpg"),
                "tmdb:222": OffCatalogMovie(tmdbId: 222, title: "Old Laughs", year: 1985, genre: "Comedy"),
            ])
    }

    private func items(_ catalog: MovieCatalog, _ id: String) -> [IfYouLikeThis.Item] {
        var local = TasteLocalState()
        local.personalize = false   // plain relatedness, no taste term
        let st = TasteInputs.state(local: local, ratings: PersonalRatings(), recentSpins: [], serviceNames: [], now: Date())
        return TVIfYouLikeThisRow.visibleItems(IfYouLikeThis.items(TasteInputs.catalog(catalog), st, movieId: id, nowDay: 20_000),
                                               catalog: catalog)
    }

    func testOffCatalogMapDecodesTolerantlyOnTV() throws {
        let json = """
        {"categories": [], "movies": [], "offCatalog": {
          "_note": "ignored",
          "tmdb:530385": {"tmdbId": 530385, "title": "Midsommar", "year": 2019, "genre": "Horror", "posterPath": "/abc.jpg"},
          "tmdb:1": {"tmdbId": 1, "title": "No Genre", "year": 2000},
          "tmdb:2": {"tmdbId": 3, "title": "Key Mismatch", "year": 2000, "genre": "Drama"},
          "tmdb:310131": {"tmdbId": 310131, "title": "The Witch", "year": 2015, "genre": "Horror"}}}
        """
        let c = try MovieCatalog.decode(from: Data(json.utf8))
        XCTAssertEqual(Set(c.offCatalog.keys), ["tmdb:530385", "tmdb:310131"])
        XCTAssertEqual(c.offCatalog["tmdb:310131"]?.posterPath, nil)
        let none = try MovieCatalog.decode(from: Data(#"{"categories": [], "movies": []}"#.utf8))
        XCTAssertTrue(none.offCatalog.isEmpty)
    }

    /// The bundled movies.json carries the off-catalog films (PR #101): every `tmdbId` related ref
    /// resolves to an `offCatalog` entry, and rows mix in off-catalog tiles that resolve the same way.
    func testLiveCatalogHasOffCatalogTiles() async throws {
        let live = try await BundleCatalogSource(resourceName: "movies").loadCatalog()
        XCTAssertEqual(live.movies.count, 188)
        XCTAssertEqual(live.offCatalog.count, 450)
        XCTAssertFalse(live.offCatalog.isEmpty)

        var refs = 0
        for m in live.movies {
            for ref in m.related ?? [] {
                guard let tid = ref.tmdbId else { continue }
                refs += 1
                XCTAssertNotNil(live.offCatalog["tmdb:\(tid)"], "\(m.id): broken off-catalog ref tmdb:\(tid)")
            }
        }
        XCTAssertEqual(refs, 555)

        var rowsWithOffCatalog = 0
        for m in live.movies {
            let row = items(live, m.id)
            XCTAssertLessThanOrEqual(row.count, 6, m.id)
            var sawOffCatalog = false
            for item in row {
                switch item {
                case .offCatalog(let film):
                    sawOffCatalog = true
                    XCTAssertEqual(live.offCatalog[film.id], film, "\(m.id): off-catalog tile \(film.id) does not resolve")
                    XCTAssertFalse(film.title.isEmpty, film.id)
                case .catalog(let id):
                    XCTAssertNotNil(live.movie(withId: id), "\(m.id): catalog tile \(id) does not resolve")
                }
            }
            if sawOffCatalog { rowsWithOffCatalog += 1 }
        }
        XCTAssertGreaterThan(rowsWithOffCatalog, 0)

        let her = items(live, "hereditary-2018")
        XCTAssertFalse(her.isEmpty)
        XCTAssertLessThanOrEqual(her.count, 6)
    }

    func testOffCatalogFilmsMixByRelatednessOnTV() {
        let row = items(fixture, "a")
        XCTAssertEqual(row.count, 4)
        guard row.count == 4 else { return }
        XCTAssertEqual(row[0], .offCatalog(fixture.offCatalog["tmdb:111"]!))
        XCTAssertEqual(row[1], .catalog("b"))
        XCTAssertEqual(row[2], .catalog("c"))
        XCTAssertEqual(row[3], .offCatalog(fixture.offCatalog["tmdb:222"]!))
        // a ref with no offCatalog entry (tmdb:999) is skipped
        XCTAssertFalse(row.contains(.offCatalog(OffCatalogMovie(tmdbId: 999, title: "", year: 0, genre: ""))))
    }

    func testRowWithoutOffCatalogDataIsUnchangedAndCappedAtSix() {
        var plain = fixture
        plain.offCatalog = [:]
        let row = items(plain, "a")
        XCTAssertFalse(row.isEmpty)
        XCTAssertTrue(row.allSatisfy { if case .catalog = $0 { return true }; return false })
        var many = fixture
        for i in 300..<310 { many.offCatalog["tmdb:\(i)"] = OffCatalogMovie(tmdbId: i, title: "F\(i)", year: 2002, genre: "Horror") }
        many.movies[0].related = (300..<310).map { MovieRelatedRef(tmdbId: $0) }
        XCTAssertEqual(items(many, "a").count, 6)
        XCTAssertEqual(TVIfYouLikeThisRow.visibleItems([.catalog("missing"), .catalog("b")], catalog: fixture), [.catalog("b")])
    }

    func testFallbackColourIsTheOpenMoviesFirstCategoryColour() {
        XCTAssertEqual(TVIfYouLikeThisRow.offCatalogFallbackHex(anchorId: "a", catalog: fixture),
                       TVForYouShelf.colorHex(fixture.movie(withId: "a")!, catalog: fixture))
        XCTAssertEqual(TVIfYouLikeThisRow.offCatalogFallbackHex(anchorId: "nope", catalog: fixture), "#26343A")
        XCTAssertEqual(TVIfYouLikeThisRow.offCatalogFallbackHex(anchorId: "a", catalog: nil), "#26343A")
    }

    func testPosterChoiceAndTileLabel() {
        func film(_ path: String?) -> OffCatalogMovie { OffCatalogMovie(tmdbId: 1, title: "T", year: 2000, genre: "Drama", posterPath: path) }
        XCTAssertEqual(film("/abc.jpg").poster, .remote(URL(string: "https://image.tmdb.org/t/p/w342/abc.jpg")!))
        XCTAssertEqual(film(nil).poster, .fallback)
        XCTAssertEqual(film("").poster, .fallback)
        XCTAssertEqual(TVIfYouLikeThisRow.offCatalogLabel(OffCatalogMovie(tmdbId: 530385, title: "Midsommar", year: 2019, genre: "Horror")),
                       "Midsommar, 2019, Not on the show yet")
    }
}
