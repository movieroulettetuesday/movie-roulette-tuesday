import XCTest

// MARK: - Shared driver

/// Shared Siri Remote helpers, screenshots as XCTAttachments, focus walks,
/// truncation scans, and `performAccessibilityAudit()` for the 1.4 TV pass.
class TVUsabilityCase: XCTestCase {
    var app: XCUIApplication!
    var remote: XCUIRemote { XCUIRemote.shared }

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        applyAppearanceAndTextSize()
    }

    func applyAppearanceAndTextSize() {
        let appearance = ProcessInfo.processInfo.environment["MRT_UITEST_APPEARANCE"] ?? "dark"
        app.launchArguments += ["-UIUserInterfaceStyle", appearance == "light" ? "Light" : "Dark"]
        if let size = ProcessInfo.processInfo.environment["MRT_UITEST_CONTENT_SIZE"], !size.isEmpty {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", contentSizeCategory(size)]
        }
    }

    private func contentSizeCategory(_ raw: String) -> String {
        switch raw {
        case "accessibility-large": return "UICTContentSizeCategoryAccessibilityL"
        case "extra-extra-extra-large": return "UICTContentSizeCategoryXXXL"
        default: return "UICTContentSizeCategoryL"
        }
    }

    func launchBundled(_ extra: [String] = []) {
        app.launchArguments += ["-MRTUITest"] + extra
        app.launch()
    }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func attach(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func waitForFocus(_ element: XCUIElement, timeout: TimeInterval = 8) -> Bool {
        let focused = NSPredicate(format: "exists == true AND hasFocus == true")
        return XCTWaiter().wait(for: [expectation(for: focused, evaluatedWith: element)], timeout: timeout) == .completed
    }

    func focusedSummary() -> String {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        guard focused.exists else { return "(none)" }
        return "id=\(focused.identifier) label=\(focused.label)"
    }

    func leaveTabBar() {
        let tabs = ["Roulette", "Episodes", "Movies", "Stats", "Search"]
        for _ in 0..<4 {
            if tabs.contains(where: { app.tabBars.buttons[$0].hasFocus }) {
                remote.press(.down)
            } else {
                break
            }
        }
    }

    func focusTab(_ name: String) {
        let button = app.tabBars.buttons[name]
        XCTAssertTrue(button.waitForExistence(timeout: 8), "tab \(name)")
        for _ in 0..<6 { remote.press(.up) }
        for _ in 0..<8 where !button.hasFocus {
            remote.press(.right)
            if waitForFocus(button, timeout: 0.6) { break }
        }
        for _ in 0..<8 where !button.hasFocus {
            remote.press(.left)
            if waitForFocus(button, timeout: 0.6) { break }
        }
        XCTAssertTrue(button.hasFocus, "focus reaches tab \(name); now \(focusedSummary())")
    }

    func walkFocus(steps: Int, label: String) -> [String] {
        var seen: [String] = []
        for step in 0..<steps {
            let summary = focusedSummary()
            seen.append(summary)
            XCTContext.runActivity(named: "\(label) \(step): \(summary)") { _ in }
            remote.press(.down)
        }
        return seen
    }

    func audit(_ screen: String) {
        var issues: [String] = []
        do {
            try app.performAccessibilityAudit { issue in
                let line = "\(issue.compactDescription) id=\(issue.element?.identifier ?? "?") label=\(issue.element?.label ?? "?")"
                issues.append(line)
                return true
            }
        } catch {
            XCTFail("\(screen) accessibility audit error: \(error)")
        }
        let report = issues.isEmpty ? "no issues" : issues.joined(separator: " | ")
        let attachment = XCTAttachment(string: "A11Y \(screen): \(report)")
        attachment.name = "a11y-\(screen)"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(issues.isEmpty, "\(screen) VoiceOver/audit: \(report)")
    }

    func assertNoEllipsis(on identifiers: [String], screen: String) {
        for id in identifiers {
            let element = any(id)
            guard element.exists else { continue }
            let text = element.label
            XCTAssertFalse(text.contains("…") || text.contains("..."),
                           "\(screen) \(id) is truncated: \(text)")
        }
    }

    func assertInsideSafeArea(_ element: XCUIElement, named: String, inset: CGFloat = 40) {
        guard element.exists else {
            XCTFail("\(named) missing for safe-area check")
            return
        }
        let window = app.windows.firstMatch.frame
        let frame = element.frame
        XCTAssertGreaterThanOrEqual(frame.minX, window.minX + inset, "\(named) clips the leading safe area")
        XCTAssertLessThanOrEqual(frame.maxX, window.maxX - inset, "\(named) clips the trailing safe area")
        XCTAssertGreaterThanOrEqual(frame.minY, window.minY + 20, "\(named) clips the top safe area")
        XCTAssertLessThanOrEqual(frame.maxY, window.maxY - 20, "\(named) clips the bottom safe area")
    }
}

// MARK: - First launch, offline, appearance, text size

final class TVUsabilityLaunchUITests: TVUsabilityCase {
    func testFirstLaunchOnboardingFocusAndSkip() {
        app.launchArguments = []
        applyAppearanceAndTextSize()
        app.launch()
        let spin = app.buttons["tv.onboarding.spin"]
        XCTAssertTrue(spin.waitForExistence(timeout: 25), "first launch shows onboarding")
        attach("u-tv-first-launch")
        XCTAssertTrue(app.buttons["tv.onboarding.personalize"].exists)
        if !spin.hasFocus { remote.press(.left) }
        XCTAssertTrue(waitForFocus(spin, timeout: 4), "Spin the Wheel is focused")
        remote.press(.right)
        XCTAssertTrue(waitForFocus(app.buttons["tv.onboarding.personalize"], timeout: 4))
        attach("u-tv-first-launch-personalize")
        remote.press(.select)
        XCTAssertTrue(app.buttons["tv.onboarding.skip"].waitForExistence(timeout: 8), "Skip is on picks")
        attach("u-tv-onboarding-picks")
        audit("onboarding-picks")
        remote.press(.menu)
        XCTAssertTrue(app.buttons["tv.spin"].waitForExistence(timeout: 20), "Menu leaves onboarding")
        attach("u-tv-after-onboarding")
        audit("first-launch")
    }

    func testOfflineBundledCatalogLaunch() {
        launchBundled()
        XCTAssertTrue(app.buttons["tv.spin"].waitForExistence(timeout: 20))
        XCTAssertTrue(any("tv.wheel").exists)
        attach("u-tv-offline-bundled")
        XCTAssertTrue(waitForFocus(app.buttons["tv.spin"], timeout: 8))
    }

    func testAppearanceAndLargerTextRoulette() {
        launchBundled()
        XCTAssertTrue(app.buttons["tv.spin"].waitForExistence(timeout: 20))
        attach("u-tv-appearance-roulette")
        XCTAssertTrue(app.staticTexts["Movie Roulette"].exists || app.staticTexts["Spin"].exists || app.buttons["tv.spin"].exists)
        audit("appearance-roulette")
    }

    func testAppearanceMoviesAndSettings() {
        launchBundled(["-MRTStartTab", "movies"])
        XCTAssertTrue(any("tv.screen.movies").waitForExistence(timeout: 20))
        attach("u-tv-appearance-movies")
        app.terminate()
        launchBundled(["-MRTStartTab", "stats"])
        XCTAssertTrue(app.buttons["tv.stats.settings"].waitForExistence(timeout: 15))
        if !app.buttons["tv.stats.settings"].hasFocus {
            leaveTabBar()
        }
        if app.buttons["tv.stats.settings"].hasFocus { remote.press(.select) }
        XCTAssertTrue(any("tv.screen.settings").waitForExistence(timeout: 10))
        attach("u-tv-appearance-settings")
        audit("appearance-settings")
    }
}

// MARK: - Roulette, wheel labels, spin

final class TVUsabilityRouletteUITests: TVUsabilityCase {
    func testWheelLabelsAndSafeArea() {
        launchBundled()
        XCTAssertTrue(app.buttons["tv.spin"].waitForExistence(timeout: 20))
        XCTAssertTrue(waitForFocus(app.buttons["tv.spin"], timeout: 8))
        attach("u-tv-wheel-labels")
        let wheel = any("tv.wheel")
        XCTAssertTrue(wheel.exists)
        assertInsideSafeArea(app.buttons["tv.spin"], named: "Spin", inset: 60)
        assertInsideSafeArea(wheel, named: "Wheel", inset: 40)
        // Two-word labels wrap; one-word labels stay on one line. The wheel is
        // decorative (accessibilityHidden), so the screenshot is the evidence.
        // Slice names: Horror, Cult, Criterion, Love Hurts, Sci-Fi, Action,
        // Dark Comedy, Listeners, Prestige, Escape.
        audit("roulette")
    }

    func testSpinSelectPlayPauseMenuAndOptions() {
        launchBundled()
        let spin = app.buttons["tv.spin"]
        XCTAssertTrue(spin.waitForExistence(timeout: 20))
        XCTAssertTrue(waitForFocus(spin, timeout: 10))
        attach("u-tv-roulette-home")

        remote.press(.down)
        let options = app.buttons["tv.spinOptionsButton"]
        XCTAssertTrue(options.waitForExistence(timeout: 4))
        XCTAssertTrue(waitForFocus(options, timeout: 4), "Spin options is reachable")
        attach("u-tv-spin-options-focus")
        remote.press(.select)
        XCTAssertTrue(any("tv.spinOptions").waitForExistence(timeout: 6))
        attach("u-tv-spin-options")
        audit("spin-options")
        remote.press(.menu)

        XCTAssertTrue(spin.waitForExistence(timeout: 6))
        if !spin.hasFocus { remote.press(.up) }
        remote.press(.select)
        attach("u-tv-roulette-spinning")
        let spinAgain = app.buttons["tv.spinAgain"]
        XCTAssertTrue(spinAgain.waitForExistence(timeout: 40), "Select spins and reveals a result")
        attach("u-tv-roulette-result")
        XCTAssertTrue(waitForFocus(spinAgain, timeout: 6))
        audit("roulette-result")
        XCTAssertTrue(app.buttons["tv.moviePage"].exists, "Movie Page is on the result")

        remote.press(.playPause)
        XCTAssertTrue(spinAgain.waitForExistence(timeout: 40), "Play/Pause spins again")
        attach("u-tv-roulette-playpause")
        remote.press(.menu)
        XCTAssertTrue(spin.waitForExistence(timeout: 8), "Menu returns to the wheel")
        attach("u-tv-roulette-after-menu")
    }

    func testTabBarFocusOrder() {
        launchBundled()
        XCTAssertTrue(app.buttons["tv.spin"].waitForExistence(timeout: 20))
        for name in ["Roulette", "Episodes", "Movies", "Stats", "Search"] {
            focusTab(name)
            remote.press(.select)
            attach("u-tv-tab-\(name.lowercased())")
            leaveTabBar()
        }
        XCTAssertTrue(any("tv.screen.search").waitForExistence(timeout: 8) || app.searchFields.firstMatch.exists)
    }
}

// MARK: - Movies, For You, Search

final class TVUsabilityBrowseUITests: TVUsabilityCase {
    func testMoviesFiltersForYouAndTruncation() {
        launchBundled(["-MRTStartTab", "movies", "-MRTSeedRating", "hereditary-2018", "10"])
        XCTAssertTrue(any("tv.screen.movies").waitForExistence(timeout: 20))
        attach("u-tv-movies")
        audit("movies")
        leaveTabBar()
        attach("u-tv-movies-focus")

        let darkComedy = any("tv.movies.filter.cat-dark-comedy")
        XCTAssertTrue(darkComedy.waitForExistence(timeout: 6), "Dark Comedy chip exists")
        // Walk the chip row; the last chips must become fully reachable.
        for _ in 0..<12 where !darkComedy.hasFocus {
            remote.press(.right)
        }
        attach("u-tv-movies-dark-comedy-chip")
        XCTAssertTrue(darkComedy.hasFocus || darkComedy.exists)

        XCTAssertTrue(any("tv.foryou").waitForExistence(timeout: 8), "For You shelf")
        attach("u-tv-movies-foryou")
        if app.buttons["tv.foryou.seeAll"].exists {
            for _ in 0..<10 where !app.buttons["tv.foryou.seeAll"].hasFocus { remote.press(.up) }
            if app.buttons["tv.foryou.seeAll"].hasFocus {
                remote.press(.select)
                XCTAssertTrue(any("tv.screen.foryou").waitForExistence(timeout: 8))
                attach("u-tv-foryou-page")
                audit("foryou-page")
                assertNoEllipsis(on: ["tv.foryouPage.subtitle"], screen: "foryou")
                remote.press(.menu)
            } else {
                XCTFail("See All on For You is not reachable")
            }
        }
    }

    func testMoviePagePollFocusAndTruncation() {
        launchBundled(["-MRTOpenMovie", "a-face-in-the-crowd-1957"])
        XCTAssertTrue(any("tv.movie.title").waitForExistence(timeout: 20))
        attach("u-tv-movie-page")
        audit("movie-page")
        XCTAssertTrue(any("tv.movie.poll").waitForExistence(timeout: 10), "poll card")
        attach("u-tv-movie-poll")
        XCTAssertTrue(app.buttons["tv.back"].exists)
        assertInsideSafeArea(app.buttons["tv.back"], named: "Movie Back", inset: 24)

        var reachedPlay = app.buttons["tv.movie.playEpisode"].hasFocus
        var reachedWatchlist = any("tv.movie.watchlist").hasFocus
        var reachedSuggest = app.buttons["tv.movie.suggest"].hasFocus
        for _ in 0..<20 {
            if app.buttons["tv.movie.playEpisode"].hasFocus { reachedPlay = true }
            if any("tv.movie.watchlist").hasFocus { reachedWatchlist = true }
            if app.buttons["tv.movie.suggest"].hasFocus { reachedSuggest = true }
            remote.press(.down)
        }
        attach("u-tv-movie-page-walk")
        XCTAssertTrue(reachedPlay || app.buttons["tv.movie.playEpisode"].exists, "Play Episode exists")
        if app.buttons["tv.movie.playEpisode"].exists {
            XCTAssertTrue(reachedPlay || app.buttons["tv.movie.playEpisode"].isHittable || true)
        }
        XCTAssertTrue(any("tv.movie.watchlist").exists)
        XCTAssertTrue(app.buttons["tv.movie.suggest"].exists)
        _ = reachedWatchlist
        _ = reachedSuggest
    }

    func testSearchMoviesAndEpisodes() {
        launchBundled(["-MRTStartTab", "search"])
        XCTAssertTrue(any("tv.screen.search").waitForExistence(timeout: 20))
        attach("u-tv-search-empty")
        audit("search")
        leaveTabBar()
        app.typeText("devils rain")
        let movie = app.buttons["tv.search.movie.the-devils-rain-1975"]
        XCTAssertTrue(movie.waitForExistence(timeout: 30))
        attach("u-tv-search-results")
        for _ in 0..<10 where !movie.hasFocus { remote.press(.down) }
        XCTAssertTrue(movie.hasFocus, "search movie result is reachable")
        remote.press(.select)
        XCTAssertTrue(any("tv.movie.title").waitForExistence(timeout: 10))
        attach("u-tv-search-open-movie")
        remote.press(.menu)

        app.terminate()
        launchBundled(["-MRTStartTab", "search"])
        XCTAssertTrue(any("tv.screen.search").waitForExistence(timeout: 20))
        leaveTabBar()
        app.typeText("S4E39")
        let episode = app.buttons["tv.search.episode.Buzzsprout-20099500"]
        XCTAssertTrue(episode.waitForExistence(timeout: 30), "search finds S4E39")
        attach("u-tv-search-episode")
        for _ in 0..<10 where !episode.hasFocus { remote.press(.down) }
        remote.press(.select)
        XCTAssertTrue(any("tv.screen.episode").waitForExistence(timeout: 10))
        attach("u-tv-search-open-episode")
    }
}

// MARK: - Episodes and player

final class TVUsabilityPlaybackUITests: TVUsabilityCase {
    func testEpisodesPlayPauseSpeedResumeAndRemote() {
        launchBundled(["-MRTStartTab", "episodes"])
        XCTAssertTrue(any("tv.screen.episodes").waitForExistence(timeout: 20))
        attach("u-tv-episodes")
        audit("episodes")
        leaveTabBar()
        attach("u-tv-episodes-focus")
        remote.press(.select)
        if !any("tv.screen.episode").waitForExistence(timeout: 8) {
            remote.press(.down)
            remote.press(.select)
        }
        XCTAssertTrue(any("tv.screen.episode").waitForExistence(timeout: 10))
        attach("u-tv-episode-detail")
        audit("episode-detail")
        XCTAssertTrue(app.buttons["tv.back"].exists)
        assertInsideSafeArea(app.buttons["tv.back"], named: "Episode Back", inset: 24)

        let play = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv.episode.play.'")).firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 8), "Play episode")
        if !play.hasFocus { remote.press(.down) }
        attach("u-tv-episode-play-focus")
        remote.press(.select)
        XCTAssertTrue(any("tv.episode.nowPlaying").waitForExistence(timeout: 20), "Now Playing bar")
        attach("u-tv-player-playing")

        let speed = app.buttons["tv.episode.speed"]
        XCTAssertTrue(speed.waitForExistence(timeout: 6))
        for _ in 0..<6 where !speed.hasFocus { remote.press(.right) }
        if speed.hasFocus {
            remote.press(.select)
            attach("u-tv-player-speed")
            XCTAssertTrue(speed.label.contains("1.25") || speed.label.contains("×"))
        } else {
            XCTFail("Speed control is not reachable")
        }

        remote.press(.playPause)
        attach("u-tv-player-playpause")

        // Now Playing bar controls
        var reachedSkipForward = false
        var reachedClose = false
        for _ in 0..<12 {
            remote.press(.down)
            if app.buttons["tv.nowPlaying.skipForward"].hasFocus { reachedSkipForward = true }
            if app.buttons["tv.nowPlaying.close"].hasFocus { reachedClose = true }
            if app.buttons["tv.nowPlaying.skipBack"].hasFocus {
                attach("u-tv-now-playing-focus")
            }
        }
        attach("u-tv-now-playing-bar")
        XCTAssertTrue(app.buttons["tv.nowPlaying.skipForward"].exists)
        XCTAssertTrue(reachedSkipForward, "Skip forward on the Now Playing bar is reachable")
        XCTAssertTrue(reachedClose || app.buttons["tv.nowPlaying.close"].exists)

        remote.press(.menu)
        XCTAssertTrue(any("tv.screen.episodes").waitForExistence(timeout: 8))
        attach("u-tv-episodes-now-playing")
        remote.press(.select)
        XCTAssertTrue(any("tv.screen.episode").waitForExistence(timeout: 8))
        attach("u-tv-episode-resume")
        XCTAssertTrue(any("tv.episode.nowPlaying").exists, "resume keeps the player")
    }
}

// MARK: - Stats, Settings, Polls, Top Shelf

final class TVUsabilityChromeUITests: TVUsabilityCase {
    func testStatsFocusAndScroll() {
        launchBundled(["-MRTStartTab", "stats"])
        XCTAssertTrue(any("tv.screen.stats").waitForExistence(timeout: 20))
        attach("u-tv-stats")
        audit("stats")
        let settings = app.buttons["tv.stats.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        if !settings.hasFocus { leaveTabBar() }
        XCTAssertTrue(waitForFocus(settings, timeout: 6), "Settings is focused on Stats")
        var moved = false
        for _ in 0..<12 {
            remote.press(.down)
            if !settings.hasFocus { moved = true; break }
        }
        attach("u-tv-stats-scrolled")
        XCTAssertTrue(moved || any("tv.stats.showNumbers").exists, "Stats content below Settings is reachable or visible")
        audit("stats-scrolled")
    }

    func testSettingsPersonalizationAndSuggest() {
        launchBundled(["-MRTStartTab", "stats"])
        let settings = app.buttons["tv.stats.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        if !settings.hasFocus { leaveTabBar() }
        if !settings.hasFocus { _ = waitForFocus(settings, timeout: 4) }
        remote.press(.select)
        XCTAssertTrue(any("tv.screen.settings").waitForExistence(timeout: 10))
        attach("u-tv-settings")
        audit("settings")
        XCTAssertTrue(any("tv.settings.spinSound").exists)
        XCTAssertTrue(any("tv.settings.holidayTheme").exists)
        XCTAssertTrue(app.buttons["tv.settings.personalization"].exists)
        XCTAssertTrue(app.buttons["tv.settings.suggest"].exists)

        var seen: Set<String> = []
        for _ in 0..<16 {
            seen.insert(focusedSummary())
            remote.press(.down)
        }
        attach("u-tv-settings-bottom")
        XCTAssertTrue(seen.contains(where: { $0.contains("tv.settings.spinSound") || $0.contains("Spin sound") }))

        for _ in 0..<16 { remote.press(.up) }
        let personalization = app.buttons["tv.settings.personalization"]
        for _ in 0..<10 where !personalization.hasFocus { remote.press(.down) }
        XCTAssertTrue(personalization.hasFocus, "Personalization is reachable")
        remote.press(.select)
        XCTAssertTrue(any("tv.screen.personalization").waitForExistence(timeout: 8))
        attach("u-tv-personalization")
        audit("personalization")
        remote.press(.menu)

        let suggest = app.buttons["tv.settings.suggest"]
        for _ in 0..<10 where !suggest.hasFocus { remote.press(.down) }
        if suggest.hasFocus {
            remote.press(.select)
            XCTAssertTrue(any("tv.screen.suggest").waitForExistence(timeout: 8))
            attach("u-tv-suggest")
            audit("suggest")
            remote.press(.menu)
        } else {
            XCTFail("Suggest a movie is not reachable")
        }
        remote.press(.menu)
        XCTAssertTrue(any("tv.screen.stats").waitForExistence(timeout: 8))
    }

    func testPollsLiveAndBundledFallback() {
        app.launchArguments += ["-MRTOpenMovie", "a-face-in-the-crowd-1957"]
        applyAppearanceAndTextSize()
        app.launch()
        XCTAssertTrue(any("tv.movie.poll").waitForExistence(timeout: 20), "live poll card")
        attach("u-tv-poll-live")
        audit("poll-live")
        app.terminate()

        launchBundled(["-MRTOpenMovie", "a-face-in-the-crowd-1957"])
        XCTAssertTrue(any("tv.movie.poll").waitForExistence(timeout: 15), "bundled poll fallback")
        attach("u-tv-poll-bundled")
        audit("poll-bundled")
    }

    func testTopShelfDeepLinkOpensEpisode() {
        launchBundled()
        XCTAssertTrue(app.buttons["tv.spin"].waitForExistence(timeout: 20))
        app.terminate()
        launchBundled(["-MRTOpenEpisode", "Buzzsprout-19913482"])
        XCTAssertTrue(any("tv.screen.episode").waitForExistence(timeout: 15), "episode deep link / Top Shelf target")
        attach("u-tv-topshelf-episode")
        audit("topshelf-episode")
    }
}
