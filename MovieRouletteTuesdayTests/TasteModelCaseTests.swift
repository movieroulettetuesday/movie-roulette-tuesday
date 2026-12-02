import CryptoKit
import XCTest
@testable import MovieRouletteTuesday

/// Shared taste model v2 gate: every case file in mrt-shared/personalization (copied byte-for-byte into
/// Fixtures/taste-v2 and checked against its SHA256SUMS) must pass, numbers within 1e-6.
final class TasteModelCaseTests: XCTestCase {
    private var dir: URL {
        get throws {
            try XCTUnwrap(Bundle(for: TasteModelCaseTests.self).url(forResource: "taste-v2", withExtension: nil),
                          "Fixtures/taste-v2 is in the test bundle")
        }
    }

    private func runFile(_ file: String, expectedCount: Int) throws {
        let (count, failures) = try TasteCaseRunner.run(file: file, in: dir)
        XCTAssertEqual(count, expectedCount, "\(file) case count")
        for f in failures { XCTFail(f.description) }
    }

    func testFixturesMatchSharedChecksums() throws {
        let d = try dir
        let sums = try String(contentsOf: d.appendingPathComponent("SHA256SUMS"), encoding: .utf8)
        var checked = 0
        for line in sums.split(separator: "\n") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count == 2 else { continue }
            let name = String(parts[1]).replacingOccurrences(of: "*", with: "")
            let url = d.appendingPathComponent((name as NSString).lastPathComponent)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let hex = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(hex, String(parts[0]), name)
            checked += 1
        }
        XCTAssertGreaterThanOrEqual(checked, 11, "fixture + 9 case files + banned phrases are checksummed")
    }

    func testRankingCases() throws { try runFile("ranking-cases.json", expectedCount: 32) }
    func testRelatedCases() throws { try runFile("related-cases.json", expectedCount: 36) }
    func testSpinForMeCases() throws { try runFile("spin-for-me-cases.json", expectedCount: 21) }
    func testEpisodeCases() throws { try runFile("episode-cases.json", expectedCount: 5) }
    func testRowsAndReminderCases() throws { try runFile("rows-cases.json", expectedCount: 17) }
    func testResetCases() throws { try runFile("reset-cases.json", expectedCount: 2) }
    func testLetterboxdCases() throws { try runFile("letterboxd-cases.json", expectedCount: 2) }
    func testOffersCases() throws { try runFile("offers-cases.json", expectedCount: 9) }
    func testWhyLineCases() throws { try runFile("why-line-cases.json", expectedCount: 16) }

    func testFNV1aTieBreakIsUnsigned64() {
        XCTAssertEqual(TasteModel.fnv1a(""), 0xcbf29ce484222325)
        XCTAssertEqual(TasteModel.fnv1a("a"), 0xaf63dc4c8601ec8c)
    }

    func testBundledCatalogDecodesForTheTasteModel() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "movies", withExtension: "json"))
        let catalog = try TasteCatalog.fromCatalogJSON(Data(contentsOf: url))
        XCTAssertFalse(catalog.episodeOrder.isEmpty, "episode order is derived from the catalog")
        XCTAssertEqual(catalog.movies.count, try MovieCatalog.decode(from: Data(contentsOf: url)).movies.count)
        let ranked = TasteModel.rank(catalog, TasteState(), nowDay: 0)
        XCTAssertEqual(ranked.count, 10, "cold start still fills the For you shelf")
    }

    func testShowPriorEpisodeOrderComesFromTheCatalogNewestFirst() {
        let a = TasteMovie(id: "a", title: "A", year: 1980, genre: "Drama", episodeIds: ["Buzzsprout-100"])
        let b = TasteMovie(id: "b", title: "B", year: 1981, genre: "Drama", episodeIds: ["Buzzsprout-300"])
        let c = TasteMovie(id: "c", title: "C", year: 1982, genre: "Drama", episodeIds: ["Buzzsprout-200", "Buzzsprout-300"])
        XCTAssertEqual(TasteCatalog.catalogEpisodeOrder([a, b, c]), ["Buzzsprout-300", "Buzzsprout-200", "Buzzsprout-100"])
        var s1 = a; s1.season = 4; s1.episode = 2
        var s2 = b; s2.season = 3; s2.episode = 40
        XCTAssertEqual(TasteCatalog.catalogEpisodeOrder([s2, s1]), ["Buzzsprout-100", "Buzzsprout-300"], "season, then episode, descending")
    }
}
