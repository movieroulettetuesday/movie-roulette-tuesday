import XCTest
import UIKit
@testable import MovieRouletteTuesday
@testable import MRTCore

final class WidgetSupportTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private let catalog = MovieCatalog(
        categories: [
            RouletteCategory(id: "a", name: "A", colorHex: "#111111", movieIds: ["m1", "m2"]),
            RouletteCategory(id: "b", name: "B", colorHex: "#222222", movieIds: ["m3"]),
            RouletteCategory(id: "empty", name: "Empty", colorHex: "#333333")
        ],
        movies: [
            Movie(id: "m1", title: "One", year: 2000, genre: "G", categories: ["a"]),
            Movie(id: "m2", title: "Two", year: 2001, genre: "G", categories: ["a"]),
            Movie(id: "m3", title: "Three", year: 2002, genre: "G", categories: ["b"])
        ]
    )

    func testStableHashKnownValues() {
        XCTAssertEqual(SpinOfTheDay.stableHash(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(SpinOfTheDay.stableHash("a"), 0xaf63_dc4c_8601_ec8c)
    }

    func testDayKey() {
        let date = Date(timeIntervalSince1970: 1_791_460_800) // 2026-10-08 12:00 UTC
        XCTAssertEqual(SpinOfTheDay.dayKey(for: date, calendar: utc), "2026-10-08")
    }

    func testSameDaySamePickAndValidMembership() throws {
        let morning = Date(timeIntervalSince1970: 1_791_417_600 + 60)       // 00:01 UTC
        let night = Date(timeIntervalSince1970: 1_791_417_600 + 86_340)     // 23:59 UTC
        let a = try XCTUnwrap(SpinOfTheDay.pick(for: morning, in: catalog, calendar: utc))
        let b = try XCTUnwrap(SpinOfTheDay.pick(for: night, in: catalog, calendar: utc))
        XCTAssertEqual(a, b)
        if let category = a.category, category.id != "empty" {
            XCTAssertTrue(category.movieIds.contains(a.movie.id))
        }
    }

    func testPickVariesAcrossDays() {
        let start = Date(timeIntervalSince1970: 1_791_460_800)
        let ids = Set((0..<60).compactMap {
            SpinOfTheDay.pick(for: start.addingTimeInterval(Double($0) * 86_400), in: catalog, calendar: utc)?.movie.id
        })
        XCTAssertEqual(ids, ["m1", "m2", "m3"])
    }

    func testEmptyCatalogGivesNil() {
        XCTAssertNil(SpinOfTheDay.pick(for: Date(), in: MovieCatalog(categories: [], movies: [])))
    }

    func testNextRefreshIsNextMidnight() {
        let date = Date(timeIntervalSince1970: 1_791_460_800)
        XCTAssertEqual(SpinOfTheDay.nextRefresh(after: date, calendar: utc),
                       Date(timeIntervalSince1970: 1_791_504_000))
    }

    func testLatestEpisodeByDate() {
        let older = PodcastEpisode(guid: "1", title: "Old", pubDate: Date(timeIntervalSince1970: 100))
        let newer = PodcastEpisode(guid: "2", title: "New", pubDate: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(WidgetSnapshot.latest(in: [older, newer])?.guid, "2")
        XCTAssertNil(WidgetSnapshot.latest(in: []))
    }

    func testSnapshotStoreRoundTripAndChangeDetection() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WidgetSnapshotStore(fileURL: dir.appendingPathComponent(WidgetSnapshotStore.fileName))
        XCTAssertNil(store.load())

        let episode = WidgetSnapshot.EpisodeInfo(guid: "Buzzsprout-1", title: "The Outsiders", season: 4, episode: 34)
        XCTAssertTrue(try store.update { $0.latestEpisode = episode })
        XCTAssertEqual(store.load()?.latestEpisode, episode)
        XCTAssertEqual(store.load()?.latestEpisode?.seasonEpisodeLabel, "S4E34")
        XCTAssertFalse(try store.update { $0.latestEpisode = episode }, "unchanged data should not rewrite")

        let spin = WidgetSnapshot.SpinInfo(movieId: "m1", title: "One", year: 2000, categoryName: "A",
                                           colorHex: "#111111", timestamp: Date(timeIntervalSince1970: 5))
        XCTAssertTrue(try store.update { $0.lastSpin = spin })
        XCTAssertEqual(store.load()?.latestEpisode, episode, "updates merge, not replace")
        XCTAssertEqual(store.load()?.lastSpin, spin)

        try Data("junk".utf8).write(to: store.fileURL)
        XCTAssertNil(store.load())
    }

    func testTimelineScheduleSpansSevenDaysAtLocalMidnight() {
        // 2026-10-08 12:00:00 UTC
        let noon = Date(timeIntervalSince1970: 1_791_460_800)
        let schedule = SpinOfTheDay.timelineSchedule(from: noon, calendar: utc)
        XCTAssertEqual(schedule.dates.count, 7)
        XCTAssertEqual(schedule.dates[0], noon)
        // Next 6 entries are exact UTC midnights (2026-10-09 .. 2026-10-14 00:00 UTC)
        let oct9Midnight = Date(timeIntervalSince1970: 1_791_504_000)
        for offset in 1..<7 {
            XCTAssertEqual(
                schedule.dates[offset],
                oct9Midnight.addingTimeInterval(Double(offset - 1) * 86_400),
                "day offset \(offset) should fall on local midnight"
            )
        }
        XCTAssertEqual(schedule.refreshAfter, oct9Midnight.addingTimeInterval(6 * 86_400))

        // days < 1 clamps to 1
        let clamped = SpinOfTheDay.timelineSchedule(from: noon, days: 0, calendar: utc)
        XCTAssertEqual(clamped.dates, [noon])
        XCTAssertEqual(clamped.refreshAfter, oct9Midnight)
    }

    func testTimelineScheduleProducesDistinctDayKeysAcrossWeek() throws {
        let noon = Date(timeIntervalSince1970: 1_791_460_800)
        let schedule = SpinOfTheDay.timelineSchedule(from: noon, calendar: utc)
        let picks = try schedule.dates.map { try XCTUnwrap(SpinOfTheDay.pick(for: $0, in: catalog, calendar: utc)) }
        XCTAssertEqual(picks.map(\.dayKey), [
            "2026-10-08", "2026-10-09", "2026-10-10", "2026-10-11",
            "2026-10-12", "2026-10-13", "2026-10-14",
        ])
    }

    func testForegroundReloadGateReloadsOncePerDayAndOnFirstLaunch() {
        var gate = WidgetForegroundReloadGate()
        let morning = Date(timeIntervalSince1970: 1_791_417_600 + 3600) // 2026-10-08 01:00 UTC
        let evening = Date(timeIntervalSince1970: 1_791_417_600 + 72_000) // 2026-10-08 20:00 UTC
        let nextDay = Date(timeIntervalSince1970: 1_791_504_000 + 60) // 2026-10-09 00:01 UTC

        XCTAssertTrue(gate.shouldReload(at: morning, calendar: utc), "first foreground should reload")
        XCTAssertFalse(gate.shouldReload(at: evening, calendar: utc), "same-day foreground should not spam reloads")
        XCTAssertTrue(gate.shouldReload(at: nextDay, calendar: utc), "new local day should trigger a reload")
        XCTAssertFalse(gate.shouldReload(at: nextDay.addingTimeInterval(3600), calendar: utc))
    }

    func testWidgetExtensionAssetsStayWithinWidgetKitPixelLimits() throws {
        // Verify the embedded widget extension's compiled Assets.car has properly scaled
        // wheel assets well below WidgetKit's per-family image area limits.
        guard let plugInsURL = Bundle.main.builtInPlugInsURL else {
            XCTFail("Missing PlugIns directory in host app bundle")
            return
        }
        let appexURL = plugInsURL.appendingPathComponent("MovieRouletteTuesdayWidgetExtension.appex")
        let widgetBundle = try XCTUnwrap(Bundle(url: appexURL), "Widget extension should be embedded in app")
        XCTAssertNotNil(widgetBundle.url(forResource: "movies", withExtension: "json"), "Widget bundle must contain fallback movies.json")

        let checks: [(name: String, limitForScale: (CGFloat) -> Int)] = [
            ("WheelA", { $0 >= 3 ? 420 : ($0 >= 2 ? 320 : 160) }),
            ("WheelANoLabels", { $0 >= 3 ? 360 : ($0 >= 2 ? 240 : 120) }),
            ("WheelAAccessory", { $0 >= 3 ? 132 : ($0 >= 2 ? 88 : 44) }),
        ]
        for check in checks {
            let image = try XCTUnwrap(
                UIImage(named: check.name, in: widgetBundle, compatibleWith: nil),
                "Missing widget asset \(check.name)"
            )
            let limit = check.limitForScale(image.scale)
            let pxW = Int((image.size.width * image.scale).rounded())
            let pxH = Int((image.size.height * image.scale).rounded())
            XCTAssertGreaterThan(pxW, 0)
            XCTAssertLessThanOrEqual(pxW, limit, "\(check.name) width \(pxW)px exceeds \(limit)px at \(image.scale)x")
            XCTAssertLessThanOrEqual(pxH, limit, "\(check.name) height \(pxH)px exceeds \(limit)px at \(image.scale)x")
        }
    }
}
