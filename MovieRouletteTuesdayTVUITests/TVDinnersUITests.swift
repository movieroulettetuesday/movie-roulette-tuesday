import XCTest

/// 1.3 "What We Had for Dinner" (Option A) on the Apple TV episode page.
/// Navigation uses the Siri Remote only (no .tap()).
final class TVDinnersUITests: XCTestCase {
    private var app: XCUIApplication!
    private var remote: XCUIRemote { XCUIRemote.shared }

    /// Episode GUIDs from the Buzzsprout feed.
    private enum GUID {
        static let grave = "Buzzsprout-12419803"            // S1E13: Roast / Garlic bread / Ice cream
        static let outsiders = "Buzzsprout-19913482"         // S4E34: Main + Sides, no Dessert
        static let unbearableWeight = "Buzzsprout-12065131"  // S1E02: found, all lists empty -> hidden
    }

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

    private func launchEpisode(_ guid: String) {
        app.launchArguments += ["-MRTOpenEpisode", guid]
        app.launch()
        XCTAssertTrue(element("tv.screen.episode").waitForExistence(timeout: 30), "episode page")
        XCTAssertTrue(element("tv.episode.title").waitForExistence(timeout: 10))
    }

    /// Presses Down until the Movie Discussed card is on screen.
    private func scrollToMovieDiscussed() {
        let card = element("tv.episode.movieDiscussed")
        for _ in 0..<8 where !(card.exists && card.frame.minY < app.frame.maxY - 40) {
            remote.press(.down)
            sleep(1)
        }
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Movie Discussed card")
    }

    private func assertNoDinner() {
        XCTAssertFalse(app.staticTexts["What We Had for Dinner"].exists, "no dinner heading")
        XCTAssertFalse(element("tv.episode.dinner").exists, "no dinner section")
        XCTAssertFalse(element("tv.episode.dinner.card").exists, "no dinner card")
        for kind in ["main", "sides", "dessert"] {
            XCTAssertFalse(element("tv.episode.dinner.row-\(kind)").exists, "no \(kind) row")
        }
    }

    /// (1) S1E13 The Grave: "What We Had for Dinner" sits between the episode description
    /// and Movie Discussed, with Main, Sides and Dessert.
    func testGraveShowsDinnerBetweenDescriptionAndMovieDiscussed() {
        launchEpisode(GUID.grave)
        XCTAssertEqual(element("tv.episode.title").label, "The Grave")
        scrollToMovieDiscussed()

        let heading = element("tv.episode.dinner.heading")
        XCTAssertTrue(heading.waitForExistence(timeout: 10), "dinner heading")
        XCTAssertEqual(heading.label, "What We Had for Dinner")
        let card = element("tv.episode.dinner.card")
        XCTAssertTrue(card.exists, "dinner card")
        XCTAssertTrue(element("tv.episode.dinner.row-main").exists, "Main row")
        XCTAssertTrue(element("tv.episode.dinner.row-sides").exists, "Sides row")
        XCTAssertTrue(element("tv.episode.dinner.row-dessert").exists, "Dessert row")
        XCTAssertEqual(element("tv.episode.dinner.row-main").label, "Main: Roast")
        XCTAssertEqual(element("tv.episode.dinner.row-sides").label, "Sides: Garlic bread")
        XCTAssertEqual(element("tv.episode.dinner.row-dessert").label, "Dessert: Ice cream")

        let movieHeading = element("tv.episode.movieDiscussed.heading")
        XCTAssertTrue(movieHeading.exists, "Movie Discussed heading")
        let listen = app.buttons["tv.episode.listen"]
        XCTAssertTrue(listen.exists)
        XCTAssertGreaterThan(heading.frame.minY, listen.frame.maxY, "dinner is below the episode header/description")
        XCTAssertLessThan(card.frame.maxY, movieHeading.frame.minY, "dinner is above Movie Discussed")
        XCTAssertLessThan(element("tv.episode.dinner.row-main").frame.minY,
                          element("tv.episode.dinner.row-sides").frame.minY)
        XCTAssertLessThan(element("tv.episode.dinner.row-sides").frame.minY,
                          element("tv.episode.dinner.row-dessert").frame.minY)
        // Screenshot framing: focus scrolling to Movie Discussed can push the dinner heading
        // (and the description above it) off the top. Step back Up until the heading is on screen.
        for _ in 0..<4 where heading.frame.minY < 60 {
            remote.press(.up)
            sleep(1)
        }
        XCTAssertGreaterThanOrEqual(heading.frame.minY, 60, "dinner heading fully on screen for the screenshot")
        XCTAssertLessThan(movieHeading.frame.minY, app.frame.maxY, "Movie Discussed heading on screen")
        attach("tv-episode-s1e13-dinner")
    }

    /// (2) S4E34 The Outsiders: Main + Sides, the empty Dessert row is omitted.
    func testOutsidersOmitsEmptyDessertRow() {
        launchEpisode(GUID.outsiders)
        XCTAssertEqual(element("tv.episode.title").label, "The Outsiders")
        scrollToMovieDiscussed()

        XCTAssertTrue(element("tv.episode.dinner.heading").waitForExistence(timeout: 10), "dinner heading")
        XCTAssertTrue(element("tv.episode.dinner.row-main").exists, "Main row")
        XCTAssertTrue(element("tv.episode.dinner.row-sides").exists, "Sides row")
        XCTAssertFalse(element("tv.episode.dinner.row-dessert").exists, "empty Dessert row is omitted")
        XCTAssertEqual(element("tv.episode.dinner.row-sides").label,
                       "Sides: Salad and garlic bread, Pumpkin muffins with a caramel drizzle")
        attach("tv-episode-s4e34-dinner-no-dessert")
    }

    /// (3) S1E02 (found, all lists empty): the dinner card is hidden with no gap.
    func testEmptyDinnerHidesCardCleanly() {
        launchEpisode(GUID.unbearableWeight)
        scrollToMovieDiscussed()
        assertNoDinner()
        let movieHeading = element("tv.episode.movieDiscussed.heading")
        XCTAssertTrue(movieHeading.exists)
        attach("tv-episode-s1e02-dinner-hidden")
    }
}
