import AppIntents
import SwiftUI
import WidgetKit

/// Control Center "Spin" (iOS 18+): opens the app and spins the wheel, the same spin as
/// "Spin Movie Roulette". The icon is the app's custom `roulette.wheel` symbol (controls show
/// only SF Symbols or custom symbols, not the raster Wheel A art).
@available(iOS 18.0, *)
struct SpinControl: ControlWidget {
    static let kind = "SpinControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: SpinControlIntent()) {
                Label("Spin", image: "roulette.wheel")
            }
        }
        .displayName("Spin")
        .description("Opens the app and spins the wheel")
    }
}

/// Never runs here: the intent opens the app, and the app's `perform()` does the spin.
/// This control stays hidden from Shortcuts; "Spin Movie Roulette" is the action Siri exposes.
extension SpinControlIntent {
    func perform() async throws -> some IntentResult {
        .result()
    }
}
