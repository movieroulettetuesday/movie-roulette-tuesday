import Foundation

/// Wheel A (1.3), "walnut and brass": the locked Theme A tokens and ring geometry from the
/// Nov 29 design review (Addendum B), exactly as the approved Dec 10 motion mockup draws them
/// (plan-1.3/mockups/wheel-a-ball/src/render.py). Radii are fractions of the outer radius R;
/// angles are degrees clockwise from 12 o'clock. Colors are "#RRGGBB".
public struct WheelATheme: Equatable, Sendable {
    public let rimOuter: String
    public let rimInner: String
    public let metal: String
    public let metalHighlight: String
    public let trackOuter: String
    public let trackInner: String
    public let hubOuter: String
    public let hubInner: String
    public let pointer: String
    /// Opacity of the one drop shadow under the wheel.
    public let shadowOpacity: Double
    /// Optional rim gradient stops, outer edge to inner edge (Valentine's Day velvet rim).
    /// Empty keeps the two-stop `rimInner` -> `rimOuter` gradient.
    public let rimStops: [String]

    public init(rimOuter: String, rimInner: String, metal: String, metalHighlight: String,
                trackOuter: String, trackInner: String, hubOuter: String, hubInner: String,
                pointer: String, shadowOpacity: Double, rimStops: [String] = []) {
        self.rimOuter = rimOuter
        self.rimInner = rimInner
        self.metal = metal
        self.metalHighlight = metalHighlight
        self.trackOuter = trackOuter
        self.trackInner = trackInner
        self.hubOuter = hubOuter
        self.hubInner = hubInner
        self.pointer = pointer
        self.shadowOpacity = shadowOpacity
        self.rimStops = rimStops
    }

    public static let light = WheelATheme(
        rimOuter: "#3E2716", rimInner: "#7A4E2C", metal: "#B8913A", metalHighlight: "#F1D9A0",
        trackOuter: "#EAF3F4", trackInner: "#C9D3D5", hubOuter: "#4A2F1B", hubInner: "#7A5232",
        pointer: "#24646B", shadowOpacity: 0.20)
    public static let dark = WheelATheme(
        rimOuter: "#3E2716", rimInner: "#7A4E2C", metal: "#C9A24A", metalHighlight: "#F1D9A0",
        trackOuter: "#1C2427", trackInner: "#0B0F10", hubOuter: "#4A2F1B", hubInner: "#7A5232",
        pointer: "#5BC2CC", shadowOpacity: 0.60)

    public static func forDarkMode(_ dark: Bool) -> WheelATheme { dark ? .dark : .light }

    // Shared by both modes.
    public static let ball = "#F5F2EA"
    public static let ballHighlight = "#FFFFFF"
    public static let label = "#14181A"
    /// Pockets are the category color mixed this much with black.
    public static let pocketShade = 0.28

    // Geometry (fractions of R).
    public static let rimInnerRadius = 0.90
    public static let beadRadius = 0.905
    public static let beadWidth = 0.012
    public static let trackInnerRadius = 0.76
    public static let trackOuterRadius = 0.895
    public static let deflectorRadius = 0.83
    public static let deflectorSize = 0.022
    public static let pocketInner = 0.64
    public static let pocketOuter = 0.755
    public static let fretOuter = 0.76
    public static let fretWidth = 0.016
    public static let coneInner = 0.30
    /// Inner shade of the label cone: black, this opacity at 0.30R fading to 0 at 0.64R.
    public static let coneShade = 40.0 / 255
    public static let hairlineOpacity = 90.0 / 255
    public static let hairlineWidth = 0.004
    public static let hubRadius = 0.30
    public static let spokeRadius = 0.19
    public static let spokeWidth = 0.035
    public static let spokeEndRadius = 0.035
    public static let knobRadius = 0.085
    public static let labelRadius = 0.47
    public static let labelFontSize = 0.062
    /// Labels fill at most this share of the slice chord at `labelRadius`.
    public static let labelChordShare = 0.80
    /// Names longer than this split onto two lines at their spaces.
    public static let labelSplitLength = 8
    public static let pointerBaseHalfWidth = 0.05
    public static let pointerTipRadius = 0.91
    /// Drop shadow under the whole wheel: offset and blur, fractions of R.
    public static let shadowOffsetY = 0.03
    public static let shadowBlur = 0.04
    /// Grain lines on the rim every 3°, white at this opacity.
    public static let grainStep = 3.0
    public static let grainOpacity = 10.0 / 255

    /// Labels stay upright: a label flips 180° while its centre is on the lower half of the screen.
    public static func labelIsFlipped(screenAngle: Double) -> Bool {
        var a = screenAngle.truncatingRemainder(dividingBy: 360)
        if a < 0 { a += 360 }
        return a > 90 && a < 270
    }

    /// The label as drawn: two lines at the spaces when longer than `labelSplitLength`.
    public static func labelText(_ name: String) -> String {
        name.count > labelSplitLength ? name.replacingOccurrences(of: " ", with: "\n") : name
    }
}

// MARK: - Valentine's Day 2027 theme (1.4)
// Approved mockups: /workspace/mrt-app/drafts/1.4-valentines/README.md. Shared tokens with iOS and Android.

/// Approved Light/Dark hex tokens. Colors are "#RRGGBB".
public enum ValentinesPalette {
    public static let backgroundTopLight = "#FEF9F7"
    public static let backgroundBottomLight = "#F1E0DE"
    public static let backgroundTopDark = "#100C0F"
    public static let backgroundBottomDark = "#2E0B0F"
    public static let accentLight = "#9B3A50"
    public static let accentDark = "#A7425A"
    public static let velvet = "#6E2A3A"
    /// Velvet rim, outer edge to inner edge.
    public static let rimStops = ["#441A24", "#551F2C", "#662735", "#732B3C"]
    public static let champagneLight = "#BB8F45"
    public static let champagneDark = "#CDA155"
    public static let champagneHighlight = "#F6E6C4"
    public static let pointerLight = "#E1C18B"
    public static let pointerDark = "#E7CB96"
    public static let badgeFillLight = "#FBECEE"
    public static let badgeFillDark = "#2A1A20"
    public static let badgeOutline = "#C9A46A"
    public static let badgeTextLight = "#8A3044"
    public static let badgeTextDark = "#F1C9D1"
    public static let heartLight = "#B8455E"
    public static let heartDark = "#E08A9C"
    public static let bokehLight = ["#E7A9B6", "#E9CF9C"]
    public static let bokehDark = ["#B8506A", "#D9B36E"]
    public static let chipFillLight = "#F7E3E6"
    public static let chipTextLight = "#69273A"
    /// Dark Mode chips were not mocked: the badge fill and text, which pass AA (11.06:1).
    public static let chipFillDark = badgeFillDark
    public static let chipTextDark = badgeTextDark

    public static func backgroundHexes(dark: Bool) -> [String] {
        dark ? [backgroundTopDark, backgroundBottomDark] : [backgroundTopLight, backgroundBottomLight]
    }
    public static func accentHex(dark: Bool) -> String { dark ? accentDark : accentLight }
}

extension WheelATheme {
    /// Wheel A with the walnut rim and hub shifted to velvet rose (grain and shading kept) and the
    /// brass bead, spokes, hub metal, frets and deflectors, and the pointer in champagne gold.
    /// Track, ball and slice colors are the unchanged Wheel A ones.
    public static let valentinesLight = WheelATheme(
        rimOuter: ValentinesPalette.rimStops[0], rimInner: ValentinesPalette.rimStops[3],
        metal: ValentinesPalette.champagneLight, metalHighlight: ValentinesPalette.champagneHighlight,
        trackOuter: light.trackOuter, trackInner: light.trackInner,
        hubOuter: ValentinesPalette.rimStops[0], hubInner: ValentinesPalette.rimStops[3],
        pointer: ValentinesPalette.pointerLight, shadowOpacity: light.shadowOpacity,
        rimStops: ValentinesPalette.rimStops)
    public static let valentinesDark = WheelATheme(
        rimOuter: ValentinesPalette.rimStops[0], rimInner: ValentinesPalette.rimStops[3],
        metal: ValentinesPalette.champagneDark, metalHighlight: ValentinesPalette.champagneHighlight,
        trackOuter: dark.trackOuter, trackInner: dark.trackInner,
        hubOuter: ValentinesPalette.rimStops[0], hubInner: ValentinesPalette.rimStops[3],
        pointer: ValentinesPalette.pointerDark, shadowOpacity: dark.shadowOpacity,
        rimStops: ValentinesPalette.rimStops)

    public static func valentines(dark: Bool) -> WheelATheme { dark ? .valentinesDark : .valentinesLight }
}
