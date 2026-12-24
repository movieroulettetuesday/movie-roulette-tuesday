import XCTest
import MRTCore
@testable import MovieRouletteTuesday

/// 1.3 Dinners episode UI: bundled `dinners.json`, matching, visibility, rows and formatting.
@MainActor
final class DinnersTests: XCTestCase {
    private func bundledData() throws -> Data {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "dinners", withExtension: "json"),
                                "dinners.json must be in the app bundle")
        return try Data(contentsOf: url)
    }

    private func bundledCatalog() throws -> DinnerCatalog {
        try DinnerCatalog.decode(bundledData())
    }

    private struct RawRecord: Decodable {
        let episode_id: String
        let season: Int
        let episode: Int
        let status: String
        let mains: [String]?
        let sides: [String]?
        let dessert: [String]?
    }

    func testBundledDinnersJSONParsesAllRecords() throws {
        let catalog = try bundledCatalog()
        XCTAssertGreaterThanOrEqual(catalog.records.count, 193)
        XCTAssertEqual(AppDinners.shared.records.count, catalog.records.count, "AppDinners loads the bundled file")

        let raw = try JSONDecoder().decode([RawRecord].self, from: bundledData())
        XCTAssertEqual(Set(raw.map(\.episode_id)).count, raw.count, "episode ids are unique")
        for r in raw {
            XCTAssertEqual(r.episode_id, DinnerCatalog.episodeKey(season: r.season, episode: r.episode))
        }
        XCTAssertEqual(Set(raw.map(\.status)), ["found", "not_found"])
        XCTAssertGreaterThanOrEqual(raw.filter { $0.status == "found" }.count, 189)
        XCTAssertEqual(raw.filter { $0.status == "not_found" }.count, 4)
    }

    func testVisibilityCountsVisibleNotFoundAndEmptyHidden() throws {
        let catalog = try bundledCatalog()
        var visible = 0, notFound = 0, emptyFound = 0
        var notFoundIDs: [String] = [], emptyIDs: [String] = []
        for record in catalog.records {
            let dinner = catalog.visibleDinner(season: record.season, episode: record.episode)
            if dinner != nil {
                visible += 1
            } else if record.status == "not_found" {
                notFound += 1
                notFoundIDs.append(record.episodeID)
            } else {
                emptyFound += 1
                emptyIDs.append(record.episodeID)
            }
        }
        XCTAssertGreaterThanOrEqual(visible, 182)
        XCTAssertEqual(notFound, 4)
        XCTAssertEqual(emptyFound, 7)
        XCTAssertEqual(visible + notFound + emptyFound, catalog.records.count)
        XCTAssertEqual(notFoundIDs, ["S01E01", "S01E51", "S02E49", "S03E45"])
        XCTAssertEqual(emptyIDs, ["S01E02", "S01E22", "S01E37", "S01E38", "S02E12", "S02E48", "S03E03"])
    }

    func testMatchingBySeasonAndEpisode() throws {
        let catalog = try bundledCatalog()
        XCTAssertEqual(DinnerCatalog.episodeKey(season: 4, episode: 34), "S04E34")
        XCTAssertEqual(DinnerCatalog.episodeKey(season: 1, episode: 1), "S01E01")

        let outsiders = try XCTUnwrap(catalog.record(season: 4, episode: 34))
        XCTAssertEqual(outsiders.episodeID, "S04E34")
        XCTAssertEqual(outsiders.title, "The Outsiders")

        // Every record is found by its own season/episode, and swapping them misses or hits another record.
        for record in catalog.records {
            XCTAssertEqual(catalog.record(season: record.season, episode: record.episode)?.episodeID, record.episodeID)
        }
        XCTAssertNil(catalog.record(season: nil, episode: 34))
        XCTAssertNil(catalog.record(season: 4, episode: nil))
        XCTAssertNil(catalog.record(season: 9, episode: 1), "unknown episode has no record")
        XCTAssertNil(catalog.visibleDinner(season: 9, episode: 1))
        XCTAssertNil(catalog.visibleDinner(season: nil, episode: nil))
    }

    func testOutsidersShowsMainAndSidesWithoutDessert() throws {
        let dinner = try XCTUnwrap(try bundledCatalog().visibleDinner(season: 4, episode: 34))
        XCTAssertEqual(dinner.rows.map(\.kind), [.main, .sides])
        XCTAssertEqual(dinner.rows.map(\.label), ["Main", "Sides"])
        XCTAssertEqual(dinner.rows[0].text, "Pasta and meat sauce")
        XCTAssertEqual(dinner.rows[1].text, "Salad and garlic bread · Pumpkin muffins with a caramel drizzle")
    }

    func testEpisodeWithAllThreeRowsKeepsOrder() throws {
        // S1E13 The Grave: Roast / Garlic bread / Ice cream
        let dinner = try XCTUnwrap(try bundledCatalog().visibleDinner(season: 1, episode: 13))
        XCTAssertEqual(dinner.rows.map(\.label), ["Main", "Sides", "Dessert"])
        XCTAssertEqual(dinner.rows.map(\.text), ["Roast", "Garlic bread", "Ice cream"])
    }

    func testMainOnlyEpisodeOmitsSidesAndDessert() throws {
        // S1E08 The Banshees of Inisherin: Pasta only
        let dinner = try XCTUnwrap(try bundledCatalog().visibleDinner(season: 1, episode: 8))
        XCTAssertEqual(dinner.rows.map(\.kind), [.main])
        XCTAssertEqual(dinner.rows[0].text, "Pasta")
    }

    func testDessertOnlyEpisodeShowsOnlyDessertRow() throws {
        // S1E45: only dessert
        let dinner = try XCTUnwrap(try bundledCatalog().visibleDinner(season: 1, episode: 45))
        XCTAssertEqual(dinner.rows.map(\.kind), [.dessert])
        XCTAssertEqual(dinner.rows[0].label, "Dessert")
        XCTAssertEqual(dinner.rows[0].text, "Scones")
    }

    func testNotFoundAndEmptyEpisodesAreHidden() throws {
        let catalog = try bundledCatalog()
        for (s, e) in [(1, 1), (1, 51), (2, 49), (3, 45)] {
            XCTAssertEqual(catalog.record(season: s, episode: e)?.status, "not_found")
            XCTAssertNil(catalog.visibleDinner(season: s, episode: e), "S\(s)E\(e) not_found hides the card")
        }
        for (s, e) in [(1, 2), (1, 22), (1, 37), (1, 38), (2, 12), (2, 48), (3, 3)] {
            XCTAssertEqual(catalog.record(season: s, episode: e)?.status, "found")
            XCTAssertNil(catalog.visibleDinner(season: s, episode: e), "S\(s)E\(e) found with empty lists hides the card")
        }
    }

    func testTrimmingBlankItemsAndJoiner() throws {
        let json = """
        [
          {"episode_id":"S01E01","season":1,"episode":1,"status":"found",
           "mains":["  Pasta ","","   "],"sides":["Salad","Garlic bread"],"dessert":["   "]},
          {"episode_id":"S01E02","season":1,"episode":2,"status":"found","mains":["  "],"sides":[],"dessert":[]},
          {"episode_id":"S01E03","season":1,"episode":3,"status":"not_found","reason":"no dinner trigger found"},
          {"episode_id":"S01E04","season":1,"episode":4,"status":"NOT_FOUND","mains":["Pizza"]}
        ]
        """
        let catalog = try DinnerCatalog.decode(Data(json.utf8))
        let first = try XCTUnwrap(catalog.visibleDinner(season: 1, episode: 1))
        XCTAssertEqual(first.mains, ["Pasta"])
        XCTAssertEqual(first.rows.map(\.kind), [.main, .sides], "whitespace-only dessert is dropped")
        XCTAssertEqual(first.rows[1].text, "Salad · Garlic bread")
        XCTAssertEqual(DinnerRow.itemSeparator, " \u{00B7} ")
        XCTAssertNil(catalog.visibleDinner(season: 1, episode: 2), "only blank items hides the card")
        XCTAssertNil(catalog.visibleDinner(season: 1, episode: 3), "not_found without arrays decodes and hides")
        XCTAssertNotNil(catalog.visibleDinner(season: 1, episode: 4), "only the exact status not_found hides")
    }

    func testRowSymbolsAndLabels() {
        XCTAssertEqual(DinnerRow.Kind.allCases.map(\.label), ["Main", "Sides", "Dessert"])
        XCTAssertEqual(DinnerRow.Kind.allCases.map(\.symbolName), ["fork.knife", "leaf", "birthday.cake"])
    }

    func testMalformedDataFallsBackToEmptyCatalog() {
        XCTAssertThrowsError(try DinnerCatalog.decode(Data("{}".utf8)))
        XCTAssertTrue(DinnerCatalog.empty.records.isEmpty)
        XCTAssertNil(DinnerCatalog.empty.visibleDinner(season: 1, episode: 13))
    }
}
