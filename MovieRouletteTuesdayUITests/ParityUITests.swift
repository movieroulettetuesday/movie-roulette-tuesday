import XCTest

/// 1.2 parity with Android: See All on the For You shelf opens the For You
/// page, the Rewatch Favorites tab lists a seeded 5-star movie, If You Like
/// This shows on a movie page and opens a related movie, and the Letterboxd
/// import row and report appear in Settings › Personalization.
final class ParityUITests: XCTestCase {
    private let favorite = "hereditary-2018"
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ extra: [String]) {
        app.launchArguments = ["-MRTUITest", "-MRTNoSplash", "-MRTMockCommunity"] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testSeeAllOpensForYouPageAndRewatchTab() {
        launch(["-MRTStartTab", "movies", "-MRTSeedRating", favorite, "10"])
        let seeAll = app.buttons["foryou-see-all"]
        XCTAssertTrue(seeAll.waitForExistence(timeout: 15), "See All on the For You header")
        seeAll.tap()

        XCTAssertTrue(element("foryou-page-tabs").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Movies you haven’t seen, picked from your taste"].exists)
        XCTAssertTrue(element("foryou-page-grid").waitForExistence(timeout: 5), "New to Me lists movies")
        XCTAssertFalse(element("foryou-page-\(favorite)").exists, "a watched favorite isn't new to you")

        app.buttons["Rewatch Favorites"].tap()
        XCTAssertTrue(app.staticTexts["Movies you’ve watched and rated 4 stars or more"].waitForExistence(timeout: 5))
        let tile = element("foryou-page-\(favorite)")
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "5-star watched movie is a Rewatch Favorite")
        XCTAssertTrue(tile.label.contains("You rated 5 stars"), tile.label)
        tile.tap()
        XCTAssertTrue(element("movie-page").waitForExistence(timeout: 5), "tile opens the movie page")
    }

    func testRewatchEmptyState() {
        launch(["-MRTStartTab", "movies"])
        let seeAll = app.buttons["foryou-see-all"]
        XCTAssertTrue(seeAll.waitForExistence(timeout: 15))
        seeAll.tap()
        XCTAssertTrue(app.buttons["Rewatch Favorites"].waitForExistence(timeout: 5))
        app.buttons["Rewatch Favorites"].tap()
        XCTAssertTrue(element("foryou-page-empty").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Rate a movie 4 stars or more and it’ll wait for you here."].exists)
    }

    func testIfYouLikeThisOnMoviePageOpensRelatedMovie() {
        launch(["-MRTOpenMovie", favorite])
        XCTAssertTrue(element("movie-page").waitForExistence(timeout: 15))
        let section = element("if-you-like-this")
        for _ in 0..<8 where !section.exists || !section.isHittable { app.swipeUp() }
        XCTAssertTrue(section.waitForExistence(timeout: 5), "If You Like This on the movie page")
        XCTAssertTrue(app.staticTexts["If You Like This"].exists)
        XCTAssertTrue(app.staticTexts["Similar genre, era and themes"].exists)
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'related-'"))
        XCTAssertGreaterThanOrEqual(tiles.count, 1)
        XCTAssertLessThanOrEqual(tiles.count, 6)
        let first = tiles.firstMatch
        let title = first.label.components(separatedBy: ",").first ?? ""
        first.tap()
        let nav = app.navigationBars[title]
        XCTAssertTrue(nav.waitForExistence(timeout: 5), "related tile pushes \(title)")
    }

    func testLetterboxdImportRowAndReport() {
        launch(["-MRTLetterboxdSample"])
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let personalization = app.buttons["settings-personalization"]
        for _ in 0..<4 where !personalization.isHittable { app.swipeUp() }
        personalization.tap()
        // The sample import runs on appear (the system picker can't be driven here).
        let summary = element("letterboxd-summary")
        XCTAssertTrue(summary.waitForExistence(timeout: 10), "report sheet")
        XCTAssertEqual(summary.label, "Added 2 ratings, 2 watched movies, 1 watchlist pick.")
        XCTAssertTrue(app.navigationBars["Letterboxd Import"].exists)
        XCTAssertTrue(element("letterboxd-unmatched").label.contains("Not On The Show, Really (1999)"))
        app.buttons["letterboxd-done"].tap()
        let row = app.buttons["settings-letterboxd-import"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Import from Letterboxd row")
        let footer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Your Letterboxd ratings, watched and watchlist fill in For You.")).firstMatch
        XCTAssertTrue(footer.exists, "Import footer")
    }
}
