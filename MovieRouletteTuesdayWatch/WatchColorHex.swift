import SwiftUI
import MRTCore

extension Color {
    /// "#RRGGBB" / "#RRGGBBAA" -> Color (sRGB). Invalid strings use `fallback`.
    init(hex: String, fallback: Color = .gray) {
        guard let parsed = HexColor(hex) else {
            self = fallback
            return
        }
        self = Color(.sRGB, red: parsed.red, green: parsed.green, blue: parsed.blue, opacity: parsed.alpha)
    }

    /// Black or white, whichever reads better on the given background hex.
    static func labelColor(onHex hex: String) -> Color {
        HexColor(hex)?.prefersDarkText == true ? Color.black.opacity(0.85) : Color.white
    }
}

enum WatchTheme {
    static let teal = Color(hex: CleanProColors.hubTealDark)
    static let pointer = Color(hex: CleanProColors.pointerDark)
    static let peach = Color(hex: CleanProColors.peach)
    static let rim = Color(hex: CleanProColors.rimDark[1])
    static let hubDisc = Color(hex: CleanProColors.hubDiscDark)
    static let cardFill = Color.white.opacity(0.10)
}
