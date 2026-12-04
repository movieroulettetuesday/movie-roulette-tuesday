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

    func testNoLetterboxdImportOnAppleTV() {
        app.launchArguments += ["-MRTOpenPersonalization"]
        app.launch()
        sleep(4)
        XCTAssertFalse(element("settings-letterboxd-import").exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Letterboxd'")).firstMatch.exists)
    }
}
