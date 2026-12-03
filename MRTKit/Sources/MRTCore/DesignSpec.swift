import Foundation

/// The shared 1.2 style spec (design review 2026-11-29, theme A walnut and brass), as plain data so
/// iOS, iPadOS, tvOS and Android read the same values. SwiftUI wrappers live in the app (`DS`).
public enum DesignSpec {
    /// Light / dark hex pairs for each color role.
    public struct Role: Equatable, Sendable {
        public let light: String
        public let dark: String
    }

    public static let primary = Role(light: "#2B7F88", dark: "#5BC2CC")
    public static let onPrimary = Role(light: "#FFFFFF", dark: "#0E1214")
    public static let primaryStrong = Role(light: "#24646B", dark: "#3A9CA6")
    public static let primaryContainer = Role(light: "#D6ECEE", dark: "#1F4A50")
    public static let onPrimaryContainer = Role(light: "#0F3E44", dark: "#D6ECEE")
    public static let secondary = Role(light: "#B86A22", dark: "#F7C08A")
    public static let secondaryContainer = Role(light: "#FBE6D2", dark: "#4A3524")
    public static let onSecondaryContainer = Role(light: "#5A3412", dark: "#FBE6D2")
    public static let background = Role(light: "#F8F8F8", dark: "#0E1214")
    public static let surface = Role(light: "#FFFFFF", dark: "#1C2427")
    public static let surfaceContainerHigh = Role(light: "#EAF3F4", dark: "#26343A")
    public static let outline = Role(light: "#C9D3D5", dark: "#3A4448")
    public static let outlineVariant = Role(light: "#E3E8E9", dark: "#2A3236")
    public static let textPrimary = Role(light: "#14181A", dark: "#F2F4F5")
    public static let textSecondary = Role(light: "#5F6B6E", dark: "#A3AEB1")
    public static let textTertiary = Role(light: "#8E9A9D", dark: "#6E7A7D")
    /// Theme A brass (section rule, star fill).
    public static let brass = Role(light: "#B08A3A", dark: "#C9A24A")
    public static let brassLight = Role(light: "#C9A24A", dark: "#F1D9A0")

    /// 4 pt scale.
    public static let spacing: [Double] = [4, 8, 12, 16, 24, 32, 48]
    public static let screenMarginPhone = 16.0, screenMarginTablet = 24.0, cardPadding = 16.0
    public static let rowVerticalPadding = 12.0, sectionGap = 24.0
    /// Radii: sm chips/logos/thumbnails, md artwork/posters, lg cards/sheets.
    public static let radiusSmall = 8.0, radiusMedium = 12.0, radiusLarge = 20.0
    /// The one shared spring.
    public static let springResponse = 0.35, springDamping = 0.85
    /// Poster tiles are 2:3; the fallback initial is 40% of the tile width.
    public static let posterAspect = 2.0 / 3.0, fallbackInitialFraction = 0.40

    /// The fallback tile's letter: the title's first letter, skipping a leading "The", "A" or "An".
    public static func fallbackInitial(for title: String) -> String {
        var words = title.split(whereSeparator: { $0 == " " }).map(String.init)
        if words.count > 1, ["the", "a", "an"].contains(words[0].lowercased()) { words.removeFirst() }
        guard let first = words.first?.first(where: { $0.isLetter || $0.isNumber }) else { return "" }
        return String(first).uppercased()
    }
}
