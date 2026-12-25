import XCTest
import MRTCore
@testable import MovieRouletteTuesdayWatch

final class WatchComplicationsAndSyncTests: XCTestCase {

    func testWatchPayloadRoundTrips() throws {
        let now = Date(timeIntervalSince1970: 1_767_300_000)
        let spin = SpinResult(id: UUID(), movieId: "jaws-1975", categoryId: "cat-1", timestamp: now)
        let payload = WatchSyncPayload(
            sentAt: now,
            spinResults: [spin],
            personalEntries: [
                "jaws-1975": PersonalMovieEntry(halfStars: 10, status: .watched, updatedAt: now),
            ],
            clearedPersonalMovieIds: ["removed-id": now]
        )

        let dict = try payload.encodedDictionary()
        let decoded = try XCTUnwrap(WatchSyncPayload.decode(from: dict))
        XCTAssertEqual(decoded.spinResults, [spin])
        XCTAssertEqual(decoded.personalEntries["jaws-1975"]?.halfStars, 10)
        XCTAssertEqual(decoded.clearedPersonalMovieIds["removed-id"], now)
    }

    @MainActor
    func testWatchStoresAndSyncManagerMergeBidirectionally() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrt-watch-sync-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let historyStore = SpinHistoryFileStore(fileURL: tempDir.appendingPathComponent("spins.json"))
        let personalFileStore = PersonalRatingsFileStore(fileURL: tempDir.appendingPathComponent("ratings.json"))

        let catalogStore = WatchCatalogStore(
            localSource: BundleCatalogSource(resourceName: "movies"),
            refresher: nil,
            historyStore: historyStore
        )
        await catalogStore.loadInitial()
        let personalStore = WatchPersonalRatingsStore(fileStore: personalFileStore)

        let movieA = try XCTUnwrap(catalogStore.movies.first)
        let movieB = try XCTUnwrap(catalogStore.movies.dropFirst().first)
        let categoryA = try XCTUnwrap(catalogStore.categories.first)

        // Local Watch changes: spin + watchlist add.
        let t1 = Date(timeIntervalSince1970: 1_767_300_000)
        personalStore.toggleWatchlist(for: movieA.id)
        XCTAssertEqual(personalStore.status(for: movieA.id), .wantToWatch)

        var localEchoCount = 0
        catalogStore.onLocalChange = { localEchoCount += 1 }
        personalStore.onLocalChange = { localEchoCount += 1 }

        // Incoming payload from iPhone with a spin and another watchlist movie.
        let iphoneSpin = SpinResult(movieId: movieB.id, categoryId: categoryA.id, timestamp: t1)
        let incoming = WatchSyncPayload(
            sentAt: t1,
            spinResults: [iphoneSpin],
            personalEntries: [
                movieB.id: PersonalMovieEntry(halfStars: nil, status: .wantToWatch, updatedAt: t1),
            ]
        )

        let manager = WatchSyncManager.shared
        manager.start(catalogStore: catalogStore, personalStore: personalStore)
        localEchoCount = 0
        catalogStore.onLocalChange = { localEchoCount += 1 }
        personalStore.onLocalChange = { localEchoCount += 1 }

        let changed = manager.applyIncomingPayload(incoming)
        XCTAssertTrue(changed)
        XCTAssertEqual(localEchoCount, 0)
        XCTAssertEqual(catalogStore.allSpins, [iphoneSpin])
        XCTAssertEqual(catalogStore.recentSpins.first?.movieId, movieB.id)
        XCTAssertTrue(personalStore.watchlistMovieIDs.contains(movieA.id))
        XCTAssertTrue(personalStore.watchlistMovieIDs.contains(movieB.id))

        // Outgoing payload contains merged state.
        let outgoing = manager.currentPayload()
        XCTAssertEqual(outgoing.spinResults, [iphoneSpin])
        XCTAssertEqual(outgoing.personalEntries[movieA.id]?.status, .wantToWatch)
        XCTAssertEqual(outgoing.personalEntries[movieB.id]?.status, .wantToWatch)
    }

    @MainActor
    func testWatchComplicationTimelineMatchesBundledCatalogSpinOfTheDay() async throws {
        let catalogStore = WatchCatalogStore(
            localSource: BundleCatalogSource(resourceName: "movies"),
            refresher: nil,
            historyStore: nil
        )
        await catalogStore.loadInitial()
        let catalog = try XCTUnwrap(catalogStore.catalog)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 17, hour: 9, minute: 0)))

        let expectedPick = try XCTUnwrap(SpinOfTheDay.pick(for: now, in: catalog, calendar: calendar))
        let schedule = WatchComplicationTimeline.buildSpinOfTheDaySchedule(
            from: now,
            catalog: catalog,
            days: 5,
            calendar: calendar
        )

        XCTAssertEqual(schedule.entries.count, 5)
        XCTAssertEqual(schedule.entries[0].movieId, expectedPick.movie.id)
        XCTAssertEqual(schedule.entries[0].movieTitle, expectedPick.movie.title)
        XCTAssertEqual(schedule.entries[0].deepLinkURL, DeepLink.movie(id: expectedPick.movie.id).url)
        XCTAssertEqual(WatchComplicationTimeline.quickSpinURL, DeepLink.spin.url)
    }
}
