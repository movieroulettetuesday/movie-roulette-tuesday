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
