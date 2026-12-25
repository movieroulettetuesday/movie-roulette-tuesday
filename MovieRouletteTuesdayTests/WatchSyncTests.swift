import XCTest
import MRTCore
@testable import MovieRouletteTuesday

final class WatchSyncTests: XCTestCase {

    // MARK: - Payload Encoding / Decoding

    func testPayloadRoundTripsThroughDataAndDictionary() throws {
        let t1 = Date(timeIntervalSince1970: 1_767_100_000)
        let t2 = Date(timeIntervalSince1970: 1_767_100_500)
        let spin1 = SpinResult(id: UUID(), movieId: "jaws-1975", categoryId: "cat-classics", timestamp: t1)
        let spin2 = SpinResult(id: UUID(), movieId: "the-thing-1982", categoryId: "cat-horror", timestamp: t2)

        let payload = WatchSyncPayload(
            sentAt: t2,
            spinResults: [spin1, spin2],
            personalEntries: [
                "jaws-1975": PersonalMovieEntry(halfStars: 9, status: .watched, updatedAt: t1),
                "the-thing-1982": PersonalMovieEntry(halfStars: nil, status: .wantToWatch, updatedAt: t2),
            ],
            clearedPersonalMovieIds: [
                "old-movie": t1,
            ]
        )

        let dict = try payload.encodedDictionary()
        let decoded = try XCTUnwrap(WatchSyncPayload.decode(from: dict))

        XCTAssertEqual(decoded.version, WatchSyncPayload.schemaVersion)
        XCTAssertEqual(decoded.spinResults, [spin1, spin2])
        XCTAssertEqual(decoded.personalEntries["jaws-1975"]?.halfStars, 9)
        XCTAssertEqual(decoded.personalEntries["jaws-1975"]?.status, .watched)
        XCTAssertEqual(decoded.personalEntries["the-thing-1982"]?.status, .wantToWatch)
        XCTAssertEqual(decoded.clearedPersonalMovieIds["old-movie"], t1)
    }

    func testDecodeFromDictionaryReturnsNilWhenKeyMissing() throws {
        let decoded = try WatchSyncPayload.decode(from: ["unrelated": "value"])
        XCTAssertNil(decoded)
    }

    func testPayloadCapsSpinResultsToMaxSyncedSpins() {
        let base = Date(timeIntervalSince1970: 1_767_000_000)
        let spins = (0..<(WatchSyncMerge.maxSyncedSpins + 35)).map { i in
            SpinResult(
                movieId: "movie-\(i)",
                categoryId: "cat-a",
                timestamp: base.addingTimeInterval(Double(i) * 10)
            )
        }
        let payload = WatchSyncPayload(spinResults: spins)
        XCTAssertEqual(payload.spinResults.count, WatchSyncMerge.maxSyncedSpins)
        XCTAssertEqual(payload.spinResults.first?.movieId, "movie-35")
        XCTAssertEqual(payload.spinResults.last?.movieId, "movie-\(WatchSyncMerge.maxSyncedSpins + 34)")
    }

    // MARK: - Spin History Merge

    func testMergeSpinLogPreservesOfflineSpinsFromBothDevices() {
        let t1 = Date(timeIntervalSince1970: 1_767_000_100)
        let t2 = Date(timeIntervalSince1970: 1_767_000_200)
        let t3 = Date(timeIntervalSince1970: 1_767_000_300)

        let shared = SpinResult(id: UUID(), movieId: "jaws-1975", categoryId: "cat-a", timestamp: t1)
        let iphoneOffline = SpinResult(id: UUID(), movieId: "alien-1979", categoryId: "cat-b", timestamp: t2)
        let watchOffline = SpinResult(id: UUID(), movieId: "the-thing-1982", categoryId: "cat-b", timestamp: t3)

        let localArchive = SpinHistoryArchive(totalSpins: 10, movieCounts: ["jaws-1975": 2], categoryCounts: ["cat-a": 10])
        let localLog = SpinHistoryLog(results: [shared, iphoneOffline], archive: localArchive)

        let merged = WatchSyncMerge.mergeSpinLog(local: localLog, remoteSpins: [shared, watchOffline])
        XCTAssertTrue(merged.changed)
        XCTAssertEqual(merged.log.results, [shared, iphoneOffline, watchOffline])
        XCTAssertEqual(merged.log.archive, localArchive)

        // Re-applying the same remote spins is a no-op.
        let second = WatchSyncMerge.mergeSpinLog(local: merged.log, remoteSpins: [shared, watchOffline])
        XCTAssertFalse(second.changed)
        XCTAssertEqual(second.log, merged.log)
    }

    // MARK: - Personal Ratings & Watchlist Merge

    func testMergePersonalRatingsHandlesUnionLastWriteWinsAndTombstones() {
        let t1 = Date(timeIntervalSince1970: 1_767_000_100)
        let t2 = Date(timeIntervalSince1970: 1_767_000_200)
        let t3 = Date(timeIntervalSince1970: 1_767_000_300)

        let local = PersonalRatings(entries: [
            "local-only": PersonalMovieEntry(halfStars: nil, status: .wantToWatch, updatedAt: t1),
            "conflict-movie": PersonalMovieEntry(halfStars: 6, status: .watched, updatedAt: t1),
            "cleared-remotely": PersonalMovieEntry(halfStars: nil, status: .wantToWatch, updatedAt: t1),
            "readded-locally": PersonalMovieEntry(halfStars: nil, status: .wantToWatch, updatedAt: t3),
        ])

        let remote: [String: PersonalMovieEntry] = [
            "remote-only": PersonalMovieEntry(halfStars: nil, status: .wantToWatch, updatedAt: t2),
            "conflict-movie": PersonalMovieEntry(halfStars: 9, status: .watched, updatedAt: t2),
        ]

        let remoteTombstones: [String: Date] = [
            "cleared-remotely": t2,
            "readded-locally": t2,
        ]

        let merged = WatchSyncMerge.mergePersonalRatings(
            local: local,
            remote: remote,
            localTombstones: [:],
            remoteTombstones: remoteTombstones
        )

        XCTAssertTrue(merged.changed)
        XCTAssertEqual(merged.ratings.status(for: "local-only"), .wantToWatch)
        XCTAssertEqual(merged.ratings.status(for: "remote-only"), .wantToWatch)
        XCTAssertEqual(merged.ratings.halfStars(for: "conflict-movie"), 9)
        XCTAssertNil(merged.ratings.entry(for: "cleared-remotely"))
        XCTAssertEqual(merged.ratings.status(for: "readded-locally"), .wantToWatch)
        XCTAssertNil(merged.tombstones["readded-locally"])
        XCTAssertEqual(merged.tombstones["cleared-remotely"], t2)
    }

    // MARK: - iOS Store & Manager Integration

    @MainActor
    func testIOSWatchSyncManagerMergesWithoutEchoLoop() {
        let history = SpinHistoryStore(fileStore: nil)
        let personal = PersonalRatingsStore(fileStore: nil)

        var localNotifications = 0
        history.onLocalChange = { localNotifications += 1 }
        personal.onLocalChange = { localNotifications += 1 }

        let now = Date(timeIntervalSince1970: 1_767_200_000)
        history.record(SpinResult(movieId: "local-film", categoryId: "cat-a", timestamp: now))
        personal.setStatus(.wantToWatch, for: "local-film")
        XCTAssertEqual(localNotifications, 2)

        let manager = WatchSyncManager.shared
        manager.start(history: history, personal: personal)

        let remoteSpin = SpinResult(
            movieId: "watch-film",
            categoryId: "cat-b",
            timestamp: now.addingTimeInterval(60)
        )
        let incoming = WatchSyncPayload(
            sentAt: now.addingTimeInterval(60),
            spinResults: [remoteSpin],
            personalEntries: [
                "watch-film": PersonalMovieEntry(halfStars: nil, status: .wantToWatch, updatedAt: now.addingTimeInterval(60)),
            ]
        )

        // Apply remote payload: both stores update and no echo callback fires.
        localNotifications = 0
        history.onLocalChange = { localNotifications += 1 }
        personal.onLocalChange = { localNotifications += 1 }

        let changed = manager.applyIncomingPayload(incoming)
        XCTAssertTrue(changed)
        XCTAssertEqual(localNotifications, 0)
        XCTAssertEqual(history.results.map(\.movieId), ["local-film", "watch-film"])
        XCTAssertEqual(personal.status(for: "watch-film"), .wantToWatch)
        XCTAssertEqual(personal.status(for: "local-film"), .wantToWatch)
    }

    // MARK: - Watch Complication Timeline

    func testComplicationTimelineBuildsMultiDayMidnightSchedule() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))

        let catalog = MovieCatalog(
            categories: [
                RouletteCategory(id: "cat-a", name: "Horror", colorHex: "#E07A5F", movieIds: ["m1", "m2"]),
                RouletteCategory(id: "cat-b", name: "Sci-Fi", colorHex: "#3D9991", movieIds: ["m3"]),
            ],
            movies: [
                Movie(id: "m1", title: "The Thing", year: 1982, genre: "Horror", categories: ["cat-a"]),
                Movie(id: "m2", title: "Jaws", year: 1975, genre: "Horror", categories: ["cat-a"]),
                Movie(id: "m3", title: "Alien", year: 1979, genre: "Sci-Fi", categories: ["cat-b"]),
            ]
        )

        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 2, day: 10, hour: 15, minute: 30)))
        let schedule = WatchComplicationTimeline.buildSpinOfTheDaySchedule(
            from: start,
            catalog: catalog,
            days: 3,
            calendar: calendar
        )

        XCTAssertEqual(schedule.entries.count, 3)
        XCTAssertEqual(schedule.entries[0].date, start)
        XCTAssertEqual(schedule.entries[0].dayKey, "2027-02-10")
        XCTAssertEqual(schedule.entries[1].dayKey, "2027-02-11")
        XCTAssertEqual(schedule.entries[2].dayKey, "2027-02-12")

        // Subsequent entries land exactly at local midnight.
        XCTAssertEqual(calendar.component(.hour, from: schedule.entries[1].date), 0)
        XCTAssertEqual(calendar.component(.minute, from: schedule.entries[1].date), 0)
        XCTAssertEqual(calendar.component(.hour, from: schedule.refreshAfter), 0)
        XCTAssertEqual(calendar.component(.day, from: schedule.refreshAfter), 13)

        // Deep link routes to the picked movie.
        let pickedId = try XCTUnwrap(schedule.entries[0].movieId)
        XCTAssertEqual(schedule.entries[0].deepLinkURL, DeepLink.movie(id: pickedId).url)
        XCTAssertEqual(WatchComplicationTimeline.quickSpinURL, DeepLink.spin.url)
    }

    func testComplicationTimelineFallsBackGracefullyWhenCatalogIsNil() {
        let now = Date(timeIntervalSince1970: 1_767_200_000)
        let schedule = WatchComplicationTimeline.buildSpinOfTheDaySchedule(from: now, catalog: nil)
        XCTAssertEqual(schedule.entries.count, 1)
        XCTAssertNil(schedule.entries[0].movieId)
        XCTAssertEqual(schedule.entries[0].deepLinkURL, DeepLink.spin.url)
        XCTAssertEqual(
            schedule.refreshAfter.timeIntervalSince(now),
            SpinOfTheDay.fallbackRetryInterval,
            accuracy: 0.1
        )
    }
}
