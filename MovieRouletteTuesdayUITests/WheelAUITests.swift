import XCTest

/// Wheel A (1.3), forced on with `-MRTWheelA` (DEBUG only; it becomes the default on Jan 2, 2027):
/// one spin lands, the ball is drawn in the landed pocket, and VoiceOver's wheel element and the
/// status line name that category.
final class WheelAUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-MRTNoSplash", "-MRTStartTab", "roulette", "-MRTWheelA", "-MRTAutoSpin", "1"]
        app.launch()
    }

    func testSpinLandsTheBallAndVoiceOverNamesTheCategory() {
        let status = app.staticTexts["roulette-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        // Idle wheel, before the auto spin (~3 s after launch).
        if status.label != "Spinning…" { saveShot("idle") }
        // The Wheel A status copy while the ball runs (the auto spin starts ~3 s after launch),
        // then "Slowing down…" once the ball leaves the track at 4.20 s.
        expectation(for: NSPredicate(format: "label == 'Spinning…'"), evaluatedWith: status)
        waitForExpectations(timeout: 15)
        saveShot("spinning")
        expectation(for: NSPredicate(format: "label == 'Slowing down…'"), evaluatedWith: status)
        waitForExpectations(timeout: 8)

        // The spin ends with the reveal sheet; close it to read the wheel again.
        let share = app.buttons["reveal-share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 30), "reveal after the spin")
        // Swiping the sheet's navigation bar doesn't move the sheet, so drag its grabber down.
        let grabber = app.descendants(matching: .any).matching(identifier: "Sheet Grabber").firstMatch
        for _ in 0..<3 where share.exists {
            if grabber.exists {
                let start = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 900)),
                            withVelocity: .fast, thenHoldForDuration: 0)
            } else {
                let start = share.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.0))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 900)),
                            withVelocity: .fast, thenHoldForDuration: 0)
            }
            _ = share.waitForNonExistence(timeout: 3)
        }
        XCTAssertFalse(share.exists, "reveal closed")

        let pocket = app.descendants(matching: .any)["wheel-a-ball-pocket"]
        XCTAssertTrue(pocket.waitForExistence(timeout: 5), "ball seated in a pocket")
        let category = pocket.label
        XCTAssertFalse(category.isEmpty)

        let wheel = app.descendants(matching: .any)["roulette-wheel"]
        XCTAssertTrue(wheel.exists)
        XCTAssertEqual(wheel.label, "Roulette wheel")
        XCTAssertEqual(wheel.value as? String, "Landed on \(category)")
        // The status line says the same (a rare Infamous Jackpot shows its notice instead).
        XCTAssertTrue(["Landed on \(category)", "Infamous Jackpot!"].contains(status.label), status.label)
        saveShot("landed")
    }

    /// Screenshots for the visual check against the mockup, when `TEST_RUNNER_MRT_SHOT_DIR` is set.
    private func saveShot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["MRT_SHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent("wheel-a-\(name).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
