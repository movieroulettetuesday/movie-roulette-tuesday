import BackgroundTasks
import Foundation
import UserNotifications
import MRTCore

/// Optional "Where to Watch alert" (Settings > Notifications, off by default; 1.3).
///
/// After every applied catalog refresh, and from a `BGAppRefreshTask`, compares the
/// streaming data with a stored baseline and posts one local notification when watchlist
/// movies start streaming on the user's services. Rules live in `WhereToWatchDiff`.
/// Personalize being off doesn't turn this off. No tvOS (no banners there).
@MainActor
enum WhereToWatchAlerts {
    nonisolated static let taskIdentifier = "com.movieroulettetuesday.app.where-to-watch-check"
    nonisolated static let enabledKey = "settings.whereToWatchAlerts"
    nonisolated static let baselineKey = "whereToWatchAlerts.baseline"
    nonisolated static let lastAlertDayKey = "whereToWatchAlerts.lastAlertDay"
    nonisolated static let movieIdsUserInfoKey = "whereToWatchMovieIds"
    /// Earliest next background check; iOS usually runs it later.
    nonisolated static let refreshInterval: TimeInterval = 12 * 60 * 60

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static func loadBaseline(_ d: UserDefaults = .standard) -> WhereToWatchBaseline? {
        d.data(forKey: baselineKey).flatMap { try? JSONDecoder().decode(WhereToWatchBaseline.self, from: $0) }
    }

    static func saveBaseline(_ b: WhereToWatchBaseline, _ d: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(b) { d.set(data, forKey: baselineKey) }
    }

    /// Turning the alert on: what streams now is the baseline (no alert for it). No catalog
    /// yet: forget the baseline so the next check only records one.
    static func setBaseline(from movies: [Movie]) {
        if movies.isEmpty { UserDefaults.standard.removeObject(forKey: baselineKey) }
        else { saveBaseline(WhereToWatchDiff.snapshot(movies)) }
    }

    /// Run after an applied catalog refresh and from the background task.
    static func check(_ catalog: MovieCatalog, defaults d: UserDefaults = .standard) async {
        guard isEnabled else { return }
        let watchlist = Set(PersonalRatingsStore.shared.ratings.entries.compactMap { $0.value.status == .wantToWatch ? $0.key : nil })
        let services = MyServices(serialized: d.string(forKey: MyServices.storageKey) ?? "")
        let last = d.object(forKey: lastAlertDayKey) as? Int
        let today = Int(TasteInputs.dayNumber(Date()))
        let outcome = await WhereToWatchDiff.check(old: loadBaseline(d), movies: catalog.movies, watchlist: watchlist,
                                                   services: services, today: today, lastAlertDay: last, deliver: post)
        saveBaseline(outcome.baseline, d)
        if let day = outcome.lastAlertDay { d.set(day, forKey: lastAlertDayKey) }
    }

    /// Posts one notification for every alert found in this check. False when nothing was posted.
    private static func post(_ alerts: [WhereToWatchAlert]) async -> Bool {
        guard let text = WhereToWatchDiff.text(for: alerts) else { return false }
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: break
        default: return false
        }
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.userInfo = [movieIdsUserInfoKey: alerts.map(\.movieId)]
        content.threadIdentifier = "where-to-watch"
        let request = UNNotificationRequest(identifier: "wtw-\(UUID().uuidString)", content: content, trigger: nil)
        do { try await center.add(request); return true } catch { return false }
    }

    // MARK: Background refresh
    // Registered by `.backgroundTask(.appRefresh(taskIdentifier))` on the WindowGroup scene.

    static func scheduleIfEnabled() {
        guard isEnabled else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: refreshInterval)
        try? BGTaskScheduler.shared.submit(request) // fails harmlessly in the simulator
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
    }

    /// Background task: fetch the movie list (same request as the app), then check.
    static func checkInBackground() async {
        guard isEnabled, let refresher = AppCatalog.refresher(),
              let fresh = try? await refresher.refresh() else { return }
        WidgetBridge.catalogUpdated()
        await check(fresh.deduplicated())
    }
}
