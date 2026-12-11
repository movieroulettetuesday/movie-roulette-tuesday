import XCTest

/// Share from the reveal (1.3 Wheel A card): the Share button opens the system share sheet in both
/// appearances. The card itself is checked pixel by pixel in `ShareCardTests`; this proves the
/// reveal → render → share sheet path. Screenshots go to `TEST_RUNNER_MRT_SHOT_DIR` when set.
final class ShareCardUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testShareOpensTheShareSheetInLight() { runShare(style: "Light") }
    func testShareOpensTheShareSheetInDark() { runShare(style: "Dark") }

    private func runShare(style: String) {
        XCUIDevice.shared.appearance = style == "Dark" ? .dark : .light
        let app = XCUIApplication()
        app.launchArguments = [
            "-MRTNoSplash", "-MRTMockCommunity", "-MRTUITest",
            "-MRTRevealMovie", "the-outsiders-1983",
            "-AppleInterfaceStyle", style,
            "-settings.appearance", style.lowercased(),
        ]
        app.launch()

        let share = app.buttons["reveal-share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 15), "reveal sheet with Share")
        XCTAssertTrue(share.isEnabled, "Share is enabled once the card is rendered")
        saveShot(app, "reveal-\(style.lowercased())")
        share.tap()

        // The system share sheet (out of process): its Copy action or the activity list appears.
        let sheet = app.descendants(matching: .any)["ActivityListView"].firstMatch
        let copy = app.buttons["Copy"].firstMatch
        let up = sheet.waitForExistence(timeout: 12) || copy.waitForExistence(timeout: 4)
        XCTAssertTrue(up, "share sheet opened")
        sleep(2)
        saveShot(app, "share-sheet-\(style.lowercased())")
    }

    private func saveShot(_ app: XCUIApplication, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["MRT_SHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name).png")
        try? FileManager.default.createDirectory(at: URL(fileURLWithPath: dir), withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
