import XCTest
@testable import MRTCore
import MRTShared

final class WhereToWatchRowsTests: XCTestCase {
    private func movie(updated: String?) -> Movie {
        Movie(id: "m", title: "M", year: 2000, genre: "Drama", streaming: StreamingInfo(
            updated: updated,
            stream: [.init(id: 8, name: "Netflix"), .init(id: 1796, name: "Netflix Standard with Ads"), .init(id: 15, name: "Hulu")],
            free: [.init(id: 73, name: "Tubi TV"), .init(id: 191, name: "Kanopy")],
            rent: [.init(id: 2, name: "Apple TV")], buy: [.init(id: 2, name: "Apple TV"), .init(id: 3, name: "Google Play Movies")]))
    }
    private let day = ISO8601DateFormatter().date(from: "2026-12-01T17:00:00Z")!

    func testOrderBadgesOneTilePerBrandAndOfferLinks() {
        let w = WhereToWatchRows(movie: movie(updated: "2026-11-30"), services: MyServices(ids: [8, 191]),
                                 offerLinks: ["hulu": "https://www.hulu.com/", "netflix": "https://www.netflix.com/signup"], today: day)
        XCTAssertEqual(w.rows.map(\.kind), [.yours, .free, .stream, .rentOrBuy])
        XCTAssertEqual(w.rows[0].tiles.map(\.provider.name), ["Netflix", "Kanopy"], "Netflix ad tier collapses; owned free brand is promoted")
        XCTAssertEqual(w.rows[0].badge, "Your Service")
        XCTAssertEqual(w.rows[1].tiles.map(\.provider.name), ["Tubi TV"])
        XCTAssertEqual(w.rows[1].badge, "Free with Ads")
        XCTAssertEqual(w.rows[2].tiles.map(\.provider.name), ["Hulu"])
        XCTAssertNil(w.rows[2].badge)
        XCTAssertEqual(w.rows[2].tiles[0].offerURL?.absoluteString, "https://www.hulu.com/")
        XCTAssertNil(w.rows[0].tiles[0].offerURL, "no offer link on a service you have")
        XCTAssertEqual(w.rows[3].tiles.map(\.provider.name), ["Apple TV", "Google Play Movies"], "rent and buy collapse per brand")
        XCTAssertEqual(w.rows[3].badge, "Rent or Buy")
        XCTAssertNil(w.staleAsOf)
    }

    func testStaleShowsAsOfAndUndatedHidesBadges() {
        let stale = WhereToWatchRows(movie: movie(updated: "2026-10-01"), services: MyServices(), offerLinks: [:], today: day)
        XCTAssertNotNil(stale.staleAsOf)
        let undated = WhereToWatchRows(movie: movie(updated: nil), services: MyServices(), offerLinks: [:], today: day)
        XCTAssertTrue(undated.rows.allSatisfy { $0.badge == nil })
        XCTAssertFalse(undated.rows.isEmpty, "rows are still listed")
    }

    func testLinkRulePerRow() {
        XCTAssertTrue(WhereToWatchRows.Kind.yours.opensProvider)
        XCTAssertTrue(WhereToWatchRows.Kind.free.opensProvider)
        XCTAssertFalse(WhereToWatchRows.Kind.stream.opensProvider)
        XCTAssertFalse(WhereToWatchRows.Kind.rentOrBuy.opensProvider)
        let w = WhereToWatchRows(movie: movie(updated: "2026-11-30"), services: MyServices(ids: [191]),
                                 offerLinks: ["kanopy": "https://www.kanopy.com/", "apple tv": "https://tv.apple.com/"], today: day)
        XCTAssertTrue(w.rows.filter { $0.kind != .stream }.allSatisfy { $0.tiles.allSatisfy { $0.offerURL == nil } },
                      "offer links only on Stream rows")
    }
}
