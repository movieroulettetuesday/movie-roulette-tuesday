import XCTest

/// 1.3 enrichment synopsis and tappable tag chips on Apple TV.
final class TVEnrichmentUITests: XCTestCase {
    private var app: XCUIApplication!
    private var remote: XCUIRemote { XCUIRemote.shared }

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

    private var tagChips: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv.tag-chip-'"))
    }

    /// Moves focus with `direction` until `target` has focus.
    @discardableResult
    private func focus(_ target: XCUIElement, direction: XCUIRemote.Button, limit: Int = 10) -> Bool {
        for _ in 0..<limit {
            if target.exists && target.hasFocus { return true }
            remote.press(direction)
            sleep(1)
        }
        return target.exists && target.hasFocus
    }

    private func focusedChip() -> XCUIElement? {
        tagChips.allElementsBoundByIndex.first(where: { $0.hasFocus })
    }

    /// (1) Movie page shows Synopsis + tag chips for The Outsiders (high). Selecting a tag opens
    /// the Movies tab filtered by that tag; Select on the pill clears it and restores the full list.
    func testMoviePageSynopsisTagChipFiltersMoviesAndPillClears() {
        app.launchArguments += ["-MRTOpenMovie", "the-outsiders-1983"]
        app.launch()
        XCTAssertTrue(element("tv.screen.movie").waitForExistence(timeout: 20))
        XCTAssertEqual(element("tv.movie.title").label, "The Outsiders")
        let card = element("tv.movie.synopsis")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Synopsis card on the movie page")
        XCTAssertTrue(app.staticTexts["Synopsis"].exists)
        XCTAssertTrue(element("tv.movie.synopsis.text").label.contains("Oklahoma"))
        let chips = tagChips.allElementsBoundByIndex
        XCTAssertEqual(chips.map(\.label), ["Coming of age", "Teen drama", "Class conflict", "'80s nostalgia", "Ensemble cast"],
                       "chips keep enrichment.json file order")

        var reached = false
        for _ in 0..<10 {
            remote.press(.down)
            sleep(1)
            if focusedChip() != nil { reached = true; break }
        }
        XCTAssertTrue(reached, "focus moves Down to a tag chip")
        // Land on the first chip.
        for _ in 0..<5 where !(app.buttons["tv.tag-chip-coming-of-age"].hasFocus) {
            remote.press(.left)
            sleep(1)
        }
        XCTAssertTrue(app.buttons["tv.tag-chip-coming-of-age"].hasFocus, "first chip takes focus")
        attach("tv-movie-page-synopsis-focused-chip")

        remote.press(.select)
        XCTAssertTrue(element("tv.screen.movies").waitForExistence(timeout: 10), "Select on a tag chip opens the Movies tab")
        XCTAssertFalse(element("tv.screen.movie").exists, "detail stack popped to the Movies root")
        let pill = app.buttons["tv.movies.activeTagFilter"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "active tag filter pill")
        XCTAssertEqual(pill.label, "Tag: Coming of age")
        let summary = element("tv.movies.summary")
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("Coming of age"), summary.label)
        let filteredCount = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv.movie.'")).count
        XCTAssertGreaterThan(filteredCount, 0)
        XCTAssertTrue(summary.label.hasPrefix("15 movies"), summary.label)
        // The Outsiders sorts near the end of the 15 (A–Z), below the fold in the lazy grid.
        let outsiders = app.buttons["tv.movie.the-outsiders-1983"]
        for _ in 0..<6 where !outsiders.exists {
            remote.press(.down)
            sleep(1)
        }
        XCTAssertTrue(outsiders.exists, "The Outsiders is in the Coming of age results")
        for _ in 0..<6 where !(pill.exists && pill.isHittable) {
            remote.press(.up)
            sleep(1)
        }
        XCTAssertFalse(element("tv.foryou.seeAll").exists, "For You shelf hidden while a tag filter is active")
        sleep(1)
        attach("tv-movies-active-tag-filter")

        XCTAssertTrue(focus(pill, direction: .up, limit: 6) || pill.hasFocus, "focus reaches the tag pill")
        remote.press(.select)
        sleep(1)
        XCTAssertFalse(pill.exists, "Select on the pill clears the tag filter")
        XCTAssertFalse(summary.label.contains("Coming of age"), summary.label)
        XCTAssertTrue(summary.label.contains("All"), summary.label)
        attach("tv-movies-tag-filter-cleared")
    }

    /// Selecting a later chip filters by that chip's tag.
    func testSecondTagChipFiltersByItsOwnTag() {
        app.launchArguments += ["-MRTOpenMovie", "the-outsiders-1983"]
        app.launch()
        XCTAssertTrue(element("tv.movie.synopsis").waitForExistence(timeout: 20))
        var reached = false
        for _ in 0..<10 {
            remote.press(.down)
            sleep(1)
            if focusedChip() != nil { reached = true; break }
        }
        XCTAssertTrue(reached)
        let nostalgia = app.buttons["tv.tag-chip-80s-nostalgia"]
        for _ in 0..<5 where !nostalgia.hasFocus {
            remote.press(.right)
            sleep(1)
        }
        XCTAssertTrue(nostalgia.hasFocus)
        remote.press(.select)
        let pill = app.buttons["tv.movies.activeTagFilter"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        XCTAssertEqual(pill.label, "Tag: '80s nostalgia")
        XCTAssertTrue(element("tv.movies.summary").label.hasPrefix("5 movies"), element("tv.movies.summary").label)
        XCTAssertFalse(app.buttons["tv.movie.dream-a-little-dream-1989"].exists, "low-confidence movie excluded")
    }

    /// (2) Episode page shows synopsis + tag chips inside "Movie Discussed"; a chip routes to Movies.
    func testEpisodePageShowsSynopsisInsideMovieDiscussed() {
        app.launchArguments += ["-MRTOpenEpisode", "Buzzsprout-19913482"]
        app.launch()
        XCTAssertTrue(element("tv.screen.episode").waitForExistence(timeout: 30))
        let card = element("tv.episode.movieDiscussed")
        for _ in 0..<8 where !card.exists {
            remote.press(.down)
            sleep(1)
        }
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Movie Discussed card on the episode page")
        attach("tv-episode-page-movie-discussed-top")
        XCTAssertTrue(app.staticTexts["Movie Discussed"].exists)
        XCTAssertTrue(app.buttons["tv.episode.movieDiscussed.movie"].exists, "movie row")
        XCTAssertTrue(element("tv.episode.movieSynopsis.text").label.contains("Oklahoma"))
        XCTAssertEqual(tagChips.allElementsBoundByIndex.map(\.label),
                       ["Coming of age", "Teen drama", "Class conflict", "'80s nostalgia", "Ensemble cast"])
        var reached = false
        for _ in 0..<8 {
            if focusedChip() != nil { reached = true; break }
            remote.press(.down)
            sleep(1)
        }
        if !reached {
            for _ in 0..<5 where focusedChip() == nil { remote.press(.right); sleep(1) }
            reached = focusedChip() != nil
        }
        XCTAssertTrue(reached, "a tag chip in Movie Discussed takes focus")
        attach("tv-episode-page-movie-discussed-synopsis")
        remote.press(.select)
        XCTAssertTrue(element("tv.screen.movies").waitForExistence(timeout: 10))
        let pill = app.buttons["tv.movies.activeTagFilter"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        XCTAssertTrue(pill.label.hasPrefix("Tag: "), pill.label)
    }

    /// (3) A low-confidence movie (Deadly Games) hides the Synopsis card cleanly.
    func testLowConfidenceMovieHidesSynopsis() {
        app.launchArguments += ["-MRTOpenMovie", "deadly-games-1989"]
        app.launch()
        XCTAssertTrue(element("tv.screen.movie").waitForExistence(timeout: 20))
        XCTAssertEqual(element("tv.movie.title").label, "Deadly Games")
        XCTAssertTrue(element("tv.related").waitForExistence(timeout: 10))
        XCTAssertFalse(element("tv.movie.synopsis").exists, "no Synopsis card for a low-confidence entry")
        XCTAssertFalse(app.staticTexts["Synopsis"].exists)
        XCTAssertEqual(tagChips.count, 0)
        attach("tv-movie-page-low-confidence-no-synopsis")

        app.terminate()
        app.launchArguments = ["-MRTUITest", "-MRTOpenEpisode", "Buzzsprout-12096558"]
        app.launch()
        XCTAssertTrue(element("tv.screen.episode").waitForExistence(timeout: 30))
        let card = element("tv.episode.movieDiscussed")
        for _ in 0..<8 where !card.exists {
            remote.press(.down)
            sleep(1)
        }
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertFalse(element("tv.episode.movieSynopsis.text").exists, "low-confidence: plain movie row only")
        XCTAssertEqual(tagChips.count, 0)
        attach("tv-episode-page-low-confidence")
    }
}
