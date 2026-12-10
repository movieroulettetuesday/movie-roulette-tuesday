import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore

/// 1.3 Where to Watch alerts (plan-1.3/where-to-watch-alerts-spec.md, Android #41):
/// detection, every exclusion, the baseline, the weekly cap, held (deferred) delivery,
/// grouping, copy and tap routing.
final class WhereToWatchAlertsTests: XCTestCase {
    private let netflix = StreamingInfo.Provider(id: 8, name: "Netflix")
    private let hulu = StreamingInfo.Provider(id: 15, name: "Hulu")
    private let tubi = StreamingInfo.Provider(id: 73, name: "Tubi")
    private let services = MyServices(ids: [8, 15, 73])

    private func movie(_ id: String, _ title: String = "Tremors", year: Int = 1990, updated: String? = "2026-12-01",
                       stream: [StreamingInfo.Provider] = [], free: [StreamingInfo.Provider] = [],
                       rent: [StreamingInfo.Provider] = [], buy: [StreamingInfo.Provider] = []) -> Movie {
        Movie(id: id, title: title, year: year, genre: "Horror", categories: ["horror"],
              streaming: StreamingInfo(updated: updated, stream: stream, free: free, rent: rent, buy: buy))
    }

    private func baseline(_ movies: [Movie]) -> WhereToWatchBaseline { WhereToWatchDiff.snapshot(movies) }

    private func alerts(old: [Movie], now: [Movie], watchlist: Set<String> = ["tremors"], services: MyServices? = nil) -> [WhereToWatchAlert] {
        WhereToWatchDiff.newlyAvailable(old: baseline(old), movies: now, watchlist: watchlist, services: services ?? self.services)
    }

    // MARK: detection and exclusions

    func testNewSubscriptionOrFreeProviderOnMyServicesAlerts() {
        let before = [movie("tremors", stream: [netflix])]
        XCTAssertEqual(alerts(old: before, now: [movie("tremors", updated: "2026-12-08", stream: [netflix, hulu])]),
                       [WhereToWatchAlert(movieId: "tremors", title: "Tremors", year: 1990, providerNames: ["Hulu"])])
        XCTAssertEqual(alerts(old: before, now: [movie("tremors", updated: "2026-12-08", stream: [netflix], free: [tubi])]).map(\.providerNames),
                       [["Tubi"]])
    }

    func testRentAndBuyNeverCount() {
        let before = [movie("tremors")]
        XCTAssertEqual(alerts(old: before, now: [movie("tremors", updated: "2026-12-08", rent: [hulu], buy: [netflix])]), [])
    }

    func testOnlyMyServicesCount() {
        XCTAssertEqual(alerts(old: [movie("tremors")], now: [movie("tremors", updated: "2026-12-08", stream: [hulu])],
                              services: MyServices(ids: [8])), [])
        XCTAssertEqual(alerts(old: [movie("tremors")], now: [movie("tremors", updated: "2026-12-08", stream: [hulu])],
                              services: MyServices()), [], "no services picked")
    }

    func testOnlyWatchlistMoviesCount() {
        XCTAssertEqual(alerts(old: [movie("tremors")], now: [movie("tremors", updated: "2026-12-08", stream: [hulu])],
                              watchlist: ["alien"]), [])
        XCTAssertEqual(alerts(old: [movie("tremors")], now: [movie("tremors", updated: "2026-12-08", stream: [hulu])],
                              watchlist: []), [])
    }

    func testRemovedServiceNeverAlerts() {
        XCTAssertEqual(alerts(old: [movie("tremors", stream: [netflix, hulu])], now: [movie("tremors", updated: "2026-12-08", stream: [netflix])]), [])
    }

    /// Already on Hulu when the baseline was taken; the user picks Hulu later: no alert.
    func testServiceAddedLaterNeverAlerts() {
        let before = [movie("tremors", stream: [hulu])]
        XCTAssertEqual(alerts(old: before, now: [movie("tremors", updated: "2026-12-08", stream: [hulu])], services: MyServices(ids: [8])), [])
        XCTAssertEqual(alerts(old: before, now: [movie("tremors", updated: "2026-12-08", stream: [hulu])], services: MyServices(ids: [8, 15])), [])
    }

    /// Added to the watchlist after the baseline while already streaming: no alert.
    func testMovieAddedToWatchlistLaterNeverAlerts() {
        let before = [movie("tremors", stream: [hulu])]
        XCTAssertEqual(alerts(old: before, now: [movie("tremors", updated: "2026-12-08", stream: [hulu])], watchlist: ["tremors"]), [])
    }

    func testMovieMissingFromBaselineOrWithoutDataNeverAlerts() {
        XCTAssertEqual(alerts(old: [], now: [movie("tremors", stream: [hulu])]), [], "new to the catalog")
        let noData = Movie(id: "tremors", title: "Tremors", year: 1990, genre: "Horror", categories: ["horror"], streaming: nil)
        XCTAssertEqual(alerts(old: [movie("tremors")], now: [noData]), [])
    }

    func testOlderDataIsIgnoredAndNeverReplacesTheBaseline() {
        let old = baseline([movie("tremors", updated: "2026-12-08", stream: [netflix])])
        let stale = [movie("tremors", updated: "2026-11-20", stream: [netflix, hulu])]
        XCTAssertEqual(WhereToWatchDiff.newlyAvailable(old: old, movies: stale, watchlist: ["tremors"], services: services), [])
        XCTAssertEqual(WhereToWatchDiff.next(old: old, movies: stale), old)
        // Same day is not older.
        XCTAssertEqual(WhereToWatchDiff.newlyAvailable(old: old, movies: [movie("tremors", updated: "2026-12-08", stream: [netflix, hulu])],
                                                       watchlist: ["tremors"], services: services).count, 1)
    }

    func testBaselineMovesForwardSoAReturningServiceIsNewAgain() {
        let b0 = baseline([movie("tremors", stream: [hulu])])
        let b1 = WhereToWatchDiff.next(old: b0, movies: [movie("tremors", updated: "2026-12-05")])
        XCTAssertEqual(b1.movies["tremors"]?.providers, [])
        XCTAssertEqual(WhereToWatchDiff.newlyAvailable(old: b1, movies: [movie("tremors", updated: "2026-12-09", stream: [hulu])],
                                                       watchlist: ["tremors"], services: services).count, 1)
    }

    // MARK: check: baseline, cap, deferred delivery, grouping

    private final class Box: @unchecked Sendable { var posts: [[WhereToWatchAlert]] = []; var accept = true }

    private func run(_ old: WhereToWatchBaseline?, _ movies: [Movie], today: Int, last: Int?, box: Box,
                     watchlist: Set<String> = ["tremors", "alien", "jaws"]) async -> WhereToWatchDiff.Outcome {
        await WhereToWatchDiff.check(old: old, movies: movies, watchlist: watchlist, services: services, today: today,
                                     lastAlertDay: last) { alerts in box.posts.append(alerts); return box.accept }
    }

    func testFirstRunOnlyRecordsABaseline() async {
        let box = Box()
        let now = [movie("tremors", stream: [hulu])]
        let out = await run(nil, now, today: 100, last: nil, box: box)
        XCTAssertEqual(out.baseline, baseline(now))
        XCTAssertNil(out.lastAlertDay)
        XCTAssertTrue(box.posts.isEmpty)
    }

    func testTurningOnRecordsWhatStreamsNow() {
        // Settings calls setBaseline(from:) = snapshot; what streams then never alerts.
        let now = [movie("tremors", stream: [hulu])]
        XCTAssertEqual(WhereToWatchDiff.newlyAvailable(old: WhereToWatchDiff.snapshot(now), movies: now,
                                                       watchlist: ["tremors"], services: services), [])
    }

    func testSeveralMoviesShareOneNotification() async {
        let box = Box()
        let old = baseline([movie("tremors"), movie("alien", "Alien", year: 1979), movie("jaws", "Jaws", year: 1975)])
        let now = [movie("tremors", updated: "2026-12-08", stream: [hulu]),
                   movie("alien", "Alien", year: 1979, updated: "2026-12-08", stream: [netflix]),
                   movie("jaws", "Jaws", year: 1975, updated: "2026-12-08", free: [tubi])]
        let out = await run(old, now, today: 100, last: nil, box: box)
        XCTAssertEqual(box.posts.count, 1)
        XCTAssertEqual(box.posts.first?.count, 3)
        XCTAssertEqual(out.delivered.count, 3)
        XCTAssertEqual(out.lastAlertDay, 100)
        XCTAssertEqual(out.baseline, baseline(now))
    }

    func testCapHoldsTheAlertThenDeliversItAWeekLater() async {
        let box = Box()
        let old = baseline([movie("tremors")])
        let now = [movie("tremors", updated: "2026-12-08", stream: [hulu])]
        // 6 days after the last alert: capped, nothing posted, baseline for tremors stays old.
        let held = await run(old, now, today: 106, last: 100, box: box)
        XCTAssertTrue(box.posts.isEmpty)
        XCTAssertEqual(held.lastAlertDay, 100)
        XCTAssertEqual(held.baseline.movies["tremors"], old.movies["tremors"])
        // Day 107: still true, so it goes out.
        let later = await run(held.baseline, now, today: 107, last: held.lastAlertDay, box: box)
        XCTAssertEqual(box.posts.map { $0.map(\.movieId) }, [["tremors"]])
        XCTAssertEqual(later.lastAlertDay, 107)
        XCTAssertEqual(later.baseline, baseline(now))
    }

    func testHeldAlertIsDroppedIfItNoLongerApplies() async {
        let box = Box()
        let old = baseline([movie("tremors")])
        let held = await run(old, [movie("tremors", updated: "2026-12-08", stream: [hulu])], today: 101, last: 100, box: box)
        // Left Hulu before the cap ended.
        let gone = await run(held.baseline, [movie("tremors", updated: "2026-12-12")], today: 110, last: 100, box: box)
        XCTAssertTrue(box.posts.isEmpty)
        XCTAssertEqual(gone.lastAlertDay, 100)
        // Removed from the watchlist: also dropped.
        let held2 = await run(old, [movie("tremors", updated: "2026-12-08", stream: [hulu])], today: 101, last: 100, box: box)
        _ = await run(held2.baseline, [movie("tremors", updated: "2026-12-08", stream: [hulu])], today: 110, last: 100, box: box, watchlist: [])
        XCTAssertTrue(box.posts.isEmpty)
    }

    func testNotificationsOffHoldsTheAlertForALaterRefresh() async {
        let box = Box()
        box.accept = false
        let old = baseline([movie("tremors")])
        let now = [movie("tremors", updated: "2026-12-08", stream: [hulu])]
        let held = await run(old, now, today: 100, last: nil, box: box)
        XCTAssertEqual(box.posts.count, 1, "tried")
        XCTAssertNil(held.lastAlertDay, "an undelivered alert doesn't start the cap")
        XCTAssertTrue(held.delivered.isEmpty)
        XCTAssertEqual(held.baseline.movies["tremors"], old.movies["tremors"])
        box.accept = true
        let later = await run(held.baseline, now, today: 101, last: nil, box: box)
        XCTAssertEqual(later.delivered.map(\.movieId), ["tremors"])
        XCTAssertEqual(later.lastAlertDay, 101)
    }

    func testCapRules() {
        XCTAssertFalse(WhereToWatchDiff.isCapped(lastAlertDay: nil, today: 5))
        XCTAssertTrue(WhereToWatchDiff.isCapped(lastAlertDay: 5, today: 5))
        XCTAssertTrue(WhereToWatchDiff.isCapped(lastAlertDay: 5, today: 11))
        XCTAssertFalse(WhereToWatchDiff.isCapped(lastAlertDay: 5, today: 12))
        XCTAssertFalse(WhereToWatchDiff.isCapped(lastAlertDay: 50, today: 12), "a clock moved back never blocks forever")
    }

    // MARK: copy and taps

    func testCopy() {
        let one = WhereToWatchAlert(movieId: "tremors", title: "Tremors", year: 1990, providerNames: ["Hulu"])
        XCTAssertEqual(WhereToWatchDiff.text(for: [one]), .init(title: "Now streaming on Hulu", body: "Tremors (1990) from your watchlist is now on Hulu."))
        var two = one; two.providerNames = ["Hulu", "Tubi"]
        XCTAssertEqual(WhereToWatchDiff.text(for: [two])?.title, "Now streaming on Hulu and Tubi")
        let alien = WhereToWatchAlert(movieId: "alien", title: "Alien", year: 1979, providerNames: ["Netflix"])
        let jaws = WhereToWatchAlert(movieId: "jaws", title: "Jaws", year: 1975, providerNames: ["Tubi"])
        XCTAssertEqual(WhereToWatchDiff.text(for: [one, alien, jaws]),
                       .init(title: "3 watchlist movies are now streaming on your services", body: "Tremors on Hulu, Alien on Netflix and 1 more."))
        XCTAssertEqual(WhereToWatchDiff.text(for: [one, alien])?.body, "Tremors on Hulu, Alien on Netflix.")
        XCTAssertNil(WhereToWatchDiff.text(for: []))
    }

    func testTapRouting() {
        XCTAssertEqual(WhereToWatchDiff.tapLink(movieIds: ["tremors"]), .whereToWatch(id: "tremors"))
        XCTAssertEqual(WhereToWatchDiff.tapLink(movieIds: ["tremors", "alien"]), .watchlist)
        XCTAssertEqual(DeepLink(url: DeepLink.whereToWatch(id: "the thing/1982").url), .whereToWatch(id: "the thing/1982"))
        XCTAssertEqual(DeepLink(url: DeepLink.watchlist.url), .watchlist)
        XCTAssertEqual(DeepLink.watchlist.url.absoluteString, "mrt://watchlist")
        XCTAssertEqual(DeepLink.whereToWatch(id: "tremors").url.absoluteString, "mrt://wtw/tremors")
    }

    @MainActor
    func testSettingIsOffByDefaultAndBaselineStorageRoundTrips() throws {
        XCTAssertEqual(WhereToWatchAlerts.enabledKey, "settings.whereToWatchAlerts")
        XCTAssertEqual(WhereToWatchAlerts.lastAlertDayKey, "whereToWatchAlerts.lastAlertDay")
        XCTAssertEqual(WhereToWatchAlerts.refreshInterval, 12 * 60 * 60)
        let suite = "WTW-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        XCTAssertFalse(d.bool(forKey: WhereToWatchAlerts.enabledKey))
        XCTAssertNil(WhereToWatchAlerts.loadBaseline(d))
        let b = baseline([movie("tremors", stream: [hulu, netflix])])
        WhereToWatchAlerts.saveBaseline(b, d)
        XCTAssertEqual(WhereToWatchAlerts.loadBaseline(d), b)
        XCTAssertEqual(b.movies["tremors"]?.providers, [8, 15])
    }
}
