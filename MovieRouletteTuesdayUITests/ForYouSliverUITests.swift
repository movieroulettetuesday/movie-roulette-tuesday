import XCTest

/// 1.3 check (Matthew: "yes, check and fix only where it shows"): after "Not for Me"
/// removes a tile from the For You shelf, the row must not keep a scroll offset
/// that leaves a partial poster (a sliver) at its leading edge. The leftmost tile
/// must sit at the row's padded edge, where the first tile started before.
final class ForYouSliverUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-MRTUITest", "-MRTNoSplash", "-MRTMockCommunity", "-MRTStartTab", "movies"]
        app.launch()
    }

    /// For You tiles in the first shelf row, left to right (offscreen ones included).
    private func rowTiles() -> [XCUIElement] {
        let predicate = NSPredicate(format: "identifier BEGINSWITH 'foryou-' AND NOT (identifier BEGINSWITH 'foryou-page') AND identifier != 'foryou-see-all'")
        let all = app.descendants(matching: .any).matching(predicate).allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty }
        guard let top = all.map(\.frame.minY).min() else { return [] }
        return all.filter { abs($0.frame.minY - top) < 2 }.sorted { $0.frame.minX < $1.frame.minX }
    }

    private func attachScreen(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    private func notForMe(_ tile: XCUIElement) {
        let id = tile.identifier
        tile.press(forDuration: 1.0)
        let button = app.buttons["Not for Me"]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "context menu Not for Me")
        button.tap()
        let gone = NSPredicate(format: "exists == false")
        let removed = XCTNSPredicateExpectation(predicate: gone, object: app.descendants(matching: .any).matching(identifier: id).firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [removed], timeout: 8), .completed, "\(id) leaves the shelf")
        // Let the removal spring settle before measuring.
        print("MRT-SLIVER removed \(id)")
        Thread.sleep(forTimeInterval: 1.5)
    }

    private func assertNoLeadingSliver(edge x0: CGFloat, removed id: String, _ step: String) {
        let tiles = rowTiles()
        attachScreen(step)
        guard let first = tiles.first else { return XCTFail("\(step): shelf is empty") }
        let summary = tiles.prefix(4).map { "\($0.identifier)@\(Int($0.frame.minX))" }.joined(separator: " ")
        print("MRT-SLIVER \(step) edge=\(x0) tiles=\(summary)")
        XCTAssertNotEqual(first.identifier, id, "\(step): the removed tile is gone (\(summary))")
        XCTAssertEqual(first.frame.minX, x0, accuracy: 1.5, "\(step): leftmost tile at the padded edge, no sliver (\(summary))")
        XCTAssertTrue(first.isHittable, "\(step): leftmost tile fully on screen")
    }

    func testNotForMeLeavesNoLeadingSliver() {
        XCTAssertTrue(app.buttons["foryou-see-all"].waitForExistence(timeout: 15), "For You shelf")
        Thread.sleep(forTimeInterval: 2)
        var tiles = rowTiles()
        XCTAssertGreaterThanOrEqual(tiles.count, 3, "enough For You tiles to test")
        let x0 = tiles[0].frame.minX
        attachScreen("before")

        // 1. Remove the first tile: the second takes its place at the edge.
        let removedFirst = tiles[0].identifier
        notForMe(tiles[0])
        assertNoLeadingSliver(edge: x0, removed: removedFirst, "after-first")

        // 2. Remove the second tile: the first stays put.
        tiles = rowTiles()
        let removedSecond = tiles[1].identifier
        notForMe(tiles[1])
        assertNoLeadingSliver(edge: x0, removed: removedSecond, "after-second")

        // 3. Scroll the row, scroll back to the start, then remove the first tile again.
        tiles = rowTiles()
        XCTAssertGreaterThanOrEqual(tiles.count, 2, "tiles left to scroll")
        guard let grab = tiles.first(where: { $0.isHittable }) else { return XCTFail("no hittable tile to swipe") }
        grab.swipeLeft()
        Thread.sleep(forTimeInterval: 1.0)
        for _ in 0..<3 {
            guard let t = rowTiles().first(where: { $0.isHittable }) else { break }
            t.swipeRight()
            Thread.sleep(forTimeInterval: 0.6)
        }
        tiles = rowTiles()
        print("MRT-SLIVER scrolled-back tiles=\(tiles.prefix(4).map { "\($0.identifier)@\(Int($0.frame.minX))" }.joined(separator: " "))")
        guard let head = tiles.first else { return XCTFail("shelf empty after scrolling") }
        XCTAssertEqual(head.frame.minX, x0, accuracy: 1.5, "row back at its start")
        let removedAgain = head.identifier
        notForMe(head)
        assertNoLeadingSliver(edge: x0, removed: removedAgain, "after-scrolled")
    }
}
