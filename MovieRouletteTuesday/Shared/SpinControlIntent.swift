import AppIntents

/// The Control Center "Spin" control's action (iOS 18+). Compiled into the app and the widget
/// extension, since a control's intent must be in both. It opens the app, so `perform()` runs in
/// the app (SpinMovieRouletteIntent.swift), which spins exactly like "Spin Movie Roulette".
/// Not listed in Shortcuts: "Spin Movie Roulette" is the one users see there.
struct SpinControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Spin Movie Roulette"
    static let description = IntentDescription(
        "Opens Movie Roulette Tuesday, spins the wheel, and saves the movie to your spin history.",
        categoryName: "Roulette"
    )
    static let openAppWhenRun = true
    static let isDiscoverable = false
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }
}
