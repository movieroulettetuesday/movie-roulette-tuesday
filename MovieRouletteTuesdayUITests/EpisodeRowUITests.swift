import XCTest

/// Episode list rows: the middle of the row opens the episode page, and only
/// the Play chip starts playback.
final class EpisodeRowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-MRTNoSplash", "-MRTMockCommunity", "-MRTUITest", "-MRTStartTab", "episodes"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["episode-row"].firstMatch.waitForExistence(timeout: 45),
                      "episodes loaded")
    }

    func testTappingRowCenterOpensEpisodeWithoutStartingPlayback() {
        launch()
        let row = app.descendants(matching: .any)["episode-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "episode row")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        XCTAssertTrue(app.descendants(matching: .any)["episode-detail"].firstMatch.waitForExistence(timeout: 10),
                      "tapping the middle of the row opens the episode page")
        XCTAssertFalse(app.descendants(matching: .any)["episode-mini-player"].firstMatch.waitForExistence(timeout: 2),
                       "tapping the row must not start playback")
    }

    func testTappingPlayStartsPlayback() {
        launch()
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Play episode")).firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 10), "Play chip on an episode row")
        play.tap()

        XCTAssertTrue(app.descendants(matching: .any)["episode-mini-player"].firstMatch.waitForExistence(timeout: 12),
                      "tapping Play starts playback")
        XCTAssertFalse(app.descendants(matching: .any)["episode-detail"].firstMatch.exists,
                       "Play must not open the episode page")
    }
}
