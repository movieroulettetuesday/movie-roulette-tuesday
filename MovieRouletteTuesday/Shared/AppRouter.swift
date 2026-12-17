import Foundation
import Observation
import MRTCore

/// One Siri spin that history already contains. The wheel plays this result
/// and does not pick or record another one.
struct PendingSpin: Equatable, Sendable {
    var movieID: String
    var landedCategoryID: String
    var creditedCategoryID: String
    var isJackpot: Bool
    var resultID: UUID
}

/// Hand-off for navigation requested from outside a view (App Intents,
/// notification taps). ContentView routes `pendingURL` exactly like `onOpenURL`.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    var pendingURL: URL?
    /// Written before `pendingURL` on a spin, so the route and the payload arrive together.
    var pendingSpin: PendingSpin?
    /// Movie page to scroll to Where to Watch once it shows (Where to Watch alert tap).
    var pendingWhereToWatchMovieID: String?
    /// Movies tab should switch to the Watchlist (multi-movie Where to Watch alert tap).
    var pendingWatchlist = false
    /// Movies tab should activate this enrichment tag filter (tapped tag chip).
    var pendingTagFilter: String?
    private init() {}

    func open(_ link: DeepLink) { pendingURL = link.url }

    func openTagFilter(_ tag: String) {
        pendingTagFilter = tag
    }

    func handOffSpin(_ spin: PendingSpin) {
        pendingSpin = spin
        pendingURL = DeepLink.spin.url
    }

    func takePendingSpin() -> PendingSpin? {
        let spin = pendingSpin
        pendingSpin = nil
        return spin
    }
}
