import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore
import MRTShared

/// Code audit item 6: the bundled movies.json is minified at build time; the readable copy stays in git.
final class BundledCatalogMinifyTests: XCTestCase {
    func testBundledCatalogIsCompactAndStillDecodes() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "movies", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(text.contains("\n"), "no line breaks in the bundled copy")
        XCTAssertFalse(text.contains("\": "), "no space after keys in the bundled copy")
        let catalog = try CatalogValidator.decodeValidated(data)
        XCTAssertGreaterThanOrEqual(catalog.movies.count, 186, "the minified catalog decodes and validates")
    }
}
