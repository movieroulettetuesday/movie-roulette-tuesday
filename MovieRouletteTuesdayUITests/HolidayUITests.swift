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
        theme.switches.firstMatch.exists ? theme.switches.firstMatch.tap() : theme.tap()
        XCTAssertEqual(theme.value as? String, "0")
        theme.switches.firstMatch.exists ? theme.switches.firstMatch.tap() : theme.tap()
        XCTAssertEqual(theme.value as? String, "1")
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
