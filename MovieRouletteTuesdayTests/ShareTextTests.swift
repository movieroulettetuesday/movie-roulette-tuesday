import XCTest
@testable import MRTCore
import MRTShared

final class ShareTextTests: XCTestCase {
    func testShareNamesNewestEpisodeAndLinksIt() {
        let movie = Movie(id: "m", title: "The  Thing", year: 1982, genre: "Horror", episodeIds: ["e1", "e2"], episodeTitle: "Old title")
        let e1 = PodcastEpisode(guid: "e1", title: "Old", pubDate: Date(timeIntervalSince1970: 1), link: URL(string: "https://example.com/e1"))
        let e2 = PodcastEpisode(guid: "e2", title: "The  Thing  (1982)", pubDate: Date(timeIntervalSince1970: 2),
                                link: URL(string: "https://example.com/e2?utm_source=x&t=5"))
        let text = ShareText.spin(movie: movie, episodesByGUID: ["e1": e1, "e2": e2])
        XCTAssertEqual(text, "Tonight’s Movie Roulette Tuesday spin: The Thing (1982). We covered it in “The Thing (1982)”. Listen: https://example.com/e2?t=5")
    }

    func testFallsBackToCatalogEpisodeTitleWithoutLink() {
        let movie = Movie(id: "m", title: "Alien", year: 1979, genre: "Horror", episodeIds: ["x"], episodeTitle: "Alien  ")
        XCTAssertEqual(ShareText.spin(movie: movie, episodesByGUID: [:]),
                       "Tonight’s Movie Roulette Tuesday spin: Alien (1979). We covered it in “Alien”.")
        let bare = Movie(id: "n", title: "Laura", year: 1944, genre: "Noir")
        XCTAssertEqual(ShareText.spin(movie: bare, episodesByGUID: [:]), "Tonight’s Movie Roulette Tuesday spin: Laura (1944).")
    }

    func testTextNitsCollapseSpaces() {
        XCTAssertEqual(TextNits.clean("  A  B\u{00A0}\u{00A0}C "), "A B C")
    }
}

final class DataNitsTests: XCTestCase {
    func testDiscussedTextHasNoDoubleSpaces() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("MovieRouletteTuesday/Resources/movies.json")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("no movies.json") }
        let c = try JSONDecoder().decode(MovieCatalog.self, from: Data(contentsOf: url))
        for m in c.movies {
            let t = EpisodeLabel.discussedText(for: m)
            XCTAssertFalse(t.contains("  "), m.id)
            XCTAssertEqual(t, t.trimmingCharacters(in: .whitespaces), m.id)
        }
    }

    func testOnePrimeTilePerRow() {
        let m = Movie(id: "m", title: "M", year: 1, genre: "g", streaming: StreamingInfo(updated: "2026-11-30",
            stream: [.init(id: 9, name: "Amazon Prime Video"), .init(id: 2100, name: "Amazon Prime Video with Ads")]))
        let w = WhereToWatchRows(movie: m, services: MyServices(), offerLinks: [:])
        XCTAssertEqual(w.rows.first?.tiles.count, 1)
    }
}
