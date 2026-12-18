import XCTest
@testable import MovieRouletteTuesdayTV
import MRTCore
import MRTShared

/// 1.3 enrichment synopsis and tag chips on Apple TV: same bundled data and rules as iOS (#94).
@MainActor
final class TVEnrichmentTests: XCTestCase {
    private func loadBundledCatalog() throws -> MovieCatalog {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "movies", withExtension: "json"))
        return try MovieCatalog.decode(from: Data(contentsOf: url))
    }

    /// enrichment.json is in the Apple TV app bundle (Copy Bundle Resources) and decodes.
    func testEnrichmentJSONIsBundledInTheTVApp() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "enrichment", withExtension: "json"),
                                "enrichment.json must ship in the tvOS app bundle")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let catalog = TVEnrichment.shared
        XCTAssertEqual(catalog.schemaVersion, 1)
        XCTAssertEqual(catalog.enrichment.count, 188)
        XCTAssertEqual(catalog.enrichment.values.filter { $0.confidence == .high }.count, 168)
        XCTAssertEqual(catalog.enrichment.values.filter { $0.confidence == .medium }.count, 13)
        XCTAssertEqual(catalog.enrichment.values.filter { $0.confidence == .low }.count, 7)
        XCTAssertFalse(catalog.enrichment.isEmpty, "the tvOS app loaded the bundled enrichment")
    }

    func testHighAndMediumVisibleLowAndMissingHidden() throws {
        let catalog = TVEnrichment.shared
        let outsiders = try XCTUnwrap(catalog.visibleEntry(forMovieID: "the-outsiders-1983"))
        XCTAssertEqual(outsiders.confidence, .high)
        XCTAssertTrue(outsiders.synopsis.contains("Oklahoma"))
        XCTAssertEqual(catalog.visibleTags(forMovieID: "the-outsiders-1983"),
                       ["coming-of-age", "teen-drama", "class-conflict", "80s-nostalgia", "ensemble-cast"],
                       "chips keep enrichment.json file order")
        XCTAssertEqual(catalog.visibleTags(forMovieID: "the-outsiders-1983").map { EnrichmentCatalog.displayLabel(forTag: $0) },
                       ["Coming of age", "Teen drama", "Class conflict", "'80s nostalgia", "Ensemble cast"])

        let medium = try XCTUnwrap(catalog.enrichment.first { $0.value.confidence == .medium }?.key)
        XCTAssertNotNil(catalog.visibleEntry(forMovieID: medium))
        let visible = catalog.enrichment.keys.filter { catalog.visibleEntry(forMovieID: $0) != nil }.count
        XCTAssertEqual(visible, 181)

        for low in catalog.enrichment.filter({ $0.value.confidence == .low }).map(\.key) {
            XCTAssertNil(catalog.visibleEntry(forMovieID: low), low)
            XCTAssertTrue(catalog.visibleTags(forMovieID: low).isEmpty, low)
        }
        XCTAssertNotNil(catalog.enrichment["deadly-games-1989"])
        XCTAssertNil(catalog.visibleEntry(forMovieID: "deadly-games-1989"))
        XCTAssertNil(catalog.visibleEntry(forMovieID: "no-such-movie"))
        XCTAssertTrue(catalog.visibleTags(forMovieID: "no-such-movie").isEmpty)
    }

    func testTagFilterIsExactCaseInsensitiveAndExcludesLowConfidence() throws {
        let enrichment = TVEnrichment.shared
        let movies = try loadBundledCatalog().movies.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        let exact = enrichment.filterMovies(movies, matchingTag: "80s-nostalgia")
        XCTAssertEqual(exact.map(\.id), enrichment.filterMovies(movies, matchingTag: "  80S-NOSTALGIA ").map(\.id))
        XCTAssertEqual(exact.count, 5)
        XCTAssertTrue(exact.contains { $0.id == "the-outsiders-1983" })
        XCTAssertFalse(exact.contains { $0.id == "dream-a-little-dream-1989" }, "low-confidence movie excluded")
        XCTAssertEqual(exact.map(\.id), exact.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }.map(\.id), "keeps the caller's sort order")

        let cult = enrichment.filterMovies(movies, matchingTag: "cult")
        XCTAssertEqual(cult.count, 3)
        XCTAssertFalse(cult.contains { $0.id == "deadly-games-1989" })

        XCTAssertTrue(enrichment.filterMovies(movies, matchingTag: "nostalgia").isEmpty, "partial tags don't match")
        XCTAssertTrue(enrichment.filterMovies(movies, matchingTag: "not-a-real-tag").isEmpty)
        XCTAssertTrue(enrichment.filterMovies(movies, matchingTag: "   ").isEmpty)
    }

    func testSearchMatchesVisibleTagsAndExcludesLowConfidence() throws {
        let catalog = try loadBundledCatalog()
        for query in ["80s nostalgia", "'80s nostalgia", "coming of age", "coming-of-age"] {
            let hits = CatalogSearch.movies(catalog.movies, matching: query, catalog: catalog,
                                            enrichment: TVEnrichment.shared)
            XCTAssertTrue(hits.contains { $0.movie.id == "the-outsiders-1983" }, query)
        }
        let hits = CatalogSearch.movies(catalog.movies, matching: "80s nostalgia", catalog: catalog,
                                        enrichment: TVEnrichment.shared)
        XCTAssertFalse(hits.contains { $0.movie.id == "dream-a-little-dream-1989" }, "low-confidence tag never matches search")
        XCTAssertEqual(hits.first { $0.movie.id == "the-outsiders-1983" }?.rank, .genreOrCategory)
        let plain = CatalogSearch.movies(catalog.movies, matching: "coming of age", catalog: catalog)
        let withTags = CatalogSearch.movies(catalog.movies, matching: "coming of age", catalog: catalog,
                                            enrichment: TVEnrichment.shared)
        XCTAssertGreaterThanOrEqual(withTags.count, plain.count)
    }

    func testTagChipRouteSetsThePendingTagFilter() {
        AppRouter.shared.pendingTagFilter = nil
        TVTagFilterRoute.open("teen-drama")
        XCTAssertEqual(AppRouter.shared.pendingTagFilter, "teen-drama")
        AppRouter.shared.pendingTagFilter = nil
    }
}
