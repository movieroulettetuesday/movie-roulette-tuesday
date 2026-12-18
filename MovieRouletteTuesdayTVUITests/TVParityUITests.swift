import XCTest

/// 1.2 parity on Apple TV: See All on the For You shelf, the For You page with Rewatch
/// Favorites, If You Like This on a scrollable movie page, and no Letterboxd import.
final class TVParityUITests: XCTestCase {
    private var app: XCUIApplication!
    private var remote: XCUIRemote { XCUIRemote.shared }
    private let favorite = "hereditary-2018"

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-MRTUITest"]
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSeeAllOnTheForYouShelf() {
        app.launchArguments += ["-MRTStartTab", "movies"]
        app.launch()
        let seeAll = app.buttons["tv.foryou.seeAll"]
        XCTAssertTrue(seeAll.waitForExistence(timeout: 20), "See All on the For You header")
        attach("tv-foryou-shelf")
    }

    func testForYouPageRewatchFavorites() {
        app.launchArguments += ["-MRTSeedRating", favorite, "10", "-MRTOpenForYou"]
        app.launch()
        XCTAssertTrue(element("tv.screen.foryou").waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["tv.foryouPage.tab.newToMe"].exists)
        XCTAssertTrue(element("tv.foryouPage.grid").waitForExistence(timeout: 10), "New to Me lists movies")
        XCTAssertFalse(element("tv.foryouPage.\(favorite)").exists, "a watched favorite isn't new to you")
        let rewatchTab = app.buttons["tv.foryouPage.tab.rewatch"]
        for _ in 0..<3 where !rewatchTab.hasFocus { remote.press(.right); sleep(1) }
        XCTAssertTrue(rewatchTab.hasFocus, "focus reaches the Rewatch Favorites tab")
        remote.press(.select)
        let tile = element("tv.foryouPage.\(favorite)")
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "5-star movie is a Rewatch Favorite")
        XCTAssertTrue(tile.label.contains("You rated 5 stars"), tile.label)
        attach("tv-rewatch")
        remote.press(.down)
        sleep(1)
        remote.press(.select)
        XCTAssertTrue(element("tv.screen.movie").waitForExistence(timeout: 10), "tile opens the movie page")
    }

    func testIfYouLikeThisOnTheMoviePage() {
        app.launchArguments += ["-MRTOpenMovie", favorite]
        app.launch()
        XCTAssertTrue(element("tv.screen.movie").waitForExistence(timeout: 20))
        let row = element("tv.related")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "If You Like This on the movie page")
        XCTAssertTrue(app.staticTexts["Similar genre, era and themes"].exists || row.label.contains("Similar genre, era and themes"))
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv.related.'"))
        XCTAssertGreaterThanOrEqual(tiles.count, 1)
        XCTAssertLessThanOrEqual(tiles.count, 6)
        var reached = false
        for _ in 0..<8 {
            remote.press(.down)
            sleep(1)
            if tiles.allElementsBoundByIndex.contains(where: { $0.hasFocus }) { reached = true; break }
        }
        XCTAssertTrue(reached, "focus moves Down into the related row (the page scrolls)")
        attach("tv-if-you-like")
        remote.press(.select)
        XCTAssertTrue(app.buttons["Back to Hereditary"].waitForExistence(timeout: 10), "related tile opens a movie page")
    }

    /// 1.2.1: Movies tab → movie → If You Like This tile → related movie page → Back.
    /// Back must land on the first movie (one page popped, nothing duplicated or half-loaded).
    /// Apple TV keeps its own page stack, so the iPhone/iPad route-stack bug doesn't apply here;
    /// this pins that.
    func testRelatedMovieBackReturnsToTheFirstMovie() {
        app.launchArguments += ["-MRTOpenMovie", favorite]
        app.launch()
        XCTAssertTrue(element("tv.screen.movie").waitForExistence(timeout: 20))
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv.related.'"))
        XCTAssertTrue(tiles.firstMatch.waitForExistence(timeout: 10))
        var reached = false
        for _ in 0..<8 {
            remote.press(.down)
            sleep(1)
            if tiles.allElementsBoundByIndex.contains(where: { $0.hasFocus }) { reached = true; break }
        }
        XCTAssertTrue(reached, "focus reaches the related row")
        remote.press(.select)
        XCTAssertTrue(app.buttons["Back to Hereditary"].waitForExistence(timeout: 10), "related tile opens a movie page")
        XCTAssertNotEqual(element("tv.movie.title").label, "Hereditary", "the related page is a different movie")
        remote.press(.menu)
        XCTAssertTrue(element("tv.movie.title").waitForExistence(timeout: 10))
        XCTAssertEqual(element("tv.movie.title").label, "Hereditary", "Back returns to the first movie")
        XCTAssertFalse(app.buttons["Back to Hereditary"].exists, "no stray related page left on top")
        remote.press(.menu)
        XCTAssertFalse(element("tv.movie.title").waitForExistence(timeout: 3), "second Back leaves the movie page")
    }

    func testNoLetterboxdImportOnAppleTV() {
        app.launchArguments += ["-MRTOpenPersonalization"]
        app.launch()
        sleep(4)
        XCTAssertFalse(element("settings-letterboxd-import").exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Letterboxd'")).firstMatch.exists)
    }
}

/// 1.3 off-catalog "If You Like This" on Apple TV: strip-only tiles, focusable, Select does nothing.
final class TVOffCatalogUITests: XCTestCase {
    private var app: XCUIApplication!
    private var remote: XCUIRemote { XCUIRemote.shared }
    private let favorite = "hereditary-2018"

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-MRTUITest"]
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var offCatalogTiles: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv.offcat-tile-'"))
    }
    private var rowTiles: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv.related.' OR identifier BEGINSWITH 'tv.offcat-tile-'"))
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func focusRow() -> Bool {
        for _ in 0..<8 {
            remote.press(.down)
            sleep(1)
            if rowTiles.allElementsBoundByIndex.contains(where: { $0.hasFocus }) { return true }
        }
        return false
    }

    /// Live catalog (no offCatalog data yet, PR #89 held): the row shows catalog tiles only, no
    /// off-catalog tile, no Suggest it, and no empty section.
    func testMoviePageWithoutOffCatalogDataShowsNoOffCatalogTiles() {
        app.launchArguments += ["-MRTOpenMovie", favorite]
        app.launch()
        XCTAssertTrue(element("tv.screen.movie").waitForExistence(timeout: 20))
        XCTAssertTrue(element("tv.related").waitForExistence(timeout: 10), "If You Like This on the movie page")
        XCTAssertGreaterThanOrEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv.related.'")).count, 1)
        XCTAssertEqual(offCatalogTiles.count, 0, "no off-catalog tiles without offCatalog data")
        XCTAssertFalse(app.staticTexts["Not on the show yet"].exists)
        XCTAssertFalse(app.buttons["Suggest it"].exists)
        attach("tv-offcatalog-live-none")
    }

    /// DEBUG fixture (`-MRTOffCatalogFixture`: Midsommar, The Witch, Get Out on Hereditary's related).
    /// Off-catalog cards render with the strip and label, take focus, and Select is a clean no-op.
    func testOffCatalogTilesAreFocusableAndSelectDoesNothing() {
        app.launchArguments += ["-MRTOpenMovie", favorite, "-MRTOffCatalogFixture"]
        app.launch()
        XCTAssertTrue(element("tv.screen.movie").waitForExistence(timeout: 20))
        let row = element("tv.related")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "If You Like This on the movie page")
        XCTAssertGreaterThanOrEqual(offCatalogTiles.count, 1, "off-catalog cards render")
        XCTAssertLessThanOrEqual(rowTiles.count, 6)
        let midsommar = app.buttons["tv.offcat-tile-530385"]
        XCTAssertTrue(midsommar.waitForExistence(timeout: 5), "Midsommar off-catalog card")
        XCTAssertEqual(midsommar.label, "Midsommar, 2019, Not on the show yet")
        XCTAssertTrue(app.staticTexts["Not on the show yet"].exists, "the strip text is on the poster")
        XCTAssertFalse(app.buttons["Suggest it"].exists, "no Suggest it on Apple TV")
        XCTAssertFalse(element("offcat-card").exists, "no card on Apple TV")

        XCTAssertTrue(focusRow(), "focus moves Down into the If You Like This row")
        var focused = offCatalogTiles.allElementsBoundByIndex.contains(where: { $0.hasFocus })
        for _ in 0..<6 where !focused {
            remote.press(.right)
            sleep(1)
            focused = offCatalogTiles.allElementsBoundByIndex.contains(where: { $0.hasFocus })
        }
        XCTAssertTrue(focused, "an off-catalog card takes focus")
        let focusedLabel = offCatalogTiles.allElementsBoundByIndex.first(where: { $0.hasFocus })?.label ?? ""
        attach("tv-offcatalog-focused")

        remote.press(.select)
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground, "Select on an off-catalog card does not crash")
        XCTAssertTrue(element("tv.screen.movie").exists, "stays on the movie page")
        XCTAssertEqual(element("tv.movie.title").label, "Hereditary", "does not navigate away")
        XCTAssertFalse(app.buttons["Back to Hereditary"].exists, "no other movie page opened")
        XCTAssertFalse(element("offcat-card").exists, "no card opened")
        XCTAssertTrue(offCatalogTiles.allElementsBoundByIndex.contains(where: { $0.hasFocus && $0.label == focusedLabel }),
                      "focus stays on the same off-catalog card")
        attach("tv-offcatalog-after-select")

        // Menu still goes back as before.
        remote.press(.menu)
        XCTAssertFalse(element("tv.movie.title").waitForExistence(timeout: 3), "Menu leaves the movie page")
    }
}
