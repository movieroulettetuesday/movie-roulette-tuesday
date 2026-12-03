import XCTest
@testable import MRTCore
import MRTShared

/// 1.2 catalog update: posterPath, related and offerLinks are additive and tolerant.
final class CatalogUpdate12Tests: XCTestCase {
    func testDecodesNewFieldsAndToleratesBadValues() throws {
        let json = """
        {"categories": [], "movies": [
          {"id": "a", "title": "A", "year": 1, "genre": "g", "posterPath": "/p.jpg", "related": [{"movieId": "b"}, {"tmdbId": 7}]},
          {"id": "b", "title": "B", "year": 1, "genre": "g", "posterPath": 5, "related": "nope"}
        ], "offerLinks": {"_note": "x", "netflix": "https://www.netflix.com/signup", "bad": "http://x"}}
        """
        let c = try JSONDecoder().decode(MovieCatalog.self, from: Data(json.utf8))
        XCTAssertEqual(c.movies[0].posterImageURL?.absoluteString, "https://image.tmdb.org/t/p/w342/p.jpg")
        XCTAssertEqual(c.movies[0].related, [MovieRelatedRef(movieId: "b"), MovieRelatedRef(tmdbId: 7)])
        XCTAssertNil(c.movies[1].posterPath)
        XCTAssertNil(c.movies[1].related)
        XCTAssertEqual(c.offerLinks, ["netflix": "https://www.netflix.com/signup"])
        let tc = TasteInputs.catalog(c)
        XCTAssertEqual(tc.movies[0].related.first?.movieId, "b")
    }

    func testCatalogWithoutNewFieldsStillWorks() throws {
        let json = #"{"categories": [], "movies": [{"id": "a", "title": "A", "year": 1, "genre": "g"}]}"#
        let c = try JSONDecoder().decode(MovieCatalog.self, from: Data(json.utf8))
        XCTAssertNil(c.movies[0].posterImageURL)
        XCTAssertTrue(c.offerLinks.isEmpty)
        let out = try JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as? [String: Any]
        XCTAssertNil(out?["offerLinks"], "an empty map is not written")
    }

    func testBundledCatalogCarriesTheUpdate() throws {
        let bundle = Bundle(for: CatalogUpdate12Tests.self)
        let url = try XCTUnwrap(Bundle.main.url(forResource: "movies", withExtension: "json")
            ?? bundle.url(forResource: "movies", withExtension: "json"))
        let c = try JSONDecoder().decode(MovieCatalog.self, from: Data(contentsOf: url))
        XCTAssertGreaterThanOrEqual(c.movies.filter { $0.posterPath != nil }.count, 180)
        XCTAssertGreaterThan(c.movies.filter { !($0.related ?? []).isEmpty }.count, 40)
        XCTAssertGreaterThanOrEqual(c.offerLinks.count, 15)
        XCTAssertTrue(c.offerLinks.values.allSatisfy { $0.hasPrefix("https://") && !$0.contains("utm_") && !$0.contains("?") })
        let ids = Set(c.movies.map(\.id))
        for m in c.movies { for r in m.related ?? [] { XCTAssertTrue(r.movieId.map(ids.contains) ?? true, "\(m.id) → unknown \(r.movieId ?? "")") } }
    }
}
