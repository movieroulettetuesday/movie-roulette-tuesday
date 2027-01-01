import XCTest

/// Runs every App Intent through the DEBUG `perform()` harness and screenshots the result.
final class UsabilityIntentsUITests: XCTestCase {
    private let intents: [(name: String, discoverable: Bool, openApp: Bool)] = [
        ("SpinMovieRouletteIntent", true, false),
        ("SpinControlIntent", false, true),
        ("OpenSpunMovieIntent", false, true),
        ("OpenMovieIntent", true, true),
        ("LatestEpisodeIntent", true, false),
        ("OpenEpisodesTabIntent", false, true),
        ("ListenInPodcastsIntent", false, true),
        ("ShowWatchlistIntent", true, false),
        ("AddToWatchlistIntent", true, false),
        ("MarkWatchedIntent", true, false),
        ("WhereToWatchIntent", true, false),
        ("OpenOnProviderIntent", true, true),
        ("FindMovieIntent", true, false),
        ("FindEpisodeIntent", true, false),
        ("OpenFoundEpisodeIntent", false, true),
        ("WhatShouldIWatchIntent", true, false),
    ]

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    func testEveryIntentPerformsItsAction() {
        // Warm the episode cache so Latest Episode and Find Episode have data.
        let warm = XCUIApplication()
        warm.launchArguments = ["-MRTNoSplash", "-MRTMockCommunity", "-MRTUITest", "-MRTStartTab", "episodes"]
        warm.launch()
        _ = warm.descendants(matching: .any)["episode-row"].firstMatch.waitForExistence(timeout: 45)
        warm.terminate()

        var index = 50
        for intent in intents {
            let app = XCUIApplication()
            app.launchArguments = [
                "-MRTNoSplash", "-MRTMockCommunity", "-MRTUITest",
                "-MRTRunIntent", intent.name,
            ]
            app.launch()
            let result = app.descendants(matching: .any)["intent-result"].firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 25), "\(intent.name) harness result")
            let summary = result.label
            let did = app.descendants(matching: .any)["intent-did-action"].firstMatch.label
            let mode = app.descendants(matching: .any)["intent-mode"].firstMatch.label
            let disc = app.descendants(matching: .any)["intent-discoverable"].firstMatch.label
            XCTAssertEqual(mode, intent.openApp ? "openAppWhenRun=true" : "openAppWhenRun=false", intent.name)
            XCTAssertEqual(disc, intent.discoverable ? "discoverable=true" : "discoverable=false", intent.name)
            XCTAssertEqual(did, "didAction=true", "\(intent.name) should do its action, not only open the app. Result: \(summary)")
            XCTAssertFalse(summary.isEmpty, intent.name)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = String(format: "u-%02d-intent-%@-%@-%@", index, intent.name, Usability.deviceTag, Usability.modeTag)
            shot.lifetime = .keepAlways
            add(shot)
            index += 1
            app.terminate()
        }
    }
}
