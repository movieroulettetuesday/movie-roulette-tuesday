import XCTest

/// Accessibility audit on every main screen, plus Dynamic Type smoke checks.
final class UsabilityA11yUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    func testAccessibilityAuditOnMainScreens() throws {
        Usability.launch(app, tab: "roulette")
        XCTAssertTrue(Usability.element(app, "roulette-wheel").waitForExistence(timeout: 15))
        try audit("roulette", index: 40)

        Usability.openTab(app, "Episodes")
        XCTAssertTrue(Usability.element(app, "episode-row").waitForExistence(timeout: 45))
        try audit("episodes", index: 41)

        Usability.openTab(app, "Movies")
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10) || app.staticTexts["Movies"].waitForExistence(timeout: 5))
        try audit("movies", index: 42)

        Usability.openTab(app, "Stats")
        XCTAssertTrue(Usability.element(app, "stats-tab").waitForExistence(timeout: 8))
        try audit("stats", index: 43)

        Usability.openTab(app, "Roulette")
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 6))
        try audit("settings", index: 44)
    }

    func testMovieAndEpisodeDetailAccessibilityAudit() throws {
        Usability.launch(app, tab: "movies", extra: ["-MRTOpenMovie", "the-outsiders-1983"])
        XCTAssertTrue(Usability.element(app, "movie-page").waitForExistence(timeout: 15))
        try audit("movie-detail", index: 45)

        Usability.launch(app, tab: "episodes")
        let row = Usability.element(app, "episode-row")
        XCTAssertTrue(row.waitForExistence(timeout: 45))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.4)).tap()
        XCTAssertTrue(Usability.element(app, "episode-detail").waitForExistence(timeout: 10))
        try audit("episode-detail", index: 46)
    }

    /// Brand-colored text must reach 4.5:1 on the light surfaces it sits on.
    /// Current main still uses the older teal and peach; this passes once the
    /// brand-color PR lands (`#297881` and `#A25D1E`).
    func testBrandColoredTextMeetsContrast() {
        app.launchArguments = ["-MRTNoSplash", "-MRTMockCommunity", "-MRTUITest", "-MRTBrandContrast"]
        app.launch()
        let summary = Usability.element(app, "brand-contrast-summary")
        XCTAssertTrue(summary.waitForExistence(timeout: 10), "brand contrast probe")
        Usability.shot(app, self, area: "brand-contrast", index: 39)
        let names = [
            "primary-on-surface", "primary-on-background", "primary-on-surfaceHigh",
            "secondary-on-surface", "secondary-on-background", "secondary-on-surfaceHigh",
            "onPrimary-on-primary",
        ]
        for name in names {
            let row = Usability.element(app, "brand-contrast-\(name)")
            XCTAssertTrue(row.waitForExistence(timeout: 3), name)
            let ratio = Double(row.value as? String ?? "") ?? 0
            XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(name) contrast \(ratio) is below 4.5:1")
        }
        XCTAssertEqual(summary.label, "brand-contrast-pass")
    }

    func testDynamicTypeKeepsPrimaryActionsReachable() {
        Usability.launch(app, tab: "roulette")
        XCTAssertTrue(app.buttons["hub-spin-button"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["what-should-i-watch-button"].exists)
        Usability.shot(app, self, area: "dynamic-type-roulette", index: 47)
        Usability.openTab(app, "Movies")
        Usability.shot(app, self, area: "dynamic-type-movies", index: 48)
        Usability.openTab(app, "Stats")
        Usability.shot(app, self, area: "dynamic-type-stats", index: 49)
    }

    private func audit(_ area: String, index: Int) throws {
        Usability.shot(app, self, area: "a11y-\(area)", index: index)
        try app.performAccessibilityAudit()
    }
}
