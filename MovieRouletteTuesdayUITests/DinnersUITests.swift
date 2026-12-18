import XCTest

/// 1.3 "What We Had for Dinner" (Option A) on the episode page.
final class DinnersUITests: XCTestCase {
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

    private func any(_ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-MRTNoSplash", "-MRTMockCommunity", "-MRTUITest", "-MRTStartTab", "episodes"]
        app.launch()
        XCTAssertTrue(any("episode-row").waitForExistence(timeout: 45), "episodes loaded")
    }

    /// Opens an episode by its SxEyy label through the Episodes search field.
    private func openEpisode(_ query: String) {
        let field = app.searchFields.firstMatch
        if !field.waitForExistence(timeout: 8) || !field.isHittable {
            app.swipeDown()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 10), "search field")
        field.tap()
        field.typeText(query)
        let row = any("episode-row")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(query) episode found")
        row.tap()
        XCTAssertTrue(any("episode-detail").waitForExistence(timeout: 10), "episode page opens")
    }

    private func header(_ title: String) -> XCUIElement {
        app.staticTexts[title].firstMatch
    }

    /// Scrolls until the element exists, a few swipes at most.
    @discardableResult
    private func reveal(_ element: XCUIElement) -> Bool {
        for _ in 0..<4 where !element.exists {
            app.swipeUp()
        }
        return element.exists
    }

    private func saveShot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["MRT_DINNERS_SHOT_DIR"], !dir.isEmpty {
            let prefix = ProcessInfo.processInfo.environment["MRT_DINNERS_SHOT_PREFIX"] ?? ""
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(prefix)\(name).png")
            try? FileManager.default.createDirectory(at: URL(fileURLWithPath: dir), withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: url)
        }
    }

    /// Dismisses the search keyboard (on iPad it covers the lower half of the screen).
    private func dismissKeyboard() {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return }
        let search = keyboard.buttons.matching(NSPredicate(format: "label ==[c] 'search'")).firstMatch
        if search.exists, search.isHittable {
            search.tap()
        } else {
            // iPad floating/docked keyboard: tap a neutral spot in the detail pane.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.66, dy: 0.12)).tap()
        }
        _ = keyboard.waitForNonExistence(timeout: 5)
        if keyboard.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.66, dy: 0.12)).tap()
            _ = keyboard.waitForNonExistence(timeout: 5)
        }
    }

    /// Drags the episode page vertically by 'points' (positive = content moves up).
    private func dragPage(points: CGFloat) {
        let detail = any("episode-detail")
        let frame = detail.exists ? detail.frame : app.frame
        let startY = frame.midY + points / 2
        let endY = frame.midY - points / 2
        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - app.frame.minX, dy: startY - app.frame.minY))
        let end = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - app.frame.minX, dy: endY - app.frame.minY))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// Scrolls the episode page in small steps until 'anchor' sits near
    /// 'targetFraction' of the screen height, so screenshots show the section
    /// in context (About above, Movie Discussed below).
    private func frameForShot(anchor: XCUIElement, targetFraction: CGFloat) {
        dismissKeyboard()
        let height = app.frame.height
        for _ in 0..<8 {
            guard anchor.exists else { app.swipeUp(); continue }
            let delta = anchor.frame.minY - height * targetFraction
            if abs(delta) < 40 { break }
            let step = max(-height * 0.35, min(height * 0.35, delta))
            dragPage(points: step)
        }
        dismissKeyboard()
    }

    /// (1) S1E13 The Grave: mains + sides + dessert, card between About and Movie Discussed.
    func testDinnerWithMainSidesAndDessertBetweenAboutAndMovieDiscussed() {
        launch()
        openEpisode("S1E13")

        let dinnerTitle = header("What We Had for Dinner")
        XCTAssertTrue(reveal(dinnerTitle), "dinner heading is shown")
        let card = any("episode-dinner-card")
        XCTAssertTrue(card.waitForExistence(timeout: 5), "dinner card is shown")

        let main = any("episode-dinner-row-main")
        let sides = any("episode-dinner-row-sides")
        let dessert = any("episode-dinner-row-dessert")
        XCTAssertTrue(main.exists, "Main row")
        XCTAssertTrue(sides.exists, "Sides row")
        XCTAssertTrue(dessert.exists, "Dessert row")
        XCTAssertEqual(main.label, "Main: Roast")
        XCTAssertEqual(sides.label, "Sides: Garlic bread")
        XCTAssertEqual(dessert.label, "Dessert: Ice cream")

        let about = header("About")
        let movie = header("Movie Discussed")
        XCTAssertTrue(about.exists, "About heading")
        XCTAssertTrue(reveal(movie), "Movie Discussed heading")
        XCTAssertLessThan(about.frame.minY, dinnerTitle.frame.minY, "About is above the dinner heading")
        XCTAssertLessThan(dinnerTitle.frame.minY, movie.frame.minY, "Dinner heading is above Movie Discussed")
        XCTAssertLessThan(dessert.frame.maxY, movie.frame.minY, "Dinner card ends before Movie Discussed")

        frameForShot(anchor: dinnerTitle, targetFraction: 0.40)
        XCTAssertTrue(dinnerTitle.isHittable, "dinner heading is fully visible for the screenshot")
        saveShot("dinner-full")
    }

    /// (2a) S4E34 The Outsiders: main + sides, no dessert -> Dessert row omitted.
    func testDinnerWithoutDessertOmitsDessertRow() {
        launch()
        openEpisode("S4E34")

        let dinnerTitle = header("What We Had for Dinner")
        XCTAssertTrue(reveal(dinnerTitle), "dinner heading is shown")
        XCTAssertTrue(any("episode-dinner-row-main").exists, "Main row")
        XCTAssertTrue(any("episode-dinner-row-sides").exists, "Sides row")
        XCTAssertFalse(any("episode-dinner-row-dessert").exists, "empty Dessert row is omitted")
        XCTAssertEqual(any("episode-dinner-row-main").label, "Main: Pasta and meat sauce")
        XCTAssertEqual(any("episode-dinner-row-sides").label,
                       "Sides: Salad and garlic bread, Pumpkin muffins with a caramel drizzle")
        reveal(header("Movie Discussed"))
        frameForShot(anchor: dinnerTitle, targetFraction: 0.40)
        saveShot("dinner-no-dessert")
    }

    /// (2b) S1E08 The Banshees of Inisherin: main only -> Sides and Dessert rows omitted.
    func testDinnerWithMainOnlyOmitsSidesAndDessertRows() {
        launch()
        openEpisode("S1E08")

        let dinnerTitle = header("What We Had for Dinner")
        XCTAssertTrue(reveal(dinnerTitle), "dinner heading is shown")
        XCTAssertTrue(any("episode-dinner-row-main").exists, "Main row")
        XCTAssertEqual(any("episode-dinner-row-main").label, "Main: Pasta")
        XCTAssertFalse(any("episode-dinner-row-sides").exists, "empty Sides row is omitted")
        XCTAssertFalse(any("episode-dinner-row-dessert").exists, "empty Dessert row is omitted")
        reveal(header("Movie Discussed"))
        frameForShot(anchor: dinnerTitle, targetFraction: 0.45)
        saveShot("dinner-main-only")
    }

    /// (3) Hidden dinners: S3E45 (not_found) and S1E02 (found, all lists empty).
    func testNotFoundAndEmptyDinnerHideCardCompletely() {
        for query in ["S3E45", "S1E02"] {
            launch()
            openEpisode(query)
            let movie = header("Movie Discussed")
            XCTAssertTrue(reveal(movie), "\(query): Movie Discussed heading")
            XCTAssertFalse(header("What We Had for Dinner").exists, "\(query): no dinner heading")
            XCTAssertFalse(any("episode-dinner-card").exists, "\(query): no dinner card")
            for kind in ["main", "sides", "dessert"] {
                XCTAssertFalse(any("episode-dinner-row-\(kind)").exists, "\(query): no \(kind) row")
            }
            frameForShot(anchor: header("About"), targetFraction: 0.40)
            saveShot("dinner-hidden-\(query.lowercased())")
            app.terminate()
        }
    }
}
