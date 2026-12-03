import XCTest

/// Holiday 1.1.1: pins the date with `-MRTHolidayDate` (DEBUG only) and checks the
/// Settings > Holidays switches, the once-per-season icon offer, and that spinning still works.
final class HolidayUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ extra: [String]) {
        app.launchArguments = ["-MRTNoSplash", "-MRTStartTab", "roulette", "-MRTHolidayDate", "2026-12-15"] + extra
        app.launch()
    }

    /// Taps the switch and waits for its value to change. On iPad the first tap can land before
    /// the row is hittable and is dropped, so retry once instead of reading the value immediately.
    private func toggle(_ sw: XCUIElement, to value: String) {
        for _ in 0..<3 {
            sw.switches.firstMatch.exists ? sw.switches.firstMatch.tap() : sw.tap()
            let changed = NSPredicate(format: "value == %@", value)
            let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: changed, object: sw)], timeout: 3)
            if result == .completed { return }
        }
        XCTAssertEqual(sw.value as? String, value)
    }

    func testHolidaySettingsAndSpinInSeason() {
        launch(["-MRTAutoSpin", "1"])
        let status = app.staticTexts["roulette-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        let landed = NSPredicate(format: "label BEGINSWITH 'Spinning' OR label BEGINSWITH 'Slowing' OR label BEGINSWITH 'Last landed'")
        expectation(for: landed, evaluatedWith: status)
        waitForExpectations(timeout: 20)

        app.buttons["Settings"].firstMatch.tap()
        let theme = app.switches["settings-holiday-theme"]
        XCTAssertTrue(theme.waitForExistence(timeout: 5))
        XCTAssertEqual(theme.value as? String, "1")
        XCTAssertTrue(app.switches["settings-holiday-icon"].exists)
        toggle(theme, to: "0")
        toggle(theme, to: "1")
    }

    func testIconOfferShowsOncePerSeason() {
        launch(["-MRTHolidayOffer", "-holiday.iconOfferedYear", "0"])
        let offer = app.alerts["Try the holiday app icon?"]
        XCTAssertTrue(offer.waitForExistence(timeout: 15))
        offer.buttons["Not Now"].tap()
        XCTAssertFalse(offer.exists)

        app.terminate()
        launch(["-MRTHolidayOffer"])
        XCTAssertTrue(app.staticTexts["roulette-status"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.alerts["Try the holiday app icon?"].waitForExistence(timeout: 3))
    }
}
