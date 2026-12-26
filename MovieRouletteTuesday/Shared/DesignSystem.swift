import SwiftUI
import MRTCore

/// SwiftUI side of the 1.2 design base (`DesignSpec` in MRTCore holds the values).
/// New 1.2 screens use only these tokens: colors, the 9-step type ramp, the 4 pt spacing scale,
/// three radii plus capsule, one shadow, one spring, and system glass buttons on iOS 26+.
enum DS {
    // MARK: Colors
    static func color(_ role: DesignSpec.Role) -> Color {
        Color(UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? role.dark : role.light))
        })
    }
    static let primary = color(DesignSpec.primary)
    static let onPrimary = color(DesignSpec.onPrimary)
    static let primaryStrong = color(DesignSpec.primaryStrong)
    static let primaryContainer = color(DesignSpec.primaryContainer)
    static let onPrimaryContainer = color(DesignSpec.onPrimaryContainer)
    static let secondary = color(DesignSpec.secondary)
    static let background = color(DesignSpec.background)
    static let surface = color(DesignSpec.surface)
    static let surfaceHigh = color(DesignSpec.surfaceContainerHigh)
    static let outline = color(DesignSpec.outline)
    static let separator = color(DesignSpec.outlineVariant)
    static let textPrimary = color(DesignSpec.textPrimary)
    static let textSecondary = color(DesignSpec.textSecondary)
    static let textTertiary = color(DesignSpec.textTertiary)
    static let brass = color(DesignSpec.brass)
    static let brassLight = color(DesignSpec.brassLight)

    // MARK: Spacing and radii
    enum Space {
        static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32, xxxl: CGFloat = 48
        /// Apple HIG minimum tap target.
        static let minTap: CGFloat = 44
    }
    enum Radius {
        static let small = CGFloat(DesignSpec.radiusSmall), medium = CGFloat(DesignSpec.radiusMedium), large = CGFloat(DesignSpec.radiusLarge)
    }
    static let spring = Animation.spring(response: DesignSpec.springResponse, dampingFraction: DesignSpec.springDamping)

    // MARK: Type ramp (Dynamic Type styles only)
    enum TextStyle {
        case display, title, section, headline, body, callout, subhead, subheadStrong, footnote, caption
        var font: Font {
            switch self {
            case .display: return .largeTitle.weight(.bold)
            case .title: return .title2.weight(.bold)
            case .section: return .title3.weight(.semibold)
            case .headline: return .headline
            case .body: return .body
            case .callout: return .callout
            case .subhead: return .subheadline
            case .subheadStrong: return .subheadline.weight(.semibold)
            case .footnote: return .footnote
            case .caption: return .caption.weight(.medium)
            }
        }
    }
}

extension View {
    func dsFont(_ style: DS.TextStyle) -> some View { font(style.font) }

    /// Primary action: prominent glass on iOS 26+, bordered prominent before.
    @ViewBuilder func dsPrimaryButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent).tint(DS.primaryStrong)
        } else {
            buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(DS.primaryStrong)
        }
    }

    /// Secondary action: glass on iOS 26+, bordered before.
    @ViewBuilder func dsSecondaryButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass).tint(DS.primary)
        } else {
            buttonStyle(.bordered).buttonBorderShape(.capsule).tint(DS.primary)
        }
    }

    /// The one shadow token, for hero artwork only.
    func dsHeroShadow() -> some View { shadow(color: .black.opacity(0.4), radius: 12, x: 0, y: 6) }
}

/// The short brass rule under a large title (mockups: for-you, not-for-me).
struct BrassRule: View {
    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: [DS.brass, DS.brassLight], startPoint: .leading, endPoint: .trailing))
            .frame(width: 28, height: 2)
            .accessibilityHidden(true)
    }
}

/// Poster fallback tile: 2:3, radius md, the movie's first category color, the title's initial in white.
struct PosterFallbackTile: View {
    let title: String
    let colorHex: String
    var width: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous)
            .fill(Color(hex: colorHex))
            .frame(width: width, height: width / CGFloat(DesignSpec.posterAspect))
            .overlay {
                Text(DesignSpec.fallbackInitial(for: title))
                    .font(.system(size: width * CGFloat(DesignSpec.fallbackInitialFraction), weight: .semibold))
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
            }
            .accessibilityHidden(true)
    }
}

/// Provider logo fallback: square, radius sm, surfaceContainerHigh, the provider's initial in primary.
struct ProviderFallbackTile: View {
    let name: String
    var size: CGFloat = 44

    var body: some View {
        RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
            .fill(DS.surfaceHigh)
            .frame(width: size, height: size)
            .overlay {
                Text(DesignSpec.fallbackInitial(for: name))
                    .font(.headline)
                    .foregroundStyle(DS.primary)
            }
            .accessibilityHidden(true)
    }
}

/// A movie's TMDB poster (w342) when the catalog has `posterPath`, else the spec fallback tile.
/// The fallback also shows while loading and on failure, so a tile never goes blank.
struct MoviePoster: View {
    let movie: Movie
    let colorHex: String
    var width: CGFloat

    var body: some View {
        let fallback = PosterFallbackTile(title: movie.title, colorHex: colorHex, width: width)
        if let url = movie.posterImageURL {
            AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                        .frame(width: width, height: width / CGFloat(DesignSpec.posterAspect))
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous))
                        .accessibilityHidden(true)
                } else {
                    fallback
                }
            }
            .frame(width: width, height: width / CGFloat(DesignSpec.posterAspect))
        } else {
            fallback
        }
    }
}

// MARK: - 1.4 Liquid Glass chrome (targeted pass)

/// 1.4 targeted Liquid Glass pass: chrome, floating controls, filter chips and
/// sheet chrome only. Content (wheel art, posters, synopsis, rows, provider
/// tiles, the reveal result card) never uses these helpers and stays opaque.
/// iOS 26+ uses native Liquid Glass; iOS 17-25 keeps the existing Clean Pro
/// fills / materials, so layout, sizes and hit targets do not change.
enum LiquidGlassChrome {
    enum Treatment: String, Equatable {
        /// Native `.glassEffect` / glass button styles (iOS 26+).
        case liquidGlass
        /// Existing Clean Pro chrome or material fallback (iOS 17-25).
        case cleanProFallback
    }

    /// First OS major version with Liquid Glass.
    static let firstLiquidGlassMajorVersion = 26

    static func treatment(osMajorVersion: Int) -> Treatment {
        osMajorVersion >= firstLiquidGlassMajorVersion ? .liquidGlass : .cleanProFallback
    }

    /// Treatment for the OS this process runs on.
    static var current: Treatment {
        treatment(osMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }
}

/// Groups neighbouring glass chrome (filter chip rows) so the glass shapes
/// blend on iOS 26+. Passes the content through unchanged before iOS 26.
struct LiquidGlassChromeGroup<Content: View>: View {
    var spacing: CGFloat? = nil
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension View {
    /// Floating chrome surface (mini-player bar, undo toast): regular Liquid
    /// Glass on iOS 26+, the existing Clean Pro card before.
    @ViewBuilder
    func lgFloatingChrome(cornerRadius: CGFloat) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: ConcentricRectangle())
                .containerShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            background { CleanProCardBackground(cornerRadius: cornerRadius) }
        }
    }

    /// Opaque card chrome used when a second glass layer would stack on the
    /// tab bar / docked mini-player (Movies undo toast).
    func dsOpaqueFloatingChrome(cornerRadius: CGFloat = DS.Radius.medium) -> some View {
        background { CleanProCardBackground(cornerRadius: cornerRadius) }
    }

    /// Expand a control to the 44×44 pt HIG tap target without changing the
    /// drawn label size.
    func dsMinimumTapTarget(minWidth: CGFloat = DS.Space.minTap, minHeight: CGFloat = DS.Space.minTap) -> some View {
        frame(minWidth: minWidth, minHeight: minHeight)
            .contentShape(Rectangle())
    }

    /// Capsule chips: keep the drawn capsule, grow the hit area to 44 pt tall.
    func dsChipTapTarget() -> some View {
        frame(minHeight: DS.Space.minTap)
            .contentShape(Capsule())
    }

    /// Nested artwork / tiles inside a card or sheet: concentric corners on
    /// iOS 26+, the spec radius on iOS 17–25.
    @ViewBuilder
    func dsClipNested(fallbackRadius: CGFloat) -> some View {
        if #available(iOS 26.0, *) {
            clipShape(ConcentricRectangle())
        } else {
            clipShape(RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous))
        }
    }

    /// Marks a card or sheet as the container whose corners nested shapes follow.
    @ViewBuilder
    func dsCardContainer(radius: CGFloat = DS.Radius.large) -> some View {
        if #available(iOS 26.0, *) {
            containerShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            self
        }
    }

    /// Filter chip capsule. `selectedFill` is the chip's current selected fill
    /// (kept as the glass tint on iOS 26+); unselected chips keep thin material.
    @ViewBuilder
    func lgFilterChip(selected: Bool, selectedFill: Color) -> some View {
        if #available(iOS 26.0, *) {
            if selected {
                glassEffect(.regular.tint(selectedFill).interactive(), in: Capsule())
            } else {
                glassEffect(.regular.interactive(), in: Capsule())
            }
        } else {
            background(selected ? AnyShapeStyle(selectedFill) : AnyShapeStyle(.thinMaterial), in: Capsule())
        }
    }

    /// Small round chrome button drawn over content (sheet close button).
    @ViewBuilder
    func lgCircleChrome() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: Circle())
        } else {
            background(.thinMaterial, in: Circle())
        }
    }

    /// Sheet chrome: on iOS 26+ the sheet's own Liquid Glass background shows
    /// (the opaque Clean Pro fill and navigation bar background are hidden).
    /// Jackpot sheets keep their dark backdrop. iOS 17-25 is unchanged.
    @ViewBuilder
    func lgSheetChrome(opaqueBackdrop: Bool = false) -> some View {
        if #available(iOS 26.0, *), !opaqueBackdrop {
            scrollContentBackground(.hidden)
                .toolbarBackground(.hidden, for: .navigationBar)
        } else {
            self
        }
    }

    /// Primary sheet action (reveal "Spin again"): tinted prominent glass on
    /// iOS 26+, the current bordered prominent button before.
    @ViewBuilder
    func lgProminentActionButton(tint: Color) -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent).tint(tint)
        } else {
            buttonStyle(.borderedProminent).tint(tint)
        }
    }

    /// Secondary sheet action (reveal "Share" / "Movie page"): glass on
    /// iOS 26+, the current bordered button before.
    @ViewBuilder
    func lgActionButton(tint: Color) -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass).tint(tint)
        } else {
            buttonStyle(.bordered).tint(tint)
        }
    }
}
