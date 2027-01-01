import XCTest

/// End-to-end usability flows. Screenshots are XCTAttachments named u-*.
final class UsabilityPassUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .portrait
        }
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
    }

    func testOnboardingWelcomeAndSkipPath() {
        app.launchArguments = ["-MRTNoSplash", "-MRTMockCommunity", "-MRTUITest", "-MRTOnboarding", "-MRTFreshInstall"]
        app.launch()
        let spin = app.buttons["onboarding-spin"]
        XCTAssertTrue(spin.waitForExistence(timeout: 15), "first launch shows onboarding")
        Usability.shot(app, self, area: "onboarding", index: 1)
        Usability.assertTapTarget(spin, name: "onboarding-spin")
        app.buttons["onboarding-personalize"].tap()
        XCTAssertTrue(app.buttons["onboarding-skip"].waitForExistence(timeout: 5))
        Usability.shot(app, self, area: "onboarding-picks", index: 2)
        app.buttons["onboarding-skip"].tap()
        XCTAssertTrue(Usability.element(app, "roulette-wheel").waitForExistence(timeout: 10))
    }

    func testRouletteSpinHistoryAndPickForMe() {
        Usability.launch(app, tab: "roulette", extra: ["-MRTSuggestionGate", "available", "-MRTSuggestionMovie", "the-devils-rain-1975"])
        let wheel = Usability.element(app, "roulette-wheel")
        XCTAssertTrue(wheel.waitForExistence(timeout: 15))
        Usability.shot(app, self, area: "roulette", index: 3)
        Usability.assertTapTarget(app.buttons["hub-spin-button"], name: "hub-spin")
        Usability.assertTapTarget(app.buttons["what-should-i-watch-button"], name: "pick-for-me")

        // Two-word labels wrap; one-word labels stay on one line.
        let love = app.staticTexts["Love\nHurts"]
        let dark = app.staticTexts["Dark\nComedy"]
        let horror = app.staticTexts["Horror"]
        let scifi = app.staticTexts["Sci-Fi"]
        XCTAssertTrue(love.waitForExistence(timeout: 5) || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Love'")).firstMatch.exists,
                      "Love Hurts label")
        XCTAssertTrue(dark.exists || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Dark'")).firstMatch.exists,
                      "Dark Comedy label")
        XCTAssertTrue(horror.exists, "Horror stays one line")
        XCTAssertTrue(scifi.exists, "Sci-Fi stays one line")
        XCTAssertFalse(app.staticTexts["Love Hurts"].exists, "Love Hurts should wrap onto two lines")
        XCTAssertFalse(app.staticTexts["Dark Comedy"].exists, "Dark Comedy should wrap onto two lines")

        app.buttons["hub-spin-button"].tap()
        // Let the spin finish on its own so the reveal sheet can be dismissed.
        let status = Usability.element(app, "roulette-status")
        let deadline = Date().addingTimeInterval(25)
        while Date() < deadline, status.label.localizedCaseInsensitiveContains("Spinning") {
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        Usability.shot(app, self, area: "roulette-spin", index: 4)
        if app.buttons["Sheet Grabber"].waitForExistence(timeout: 2) {
            app.swipeDown()
        }
        if Usability.element(app, "reveal-movie-page").exists {
            app.swipeDown()
        }

        app.buttons["Spin History"].tap()
        let historyTitle = app.staticTexts["Spin History"]
        XCTAssertTrue(historyTitle.waitForExistence(timeout: 6) || app.buttons["Done"].waitForExistence(timeout: 2), "Spin History opens")
        Usability.shot(app, self, area: "spin-history", index: 5)
        if app.buttons["Done"].exists {
            app.buttons["Done"].tap()
        } else {
            app.swipeDown()
        }

        let pick = app.buttons["what-should-i-watch-button"]
        if pick.waitForExistence(timeout: 3) {
            pick.tap()
            XCTAssertTrue(Usability.element(app, "suggestion-card").waitForExistence(timeout: 10)
                          || Usability.element(app, "suggestion-fallback").waitForExistence(timeout: 2))
            Usability.shot(app, self, area: "pick-for-me", index: 6)
        }
    }

    func testMoviesSearchFiltersAndDetail() {
        Usability.launch(app, tab: "movies")
        XCTAssertTrue(Usability.element(app, "movies-count").waitForExistence(timeout: 15)
                      || app.staticTexts["Movies"].waitForExistence(timeout: 5))
        Usability.shot(app, self, area: "movies", index: 7)

        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 4) { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Outsiders")
        XCTAssertTrue(app.staticTexts["The Outsiders"].waitForExistence(timeout: 8))
        Usability.shot(app, self, area: "movies-search", index: 8)
        app.staticTexts["The Outsiders"].tap()
        XCTAssertTrue(Usability.element(app, "movie-page").waitForExistence(timeout: 8))
        XCTAssertEqual(Usability.element(app, "movie-page-title").label, "The Outsiders")
        Usability.shot(app, self, area: "movie-detail", index: 9)

        let tag = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tag-chip-'")).firstMatch
        if tag.waitForExistence(timeout: 4) {
            tag.tap()
            XCTAssertTrue(Usability.element(app, "active-tag-filter-chip").waitForExistence(timeout: 6))
            Usability.shot(app, self, area: "tag-filter", index: 10)
        }
    }

    func testNaturalLanguageSearchStub() {
        app.launchArguments = Usability.launchArguments(tab: "movies", extra: ["-MRTNLSearchGate", "available"])
        app.launchEnvironment["MRT_NL_STUBS"] = #"{"free 80s horror I haven't watched":{"genre":"Horror","yearMin":1980,"yearMax":1989,"freeOnly":true,"watched":"unwatched"}}"#
        app.launch()
        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 6) { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("free 80s horror I haven't watched")
        let chip = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'nl-chip-'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 8), "NL search produces filter chips")
        Usability.shot(app, self, area: "nl-search", index: 11)
    }

    func testEpisodesDetailDinnerPollAndPlayer() {
        Usability.launch(app, tab: "episodes")
        let row = Usability.element(app, "episode-row")
        XCTAssertTrue(row.waitForExistence(timeout: 45), "episodes load")
        Usability.shot(app, self, area: "episodes", index: 12)
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.4)).tap()
        XCTAssertTrue(Usability.element(app, "episode-detail").waitForExistence(timeout: 10))
        Usability.shot(app, self, area: "episode-detail", index: 13)
        if Usability.element(app, "episode-dinner-card").waitForExistence(timeout: 4) {
            Usability.shot(app, self, area: "dinner", index: 14)
        }
        app.swipeUp()
        Usability.shot(app, self, area: "episode-poll", index: 15)

        let play = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'episode-play-'")).firstMatch
        if play.waitForExistence(timeout: 4) {
            play.tap()
            XCTAssertTrue(Usability.element(app, "episode-mini-player").waitForExistence(timeout: 10))
            Usability.shot(app, self, area: "mini-player", index: 16)
            Usability.assertTapTarget(Usability.element(app, "mini-player-play-pause"), name: "mini-play-pause")
            Usability.element(app, "mini-player-open").tap()
            XCTAssertTrue(Usability.element(app, "now-playing-play-pause").waitForExistence(timeout: 6))
            Usability.shot(app, self, area: "now-playing", index: 17)
            if Usability.element(app, "now-playing-speed").exists {
                Usability.element(app, "now-playing-speed").tap()
                Usability.shot(app, self, area: "player-speed", index: 18)
            }
            Usability.element(app, "now-playing-play-pause").tap()
            Usability.element(app, "now-playing-close").tap()
        }
    }

    func testPlayEpisodeFromMoviePage() {
        Usability.launch(app, tab: "movies", extra: ["-MRTOpenMovie", "the-outsiders-1983"])
        XCTAssertTrue(Usability.element(app, "movie-page").waitForExistence(timeout: 15))
        let play = app.buttons["movie-play-episode"]
        if play.waitForExistence(timeout: 8) {
            Usability.assertTapTarget(play, name: "play-episode")
            play.tap()
            XCTAssertTrue(Usability.element(app, "episode-mini-player").waitForExistence(timeout: 12))
            Usability.shot(app, self, area: "play-episode", index: 19)
        } else {
            Usability.shot(app, self, area: "movie-no-play", index: 19)
        }
    }

    func testStatsEmptyThenPopulated() {
        Usability.launch(app, tab: "stats")
        XCTAssertTrue(Usability.element(app, "stats-tab").waitForExistence(timeout: 12))
        Usability.shot(app, self, area: "stats-empty", index: 20)
        app.terminate()

        Usability.launch(app, tab: "roulette")
        XCTAssertTrue(app.buttons["hub-spin-button"].waitForExistence(timeout: 12))
        app.buttons["hub-spin-button"].tap()
        _ = Usability.element(app, "roulette-status").waitForExistence(timeout: 20)
        Usability.openTab(app, "Stats")
        XCTAssertTrue(Usability.element(app, "stats-kpis").waitForExistence(timeout: 8))
        Usability.shot(app, self, area: "stats-populated", index: 21)
    }

    func testSuggestMailAndSettingsSheets() {
        Usability.launch(app, tab: "movies")
        XCTAssertTrue(app.staticTexts["Movies"].waitForExistence(timeout: 12) || Usability.element(app, "movies-count").waitForExistence(timeout: 8))
        if app.buttons["suggest-movie-row"].waitForExistence(timeout: 3) {
            app.buttons["suggest-movie-row"].tap()
        } else if app.buttons["Suggest a movie"].waitForExistence(timeout: 2) {
            app.buttons["Suggest a movie"].tap()
        }
        if Usability.element(app, "suggest-title").waitForExistence(timeout: 4) {
            Usability.shot(app, self, area: "suggest", index: 22)
            app.swipeDown()
        }

        Usability.launch(app, tab: "roulette")
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 6))
        Usability.shot(app, self, area: "settings", index: 23)
        if app.buttons["settings-mail"].waitForExistence(timeout: 3) {
            app.buttons["settings-mail"].tap()
            XCTAssertTrue(Usability.element(app, "mail-message").waitForExistence(timeout: 5))
            Usability.shot(app, self, area: "listener-mail", index: 24)
            // Read-only: do not send.
            XCTAssertTrue(app.buttons["mail-send"].exists)
        }
    }

    func testDeepLinksOpenMovieEpisodeAndSpin() {
        Usability.launch(app, tab: "roulette")
        XCTAssertTrue(Usability.element(app, "roulette-wheel").waitForExistence(timeout: 12))
        app.open(URL(string: "mrt://movie/the-devils-rain-1975")!)
        XCTAssertTrue(Usability.element(app, "movie-page-title").waitForExistence(timeout: 10))
        XCTAssertEqual(Usability.element(app, "movie-page-title").label, "The Devil's Rain")
        Usability.shot(app, self, area: "deeplink-movie", index: 25)

        app.open(URL(string: "mrt://episodes")!)
        XCTAssertTrue(Usability.element(app, "episode-row").waitForExistence(timeout: 20))
        Usability.shot(app, self, area: "deeplink-episodes", index: 26)

        app.open(URL(string: "mrt://spin")!)
        XCTAssertTrue(Usability.element(app, "roulette-wheel").waitForExistence(timeout: 8))
        Usability.shot(app, self, area: "deeplink-spin", index: 27)
    }

    func testBundledCatalogLoadsForOfflineFallback() {
        Usability.launch(app, tab: "movies")
        XCTAssertTrue(Usability.element(app, "movies-count").waitForExistence(timeout: 15)
                      || app.cells.firstMatch.waitForExistence(timeout: 8)
                      || app.staticTexts["The Outsiders"].waitForExistence(timeout: 8)
                      || app.searchFields.firstMatch.waitForExistence(timeout: 8),
                      "catalog is available from the bundled copy")
        Usability.shot(app, self, area: "catalog-fallback", index: 28)
    }

    func testMainControlsMeetFortyFourPointTargets() {
        Usability.launch(app, tab: "roulette")
        XCTAssertTrue(app.buttons["hub-spin-button"].waitForExistence(timeout: 12))
        Usability.assertTapTarget(app.buttons["hub-spin-button"], name: "Spin hub")
        Usability.assertTapTarget(app.buttons["what-should-i-watch-button"], name: "Pick for Me")
        Usability.shot(app, self, area: "tap-targets-roulette", index: 29)

        Usability.openTab(app, "Movies")
        let chip = app.buttons["chip-my-services"]
        if chip.waitForExistence(timeout: 8) {
            Usability.assertTapTarget(chip, name: "On my services")
        }
        Usability.shot(app, self, area: "tap-targets-movies", index: 30)
    }

    func testIPadRotationKeepsRouletteAndMovies() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad rotation")
        Usability.launch(app, tab: "roulette")
        XCTAssertTrue(Usability.element(app, "roulette-wheel").waitForExistence(timeout: 12))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(Usability.element(app, "roulette-wheel").waitForExistence(timeout: 6))
        Usability.shot(app, self, area: "roulette-landscape", index: 31)
        Usability.openTab(app, "Movies")
        Usability.shot(app, self, area: "movies-landscape", index: 32)
        XCUIDevice.shared.orientation = .portrait
        Usability.shot(app, self, area: "movies-portrait", index: 33)
    }
}
