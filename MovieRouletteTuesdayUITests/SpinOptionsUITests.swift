import XCTest

/// 1.3 Spin options sheet: opens from the Roulette header, starts with every switch
/// off, Include rewatches follows Spin for me, the copy matches the spec, Done closes it,
/// and the idle hint follows Spin for me.
final class SpinOptionsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-MRTUITest", "-MRTNoSplash", "-MRTMockCommunity"]
        app.launch()
    }

    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    func testSpinOptionsSheetAndToggles() {
        let entry = app.buttons["spin-options"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15), "Spin options on the Roulette header")
        XCTAssertEqual(entry.label, "Spin options")
        entry.tap()

        XCTAssertTrue(app.navigationBars["Spin options"].waitForExistence(timeout: 5))
        let sfm = app.switches["spin-options-spin-for-me"]
        let rewatch = app.switches["spin-options-rewatches"]
        let services = app.switches["spin-options-services"]
        XCTAssertTrue(sfm.waitForExistence(timeout: 5))
        XCTAssertEqual(sfm.value as? String, "0", "Spin for me is off by default")
        XCTAssertEqual(rewatch.value as? String, "0")
        XCTAssertEqual(services.value as? String, "0")
        XCTAssertFalse(rewatch.isEnabled, "Include rewatches needs Spin for me")
        XCTAssertTrue(app.staticTexts["Lands on categories you like"].exists)
        XCTAssertTrue(app.staticTexts["Adds your 4- and 5-star movies"].exists)
        XCTAssertTrue(app.staticTexts["A classic spin stays the default and stays fair. These options are remembered until you turn them off."].exists)
        // UI tests start with no services picked: the switch is disabled with the hint.
        XCTAssertTrue(app.staticTexts["Pick your services in Settings › My services first"].exists)
        XCTAssertFalse(services.isEnabled)

        flip(sfm)
        XCTAssertEqual(sfm.value as? String, "1")
        XCTAssertTrue(rewatch.isEnabled)
        flip(rewatch)
        XCTAssertEqual(rewatch.value as? String, "1")

        app.buttons["spin-options-done"].tap()
        XCTAssertFalse(app.navigationBars["Spin options"].waitForExistence(timeout: 2))
        let status = app.staticTexts["roulette-status"]
        if status.exists, status.label.hasPrefix("Tap to spin") {
            XCTAssertEqual(status.label, "Tap to spin: Spin for me leans toward your taste.")
        }

        // Remembered when the sheet opens again.
        entry.tap()
        XCTAssertTrue(sfm.waitForExistence(timeout: 5))
        XCTAssertEqual(sfm.value as? String, "1")
        XCTAssertEqual(rewatch.value as? String, "1")
    }
}
