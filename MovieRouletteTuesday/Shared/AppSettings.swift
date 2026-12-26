import Foundation
import MRTCore

/// `@AppStorage` keys (Settings sheet) plus defaults for non-view code.
enum AppSettings {
    /// "Spin sound" (the key predates the recorded clip; kept so preferences carry over).
    static let tickSound = "settings.tickSound"
    static let haptics = "settings.haptics"
    /// The old `settings.rareOutcomes` toggle was removed: rare outcomes are always on. A leftover stored value is ignored.
    /// "1.0 (8)": marketing version and build, for Credits & About.
    static var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
    /// When on, setting "my rating" also submits the anonymous listener rating.
    static let autoShareRatings = "settings.autoShareRatings"

    /// Settings > Holidays: the Dec 1 to Dec 30 lights and snow.
    static let holidayTheme = "settings.holidayTheme"
    /// Season year (December's year) in which the holiday icon was offered / the switch back was asked.
    static let holidayIconOfferedYear = "holiday.iconOfferedYear"
    static let holidayRevertAskedYear = "holiday.revertAskedYear"

    static let defaults: [String: Bool] = [
        holidayTheme: true,
        tickSound: true,
        haptics: true,
        autoShareRatings: false,
    ]

    static func bool(_ key: String, store: UserDefaults = .standard) -> Bool {
        store.object(forKey: key) as? Bool ?? defaults[key] ?? false
    }

    static let privacyNote = "This app collects no personal data. Your ratings, watchlist, and spin history stay on your device. Poll votes, listener ratings, movie suggestions, and listener mail sent from the app are stored anonymously on the show’s server with no name or account attached; a suggestion or mail message contains only what you type, such as an optional credit name. A random install secret stays on this device and is never synced. Listen links, movie list updates, movie posters, the optional new-episode check, and Apple’s episode lookup only fetch the show’s public pages, feed, movie list, and public poster images; nothing about you is sent. If you suggest a movie by email, you send it yourself from your mail app."
}
