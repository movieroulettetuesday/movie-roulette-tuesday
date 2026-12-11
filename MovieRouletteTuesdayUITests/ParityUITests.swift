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

    /// Pops the top page (the iPad detail column also has a sidebar button in its bar).
    private func goBack() {
        let back = app.buttons.matching(identifier: "BackButton").allElementsBoundByIndex.last
            ?? app.navigationBars.buttons.element(boundBy: 0)
        back.tap()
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

    /// 1.2.1: Movies tab → movie → If You Like This tile → that movie's episode
    /// row. The episode page must open once, and Back must return to the related
    /// movie, then to the first movie (no duplicated or half-loaded pages).
    func testIfYouLikeThisRelatedMovieEpisodeLinkKeepsStack() {
        launch(["-MRTOpenMovie", favorite])
        XCTAssertTrue(element("movie-page").waitForExistence(timeout: 15))
        // Control: the first movie's own episode row opens its episode page.
        let ownRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'movie-episode-'")).firstMatch
        XCTAssertTrue(ownRow.waitForExistence(timeout: 10), "movie lists an episode")
        let ownRowLabel = ownRow.label
        ownRow.tap()
        XCTAssertTrue(element("episode-detail").waitForExistence(timeout: 5), "control: episode page opens from the first movie")
        goBack()
        XCTAssertTrue(element("movie-page").waitForExistence(timeout: 5))
        let section = element("if-you-like-this")
        for _ in 0..<8 where !section.exists || !section.isHittable { app.swipeUp() }
        XCTAssertTrue(section.waitForExistence(timeout: 5))
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'related-'"))
        let first = tiles.firstMatch
        let relatedTitle = first.label.components(separatedBy: ",").first ?? ""
        first.tap()
        XCTAssertTrue(app.navigationBars[relatedTitle].waitForExistence(timeout: 5), "related tile pushes \(relatedTitle)")
        XCTAssertTrue(element("movie-page").waitForExistence(timeout: 5))

        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'movie-episode-'"))
        for _ in 0..<8 where !rows.firstMatch.exists || !rows.firstMatch.isHittable { app.swipeDown() }
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), "related movie lists an episode")
        // The related page gets the same feed as the first page: its row carries the
        // season/episode label, not the bare "Episode" fallback of an empty feed.
        let relatedRowLabel = rows.firstMatch.label
        XCTAssertEqual(relatedRowLabel.hasSuffix(", Episode"), ownRowLabel.hasSuffix(", Episode"),
                       "related page row '\(relatedRowLabel)' vs first page row '\(ownRowLabel)'")
        rows.firstMatch.tap()

        let opened = element("episode-detail").waitForExistence(timeout: 5)
        XCTAssertTrue(opened, "episode page opens; bars=\(app.navigationBars.allElementsBoundByIndex.map(\.identifier)) movie-page=\(element("movie-page").exists)")
        // Exactly one episode page, with the related movie underneath it.
        goBack()
        XCTAssertTrue(app.navigationBars[relatedTitle].waitForExistence(timeout: 5), "Back from the episode shows \(relatedTitle)")
        XCTAssertFalse(element("episode-detail").exists, "no second episode page left behind")
        goBack()
        XCTAssertTrue(element("movie-page").waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars[relatedTitle].exists, "Back from the related movie leaves it")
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
    // MARK: Off-catalog If You Like This (1.3)

    /// The strip shows, "Suggest it" opens Suggest a Movie with "Midsommar (2019)", and tapping the tile opens the card.
    func testOffCatalogTilesShowStripSuggestAndCard() {
        launch(["-MRTOpenMovie", favorite, "-MRTOffCatalogFixture"])
        XCTAssertTrue(element("movie-page").waitForExistence(timeout: 15))
        let tile = element("offcat-tile-530385")
        for _ in 0..<8 where !tile.exists || !tile.isHittable { app.swipeUp() }
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "off-catalog tile in the row")
        XCTAssertEqual(tile.label, "Midsommar, 2019, Not on the show yet")
        if let dir = ProcessInfo.processInfo.environment["MRT_SHOT_DIR"], !dir.isEmpty {   // screenshot runs only
            for _ in 0..<4 where app.buttons["offcat-suggest-530385"].frame.maxY > app.frame.height * 0.7 { app.swipeUp(velocity: .slow) }
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("offcat-row.png"))
        }
        XCTAssertTrue(app.staticTexts.matching(identifier: "Not on the show yet").firstMatch.exists, "the strip is drawn on the poster")
        let suggest = app.buttons["offcat-suggest-530385"]
        XCTAssertTrue(suggest.exists)
        XCTAssertEqual(suggest.label, "Suggest Midsommar (2019)")

        // Suggest it → the existing sheet, title pre-filled.
        suggest.tap()
        let title = app.textFields["suggest-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Suggest a Movie sheet")
        XCTAssertEqual(title.value as? String, "Midsommar (2019)")
        XCTAssertTrue(app.staticTexts["What should the hosts spin?"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(tile.waitForExistence(timeout: 5))

        // Tapping the tile → the small card, whose button opens the same pre-filled sheet.
        tile.tap()
        XCTAssertTrue(element("offcat-card").waitForExistence(timeout: 5), "the card opens")
        XCTAssertTrue(app.staticTexts["The hosts haven’t covered this one on the show yet. Want to suggest it?"].exists)
        XCTAssertTrue(element("offcat-card-chip").exists)
        app.buttons["offcat-card-suggest"].tap()
        XCTAssertTrue(app.textFields["suggest-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["suggest-title"].value as? String, "Midsommar (2019)")
    }

    /// Catalog tiles behave as before while off-catalog tiles share the row.
    func testCatalogTilesStillOpenTheirPageInAMixedRow() {
        launch(["-MRTOpenMovie", favorite, "-MRTOffCatalogFixture"])
        XCTAssertTrue(element("movie-page").waitForExistence(timeout: 15))
        let section = element("if-you-like-this")
        for _ in 0..<8 where !section.exists || !section.isHittable { app.swipeUp() }
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'related-'"))
        XCTAssertGreaterThanOrEqual(tiles.count, 1)
        let first = tiles.firstMatch
        let name = first.label.components(separatedBy: ",").first ?? ""
        first.tap()
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 5), "catalog tile pushes \(name)")
    }
}
