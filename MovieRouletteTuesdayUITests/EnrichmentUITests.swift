import XCTest

/// 1.3 enrichment synopsis and tappable tag chips on Movie and Episode pages.
final class EnrichmentUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-MRTNoSplash", "-MRTMockCommunity", "-MRTUITest"] + extra
        app.launch()
    }

    private func saveShot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        if let dir = ProcessInfo.processInfo.environment["MRT_ENRICHMENT_SHOT_DIR"], !dir.isEmpty {
            let prefix = ProcessInfo.processInfo.environment["MRT_ENRICHMENT_SHOT_PREFIX"] ?? ""
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(prefix)\(name).png")
            try? screenshot.pngRepresentation.write(to: url)
        }
    }

    private func searchField() -> XCUIElement {
        let field = app.searchFields.firstMatch
        if !field.waitForExistence(timeout: 8) || !field.isHittable {
            app.swipeDown()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 10), "search field")
        return field
    }

    func testMoviePageShowsSynopsisAndTappingTagFiltersMovies() {
        launch(extra: ["-MRTOpenMovie", "the-outsiders-1983"])

        let title = app.descendants(matching: .any)["movie-page-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 12), "The Outsiders page opens")
        XCTAssertEqual(title.label, "The Outsiders")

        let synopsis = app.descendants(matching: .any)["movie-synopsis-text"].firstMatch
        XCTAssertTrue(synopsis.waitForExistence(timeout: 8), "Synopsis text is shown")

        let tagChip = app.buttons["tag-chip-80s-nostalgia"].firstMatch
        XCTAssertTrue(tagChip.waitForExistence(timeout: 8), "'80s nostalgia tag chip is shown")
        saveShot("movie-page-synopsis")

        tagChip.tap()

        let activeChip = app.buttons["active-tag-filter-chip"].firstMatch
        XCTAssertTrue(activeChip.waitForExistence(timeout: 10), "Active tag filter pill appears on Movies tab")
        XCTAssertTrue(app.descendants(matching: .any)["movie-row-the-outsiders-1983"].firstMatch.waitForExistence(timeout: 8),
                      "Matching visible movie appears")
        XCTAssertFalse(app.descendants(matching: .any)["movie-row-dream-a-little-dream-1989"].firstMatch.exists,
                       "Low-confidence movie must not appear in tag filter results")
        saveShot("movies-tag-filter")

        // Clearing the tag filter removes the active chip cleanly
        activeChip.tap()
        XCTAssertTrue(activeChip.waitForNonExistence(timeout: 5), "Active tag filter pill disappears when cleared")
    }

    func testEpisodePageShowsSynopsisAndTappingTagFiltersMovies() {
        launch(extra: ["-MRTStartTab", "episodes"])
        XCTAssertTrue(app.descendants(matching: .any)["episode-row"].firstMatch.waitForExistence(timeout: 45),
                      "episodes loaded")

        let field = searchField()
        field.tap()
        field.typeText("S4E34")

        let row = app.descendants(matching: .any)["episode-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "S4E34 The Outsiders episode found")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["episode-detail"].firstMatch.waitForExistence(timeout: 10),
                      "tapping the episode row opens the episode page")

        let synopsis = app.descendants(matching: .any)["episode-movie-synopsis-text"].firstMatch
        if !synopsis.waitForExistence(timeout: 5) {
            app.swipeUp()
        }
        XCTAssertTrue(synopsis.waitForExistence(timeout: 8), "Synopsis appears inside Movie Discussed card")

        let tagChip = app.buttons["tag-chip-80s-nostalgia"].firstMatch
        if !tagChip.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(tagChip.waitForExistence(timeout: 8), "Tag chip appears inside Movie Discussed card")
        saveShot("episode-page-synopsis")

        tagChip.tap()

        let activeChip = app.buttons["active-tag-filter-chip"].firstMatch
        XCTAssertTrue(activeChip.waitForExistence(timeout: 10), "Tapping episode tag chip routes to Movies tab with active tag filter")
        XCTAssertTrue(app.descendants(matching: .any)["movie-row-the-outsiders-1983"].firstMatch.waitForExistence(timeout: 8))
    }

    func testLowConfidenceAndMissingMoviesHideSynopsis() {
        // Low-confidence movie: Deadly Games (1989)
        launch(extra: ["-MRTOpenMovie", "deadly-games-1989"])
        let deadlyTitle = app.descendants(matching: .any)["movie-page-title"].firstMatch
        XCTAssertTrue(deadlyTitle.waitForExistence(timeout: 12), "Deadly Games page opens")
        XCTAssertEqual(deadlyTitle.label, "Deadly Games")
        XCTAssertFalse(app.descendants(matching: .any)["movie-synopsis-text"].firstMatch.exists,
                       "Low-confidence movie hides Synopsis card")

        // The Gate (1987) was missing from enrichment.json when this PR was written;
        // main (be0af3a) added it as high confidence, so its Synopsis card now shows.
        launch(extra: ["-MRTOpenMovie", "the-gate-1987"])
        let gateTitle = app.descendants(matching: .any)["movie-page-title"].firstMatch
        XCTAssertTrue(gateTitle.waitForExistence(timeout: 12), "The Gate page opens")
        XCTAssertEqual(gateTitle.label, "The Gate")
        XCTAssertTrue(app.descendants(matching: .any)["movie-synopsis-text"].firstMatch.waitForExistence(timeout: 8),
                      "The Gate now has a high-confidence entry, so Synopsis shows")
    }
}
