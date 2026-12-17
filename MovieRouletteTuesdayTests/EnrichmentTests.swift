import XCTest
import MRTCore
@testable import MovieRouletteTuesday

final class EnrichmentTests: XCTestCase {
    private func loadBundledCatalog() throws -> MovieCatalog {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "movies", withExtension: "json"))
        return try JSONDecoder().decode(MovieCatalog.self, from: Data(contentsOf: url))
    }

    func testDecodeBundledEnrichmentJSON() throws {
        let catalog = AppEnrichment.load(from: .main)
        XCTAssertEqual(catalog.schemaVersion, 1)
        XCTAssertEqual(catalog.count, 188)
        XCTAssertEqual(catalog.enrichment.count, 188)

        let highCount = catalog.enrichment.values.filter { $0.confidence == .high }.count
        let mediumCount = catalog.enrichment.values.filter { $0.confidence == .medium }.count
        let lowCount = catalog.enrichment.values.filter { $0.confidence == .low }.count
        XCTAssertEqual(highCount, 168)
        XCTAssertEqual(mediumCount, 13)
        XCTAssertEqual(lowCount, 7)

        let outsiders = try XCTUnwrap(catalog.visibleEntry(forMovieID: "the-outsiders-1983"))
        XCTAssertEqual(outsiders.confidence, .high)
        XCTAssertTrue(outsiders.synopsis.contains("Oklahoma"))
        XCTAssertEqual(
            catalog.visibleTags(forMovieID: "the-outsiders-1983"),
            ["coming-of-age", "teen-drama", "class-conflict", "80s-nostalgia", "ensemble-cast"],
            "Preserves enrichment.json file order"
        )
    }

    func testVisibilityHidesLowConfidenceAndMissingEntries() {
        let catalog = AppEnrichment.load(from: .main)

        // High and medium entries are visible
        XCTAssertNotNil(catalog.visibleEntry(forMovieID: "the-outsiders-1983"))
        let mediumID = catalog.enrichment.first { $0.value.confidence == .medium }?.key
        XCTAssertNotNil(mediumID.flatMap { catalog.visibleEntry(forMovieID: $0) })

        // Low-confidence entries are hidden
        XCTAssertNotNil(catalog.enrichment["deadly-games-1989"])
        XCTAssertNil(catalog.visibleEntry(forMovieID: "deadly-games-1989"))
        XCTAssertTrue(catalog.visibleTags(forMovieID: "deadly-games-1989").isEmpty)

        XCTAssertNotNil(catalog.enrichment["dream-a-little-dream-1989"])
        XCTAssertNil(catalog.visibleEntry(forMovieID: "dream-a-little-dream-1989"))

        // Missing entries are hidden (every current catalog movie has an entry,
        // so an id absent from enrichment.json stands in for a missing one).
        XCTAssertNil(catalog.enrichment["no-such-movie"])
        XCTAssertNil(catalog.visibleEntry(forMovieID: "no-such-movie"))
        XCTAssertTrue(catalog.visibleTags(forMovieID: "no-such-movie").isEmpty)
        // The Gate gained a high-confidence entry on main (be0af3a), so it is visible.
        XCTAssertEqual(catalog.visibleEntry(forMovieID: "the-gate-1987")?.confidence, .high)
    }

    func testTagFilteringExactCaseInsensitiveAndExcludesLowConfidence() throws {
        let enrichment = AppEnrichment.load(from: .main)
        let moviesCatalog = try loadBundledCatalog()
        let sortedByTitle = moviesCatalog.movies.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        // Exact case-insensitive match with surrounding whitespace
        let exact = enrichment.filterMovies(sortedByTitle, matchingTag: "80s-nostalgia")
        let mixedCase = enrichment.filterMovies(sortedByTitle, matchingTag: "  80S-NOSTALGIA ")
        XCTAssertEqual(exact.map(\.id), mixedCase.map(\.id))
        XCTAssertEqual(exact.count, 5)
        XCTAssertTrue(exact.contains { $0.id == "the-outsiders-1983" })
        // Low-confidence movie with 80s-nostalgia must be excluded
        XCTAssertFalse(exact.contains { $0.id == "dream-a-little-dream-1989" })

        // Preserves caller's deterministic sort order
        let expectedOrder = exact.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }.map(\.id)
        XCTAssertEqual(exact.map(\.id), expectedOrder)

        // Low-confidence movie with "cult" tag must be excluded
        let cult = enrichment.filterMovies(sortedByTitle, matchingTag: "cult")
        XCTAssertEqual(cult.count, 3)
        XCTAssertFalse(cult.contains { $0.id == "deadly-games-1989" })

        // Partial tag does NOT match exact tag filter
        XCTAssertTrue(enrichment.filterMovies(sortedByTitle, matchingTag: "nostalgia").isEmpty)

        // Unknown / empty / whitespace tags return empty cleanly
        XCTAssertTrue(enrichment.filterMovies(sortedByTitle, matchingTag: "not-a-real-tag").isEmpty)
        XCTAssertTrue(enrichment.filterMovies(sortedByTitle, matchingTag: "").isEmpty)
        XCTAssertTrue(enrichment.filterMovies(sortedByTitle, matchingTag: "   ").isEmpty)
    }

    func testDisplayLabelFormatting() {
        XCTAssertEqual(EnrichmentCatalog.displayLabel(forTag: "coming-of-age"), "Coming of age")
        XCTAssertEqual(EnrichmentCatalog.displayLabel(forTag: "teen-drama"), "Teen drama")
        XCTAssertEqual(EnrichmentCatalog.displayLabel(forTag: "80s-nostalgia"), "'80s nostalgia")
        XCTAssertEqual(EnrichmentCatalog.displayLabel(forTag: "70s"), "'70s")
        XCTAssertEqual(EnrichmentCatalog.displayLabel(forTag: "90s/2000s"), "'90s/2000s")
        XCTAssertEqual(EnrichmentCatalog.displayLabel(forTag: "1970s"), "1970s")
        XCTAssertEqual(EnrichmentCatalog.displayLabel(forTag: "sci-fi-horror"), "Sci-fi horror")
        XCTAssertEqual(EnrichmentCatalog.displayLabel(forTag: "  "), "")
    }

    func testCatalogSearchMatchesVisibleTagsAndExcludesLowConfidence() throws {
        let enrichment = AppEnrichment.load(from: .main)
        let moviesCatalog = try loadBundledCatalog()

        let hits = CatalogSearch.movies(
            moviesCatalog.movies,
            matching: "80s nostalgia",
            catalog: moviesCatalog,
            enrichment: enrichment
        )
        let hitIDs = Set(hits.map(\.movie.id))
        XCTAssertTrue(hitIDs.contains("the-outsiders-1983"))
        XCTAssertFalse(hitIDs.contains("dream-a-little-dream-1989"), "low-confidence tag must not match search")
        if let outsidersHit = hits.first(where: { $0.movie.id == "the-outsiders-1983" }) {
            XCTAssertEqual(outsidersHit.rank, .genreOrCategory)
        }
    }
}
