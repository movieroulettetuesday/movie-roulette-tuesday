import XCTest

/// 1.3 Spin options on Apple TV, driven with the Siri Remote: the Spin options pill
/// under Spin, the panel with every switch off by default, toggling with Select,
/// Include rewatches following Spin for me, the active-options indicator, and
/// Spin for me landing on a "Picked for you" result with the Classic wheel and Wheel A.
final class TVSpinOptionsUITests: XCTestCase {
    private let spinTimeout: TimeInterval = 40
    private var app: XCUIApplication!
    private var remote: XCUIRemote { XCUIRemote.shared }

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ extra: [String] = []) {
        app.launchArguments = ["-MRTUITest"] + extra
        app.launch()
    }

    private var spin: XCUIElement { app.buttons["tv.spin"] }
    private var optionsButton: XCUIElement { app.buttons["tv.spinOptionsButton"] }
    private var spinAgain: XCUIElement { app.buttons["tv.spinAgain"] }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func waitForFocus(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let focused = NSPredicate(format: "exists == true AND hasFocus == true")
        return XCTWaiter().wait(for: [expectation(for: focused, evaluatedWith: element)], timeout: timeout) == .completed
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Move focus down from Spin to the Spin options pill and open it.
    private func openSpinOptions() {
        XCTAssertTrue(waitForFocus(spin, timeout: 30), "Spin has default focus")
        XCTAssertTrue(optionsButton.waitForExistence(timeout: 5), "Spin options pill under Spin")
        XCTAssertEqual(optionsButton.label, "Spin options")
        remote.press(.down)
        XCTAssertTrue(waitForFocus(optionsButton), "Down moves focus to Spin options")
        remote.press(.select)
        XCTAssertTrue(el("tv.spinOptions").waitForExistence(timeout: 5), "Spin options panel opens")
    }

    func test1OpenToggleAndRemember() {
        launch()
        XCTAssertFalse(el("tv.spinOptionsActive").exists, "no indicator while every option is off")
        attachScreenshot("tv-spin-options-entry")
        openSpinOptions()

        let sfm = el("tv.spinOptions.spinForMe")
        let rewatch = el("tv.spinOptions.rewatches")
        let services = el("tv.spinOptions.services")
        XCTAssertTrue(sfm.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForFocus(sfm), "Spin for me row is focused when the panel opens")
        XCTAssertEqual(sfm.value as? String, "Off", "Spin for me is off by default")
        XCTAssertEqual(rewatch.value as? String, "Off")
        XCTAssertFalse(rewatch.isEnabled, "Include rewatches needs Spin for me")
        XCTAssertTrue(app.staticTexts["Lands on categories you like"].exists)
        XCTAssertTrue(app.staticTexts["Adds your 4- and 5-star movies"].exists)
        XCTAssertTrue(app.staticTexts["A classic spin stays the default and stays fair. These options are remembered until you turn them off."].exists)
        // Fresh UI-test launch: no services picked, so Only my services is off with the hint.
        XCTAssertTrue(app.staticTexts["Pick your services in Settings › Personalization first"].exists)
        XCTAssertEqual(services.value as? String, "Off")
        attachScreenshot("tv-spin-options-panel-default")

        remote.press(.select)
        XCTAssertEqual(sfm.value as? String, "On")
        XCTAssertTrue(rewatch.isEnabled)
        remote.press(.down)
        XCTAssertTrue(waitForFocus(rewatch))
        remote.press(.select)
        XCTAssertEqual(rewatch.value as? String, "On")
        attachScreenshot("tv-spin-options-panel-on")

        remote.press(.menu)
        XCTAssertFalse(el("tv.spinOptions").waitForExistence(timeout: 2), "Menu closes the panel")
        XCTAssertTrue(waitForFocus(optionsButton), "focus returns to the Spin options pill")
        XCTAssertTrue(el("tv.spinOptionsActive").waitForExistence(timeout: 5), "indicator shows the options that are on")
        attachScreenshot("tv-spin-options-active")

        // Remembered when the panel opens again; Done closes it.
        remote.press(.select)
        XCTAssertTrue(sfm.waitForExistence(timeout: 5))
        XCTAssertEqual(sfm.value as? String, "On")
        XCTAssertEqual(rewatch.value as? String, "On")
        let done = app.buttons["tv.spinOptions.done"]
        remote.press(.down)
        remote.press(.down)
        XCTAssertTrue(waitForFocus(done), "Down reaches Done (disabled Only my services is skipped)")
        remote.press(.select)
        XCTAssertFalse(el("tv.spinOptions").waitForExistence(timeout: 2), "Done closes the panel")
    }

    private func spinForMeResult(wheelA: Bool) {
        launch((wheelA ? ["-MRTWheelA"] : []) + ["-MRTSpinOptions", "spinForMe"])
        XCTAssertTrue(waitForFocus(spin, timeout: 30))
        XCTAssertTrue(el("tv.spinOptionsActive").waitForExistence(timeout: 5), "Spin for me shows in the indicator")
        remote.press(.select)
        XCTAssertTrue(spinAgain.waitForExistence(timeout: spinTimeout), "result appears after a Spin for me spin")
        XCTAssertTrue(waitForFocus(spinAgain), "Spin Again is focused on the result")
        XCTAssertTrue(el("tv.reveal.pickedForYou").waitForExistence(timeout: 5), "Spin for me result shows Picked for you")
        attachScreenshot(wheelA ? "tv-spin-for-me-result-wheel-a" : "tv-spin-for-me-result")

        // Spin Again keeps Spin for me.
        remote.press(.select)
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: gone, evaluatedWith: spinAgain)], timeout: 5), .completed)
        XCTAssertTrue(spinAgain.waitForExistence(timeout: spinTimeout))
        XCTAssertTrue(el("tv.reveal.pickedForYou").waitForExistence(timeout: 5))

        remote.press(.menu)
        XCTAssertTrue(waitForFocus(spin), "Menu returns to the wheel with Spin focused")
    }

    func test2SpinForMeClassicWheel() { spinForMeResult(wheelA: false) }
    func test3SpinForMeWheelA() { spinForMeResult(wheelA: true) }

    /// Options reachable during the result flow: opening and closing from home keeps Play/Pause spinning.
    func test4PlayPauseStillSpinsWithOptionsOn() {
        launch(["-MRTSpinOptions", "spinForMe"])
        XCTAssertTrue(waitForFocus(spin, timeout: 30))
        remote.press(.playPause)
        XCTAssertTrue(spinAgain.waitForExistence(timeout: spinTimeout))
        XCTAssertTrue(el("tv.reveal.pickedForYou").exists)
    }
}
