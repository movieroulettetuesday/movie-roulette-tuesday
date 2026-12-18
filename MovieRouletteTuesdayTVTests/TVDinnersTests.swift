import XCTest
@testable import MovieRouletteTuesdayTV
import MRTCore
import MRTShared

/// 1.3 "What We Had for Dinner" on Apple TV: same bundled `dinners.json` and rules as iOS (#99).
@MainActor
final class TVDinnersTests: XCTestCase {
    private struct RawRecord: Decodable {
        let episode_id: String
        let season: Int
        let episode: Int
        let status: String
    }

    private func bundledData() throws -> Data {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "dinners", withExtension: "json"),
                                "dinners.json must ship in the tvOS app bundle")
        return try Data(contentsOf: url)
    }

    private func bundledCatalog() throws -> DinnerCatalog {
        try DinnerCatalog.decode(bundledData())
    }

    /// dinners.json is in the Apple TV app bundle (Copy Bundle Resources) and 190 records parse.
    func testDinnersJSONIsBundledInTheTVAppAndParses190Records() throws {
        let data = try bundledData()
        XCTAssertFalse(data.isEmpty)
        let catalog = try bundledCatalog()
        XCTAssertEqual(catalog.records.count, 190)
        XCTAssertEqual(TVDinners.shared.records.count, 190, "TVDinners loads the bundled file")

        let raw = try JSONDecoder().decode([RawRecord].self, from: data)
        XCTAssertEqual(Set(raw.map(\.episode_id)).count, 190, "episode ids are unique")
        for r in raw {
            XCTAssertEqual(r.episode_id, DinnerCatalog.episodeKey(season: r.season, episode: r.episode))
        }
        XCTAssertEqual(Set(raw.map(\.status)), ["found", "not_found"])
        XCTAssertEqual(raw.filter { $0.status == "found" }.count, 186)
        XCTAssertEqual(raw.filter { $0.status == "not_found" }.count, 4)
    }

    /// 179 visible, 4 not_found hidden, 7 found-but-empty hidden.
    func testVisibilityCounts179Visible4NotFound7EmptyHidden() throws {
        let catalog = TVDinners.shared
        XCTAssertEqual(catalog.records.count, 190)
        var visible = 0
        var notFoundIDs: [String] = [], emptyIDs: [String] = []
        for record in catalog.records {
            if catalog.visibleDinner(season: record.season, episode: record.episode) != nil {
                visible += 1
            } else if record.status == "not_found" {
                notFoundIDs.append(record.episodeID)
            } else {
                emptyIDs.append(record.episodeID)
            }
        }
        XCTAssertEqual(visible, 179)
        XCTAssertEqual(notFoundIDs, ["S01E01", "S01E51", "S02E49", "S03E45"])
        XCTAssertEqual(emptyIDs, ["S01E02", "S01E22", "S01E37", "S01E38", "S02E12", "S02E48", "S03E03"])
        XCTAssertNil(catalog.visibleDinner(season: 9, episode: 1), "unknown episode hides the card")
        XCTAssertNil(catalog.visibleDinner(season: nil, episode: nil))
    }

    /// S1E13 The Grave: all three rows in Main, Sides, Dessert order.
    func testGraveShowsMainSidesDessert() throws {
        let dinner = try XCTUnwrap(TVDinners.shared.visibleDinner(season: 1, episode: 13))
        XCTAssertEqual(dinner.rows.map(\.label), ["Main", "Sides", "Dessert"])
        XCTAssertEqual(dinner.rows.map(\.kind.symbolName), ["fork.knife", "leaf", "birthday.cake"])
        XCTAssertEqual(dinner.rows.map(\.text), ["Roast", "Garlic bread", "Ice cream"])
    }

    /// Empty rows are omitted; multiple items are joined with " · ".
    func testEmptyRowsOmittedAndItemsJoined() throws {
        let outsiders = try XCTUnwrap(TVDinners.shared.visibleDinner(season: 4, episode: 34))
        XCTAssertEqual(outsiders.rows.map(\.kind), [.main, .sides])
        XCTAssertEqual(outsiders.rows[1].text, "Salad and garlic bread · Pumpkin muffins with a caramel drizzle")

        let banshees = try XCTUnwrap(TVDinners.shared.visibleDinner(season: 1, episode: 8))
        XCTAssertEqual(banshees.rows.map(\.kind), [.main])
        XCTAssertEqual(banshees.rows[0].text, "Pasta")

        let scones = try XCTUnwrap(TVDinners.shared.visibleDinner(season: 1, episode: 45))
        XCTAssertEqual(scones.rows.map(\.kind), [.dessert])

        // Every visible dinner has at least one row, and no row is empty.
        for record in TVDinners.shared.records {
            guard let dinner = TVDinners.shared.visibleDinner(season: record.season, episode: record.episode) else { continue }
            XCTAssertFalse(dinner.rows.isEmpty, record.episodeID)
            for row in dinner.rows {
                XCTAssertFalse(row.items.isEmpty, "\(record.episodeID) \(row.label)")
            }
        }
    }
}
