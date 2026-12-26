import SwiftUI
import UIKit
import MRTCore

/// A Wheel A spin in flight (or the last one, which keeps the ball seated): set by
/// `RouletteViewModel` once per spin, read every frame by `WheelAView`.
public struct BallSpin {
    public let id: Int
    public let playback: BallPlayback
    /// The spin's start on the frame clock (`TimelineView` dates).
    public let began: Date
    /// The stop-early plan, once the hub's ■ is tapped (shared with the wheel's animation).
    public let control: SpinStopControl

    public init(id: Int, playback: BallPlayback, began: Date, control: SpinStopControl) {
        self.id = id
        self.playback = playback
        self.began = began
        self.control = control
    }
}

/// Wheel A (1.3), walnut and brass with the ball, drawn as the approved Dec 10 motion mockup
/// (plan-1.3/mockups/wheel-a-ball): a fixed bowl (rim, ball track, deflectors, brass pointer),
/// a turning head (pockets, frets, label cone, hub and turret) with upright labels, and the
/// ball from `BallPlayback` (60 Hz keyframes, interpolated linearly). Every size is a fraction
/// of the outer radius R = half the view's side (`WheelATheme`).
public struct WheelAView: View {
    public let categories: [RouletteCategory]
    public let geometry: WheelGeometry
    /// The wheel at rest (degrees). During a spin the frame clock drives the wheel instead, so the
    /// ball and its pocket never drift apart; `rotation` stays observed so the spin's animation
    /// (whose completion ends the spin) still runs.
    public var rotation: Double = 0
    public var ball: BallSpin? = nil
    public var isSpinning = false
    /// Static art: the ball seated in this pocket, no spin.
    public var restingPocket: Int? = nil
    /// False for the label-free static art (small widget, Lock Screen, Control Center).
    public var showsLabels = true
    /// Valentine's Day 2027 theme: velvet rim and hub, champagne metal and pointer.
    public var valentines = false
    /// Any Wheel A seasonal theme (Valentine's plus the six 2027 holidays). Overrides `valentines`.
    public var seasonalHoliday: SeasonalHoliday? = nil

    public init(
        categories: [RouletteCategory],
        geometry: WheelGeometry,
        rotation: Double = 0,
        ball: BallSpin? = nil,
        isSpinning: Bool = false,
        restingPocket: Int? = nil,
        showsLabels: Bool = true,
        valentines: Bool = false,
        seasonalHoliday: SeasonalHoliday? = nil
    ) {
        self.categories = categories
        self.geometry = geometry
        self.rotation = rotation
        self.ball = ball
        self.isSpinning = isSpinning
        self.restingPocket = restingPocket
        self.showsLabels = showsLabels
        self.valentines = valentines
        self.seasonalHoliday = seasonalHoliday
    }

    @Environment(\.colorScheme) private var scheme

    struct Pose: Equatable {
        var wheel: Double
        var ballRadius: Double
        var ballLocal: Double
        var ballOpacity: Double
    }

    public var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            TimelineView(.animation(paused: !isSpinning || ball == nil)) { context in
                content(side: side, pose: pose(at: context.date))
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .background {
            Color.clear.frame(width: 1, height: 1).rotationEffect(.degrees(rotation))
        }
        .accessibilityHidden(true)
    }

    func pose(at date: Date) -> Pose {
        if let ball {
            let stop = ball.control.plan
            let t = isSpinning ? date.timeIntervalSince(ball.began) : .infinity
            let f = ball.playback.frame(at: t, stop: stop)
            return Pose(wheel: isSpinning ? f.wheelAngle : rotation, ballRadius: f.radius,
                        ballLocal: f.localAngle, ballOpacity: isSpinning ? f.opacity : 1)
        }
        if let restingPocket, geometry.segments.indices.contains(restingPocket) {
            return Pose(wheel: rotation, ballRadius: BallPath.restRadius,
                        ballLocal: geometry.segments[restingPocket].midAngle, ballOpacity: 1)
        }
        return Pose(wheel: rotation, ballRadius: BallPath.restRadius, ballLocal: 0, ballOpacity: 0)
    }

    private func content(side: CGFloat, pose: Pose) -> some View {
        let dark = scheme == .dark
        let holiday = seasonalHoliday ?? (valentines ? .valentines : nil)
        let theme = holiday.flatMap { SeasonalTheme.wheelA(for: $0, dark: dark) } ?? WheelATheme.forDarkMode(dark)
        return ZStack {
            WheelABowl(theme: theme).equatable()
            ZStack {
                WheelAHead(hexes: categories.map(\.displayHex), geometry: geometry, theme: theme).equatable()
                if showsLabels {
                    labels(side: side, wheel: pose.wheel)
                }
            }
            .rotationEffect(.degrees(pose.wheel))
            if pose.ballOpacity > 0 {
                WheelABall(radius: pose.ballRadius, worldAngle: pose.ballLocal + pose.wheel)
                    .opacity(pose.ballOpacity)
            }
        }
        .frame(width: side, height: side)
        .allowsHitTesting(false)
        // The frame clock drives every value here; never let the spin's custom animation (or any
        // other transaction) interpolate on top of it, or labels and pockets drift from the ball.
        .transaction { $0.animation = nil }
    }

    private func labels(side: CGFloat, wheel: Double) -> some View {
        let r = side / 2
        let labelRadius = r * WheelATheme.labelRadius
        #if os(tvOS)
        let fontSize = max(23, r * WheelATheme.labelFontSize)
        let scaleFloor = 23 / fontSize
        #else
        let fontSize = r * WheelATheme.labelFontSize
        let scaleFloor: CGFloat = 0.5
        #endif
        return ForEach(geometry.segments) { segment in
            if categories.indices.contains(segment.index) {
                let text = WheelATheme.labelText(categories[segment.index].name)
                let halfSweep = min(segment.sweep, 180) / 2 * .pi / 180
                let width = 2 * labelRadius * CGFloat(sin(halfSweep)) * WheelATheme.labelChordShare
                let flipped = WheelATheme.labelIsFlipped(screenAngle: segment.midAngle + wheel)
                Text(text)
                    .font(.system(size: fontSize, weight: .bold))
                    .foregroundStyle(Color(hex: WheelATheme.label))
                    .multilineTextAlignment(.center)
                    .lineLimit(text.contains("\n") ? 2 : 1)
                    .minimumScaleFactor(scaleFloor)
                    .frame(width: max(width, 1))
                    // Upright on the lower half of the screen; tangential, top toward the rim, elsewhere.
                    .rotationEffect(.degrees(flipped ? 180 : 0))
                    .offset(y: -labelRadius)
                    .rotationEffect(.degrees(segment.midAngle))
            }
        }
    }
}

// MARK: - Layers

/// Point at radius `r` (points) and `angle` (degrees clockwise from 12 o'clock).
private func point(_ c: CGPoint, _ r: CGFloat, _ angle: Double) -> CGPoint {
    let a = angle * .pi / 180
    return CGPoint(x: c.x + r * CGFloat(sin(a)), y: c.y - r * CGFloat(cos(a)))
}

private func ring(_ c: CGPoint, _ r0: CGFloat, _ r1: CGFloat) -> Path {
    var p = Path()
    p.addEllipse(in: CGRect(x: c.x - r1, y: c.y - r1, width: r1 * 2, height: r1 * 2))
    if r0 > 0 { p.addEllipse(in: CGRect(x: c.x - r0, y: c.y - r0, width: r0 * 2, height: r0 * 2)) }
    return p
}

private func sector(_ c: CGPoint, _ r0: CGFloat, _ r1: CGFloat, _ a0: Double, _ a1: Double) -> Path {
    var p = Path()
    p.move(to: point(c, r1, a0))
    p.addRelativeArc(center: c, radius: r1, startAngle: .degrees(a0 - 90), delta: .degrees(a1 - a0))
    p.addLine(to: point(c, r0, a1))
    p.addRelativeArc(center: c, radius: r0, startAngle: .degrees(a1 - 90), delta: .degrees(a0 - a1))
    p.closeSubpath()
    return p
}

/// The category color mixed `amount` with black.
private func shaded(_ hex: String, _ amount: Double) -> Color {
    guard let c = HexColor(hex) else { return .gray }
    let k = 1 - amount
    return Color(.sRGB, red: c.red * k, green: c.green * k, blue: c.blue * k, opacity: 1)
}

/// The fixed bowl: shadow, walnut rim with grain, brass bead, ball track, deflectors, pointer.
private struct WheelABowl: View, Equatable {
    let theme: WheelATheme

    var body: some View {
        Canvas { gc, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let metal = Color(hex: theme.metal)
            gc.drawLayer { layer in
                layer.addFilter(.blur(radius: r * WheelATheme.shadowBlur))
                let y = r * WheelATheme.shadowOffsetY
                layer.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r + y, width: r * 2, height: r * 2)),
                           with: .color(.black.opacity(theme.shadowOpacity)))
            }
            // `rimStops` run outer to inner; the gradient runs inner (start) to outer (end).
            let rimColors = theme.rimStops.isEmpty
                ? [Color(hex: theme.rimInner), Color(hex: theme.rimOuter)]
                : theme.rimStops.reversed().map { Color(hex: $0) }
            gc.fill(ring(c, r * WheelATheme.rimInnerRadius, r), with: .radialGradient(
                Gradient(colors: rimColors), center: c,
                startRadius: r * WheelATheme.rimInnerRadius, endRadius: r), style: FillStyle(eoFill: true))
            var grain = Path()
            for a in stride(from: 0.0, to: 360, by: WheelATheme.grainStep) {
                grain.move(to: point(c, r * 0.905, a)); grain.addLine(to: point(c, r * 0.995, a))
            }
            gc.stroke(grain, with: .color(.white.opacity(WheelATheme.grainOpacity)), lineWidth: max(0.5, r * 0.003))
            let bead = r * WheelATheme.beadRadius
            gc.stroke(Path(ellipseIn: CGRect(x: c.x - bead, y: c.y - bead, width: bead * 2, height: bead * 2)),
                      with: .color(metal), lineWidth: r * WheelATheme.beadWidth)
            gc.fill(ring(c, r * WheelATheme.trackInnerRadius, r * WheelATheme.trackOuterRadius), with: .radialGradient(
                Gradient(colors: [Color(hex: theme.trackInner), Color(hex: theme.trackOuter)]), center: c,
                startRadius: r * WheelATheme.trackInnerRadius, endRadius: r * WheelATheme.trackOuterRadius),
                style: FillStyle(eoFill: true))
            for a in BallPath.deflectorAngles {
                let p = point(c, r * WheelATheme.deflectorRadius, a)
                let s = r * WheelATheme.deflectorSize
                let rad = a * .pi / 180
                let u = CGPoint(x: CGFloat(sin(rad)), y: CGFloat(-cos(rad)))
                let v = CGPoint(x: -u.y, y: u.x)
                var d = Path()
                d.move(to: CGPoint(x: p.x + u.x * s, y: p.y + u.y * s))
                d.addLine(to: CGPoint(x: p.x + v.x * s * 0.6, y: p.y + v.y * s * 0.6))
                d.addLine(to: CGPoint(x: p.x - u.x * s, y: p.y - u.y * s))
                d.addLine(to: CGPoint(x: p.x - v.x * s * 0.6, y: p.y - v.y * s * 0.6))
                d.closeSubpath()
                gc.fill(d, with: .color(metal))
            }
            let half = r * WheelATheme.pointerBaseHalfWidth
            var pointer = Path()
            pointer.move(to: CGPoint(x: c.x - half, y: c.y - r))
            pointer.addLine(to: CGPoint(x: c.x + half, y: c.y - r))
            pointer.addLine(to: CGPoint(x: c.x, y: c.y - r * WheelATheme.pointerTipRadius))
            pointer.closeSubpath()
            gc.fill(pointer, with: .color(Color(hex: theme.pointer)))
        }
    }
}

/// Everything that turns with the wheel except the labels: pockets, label cone, frets, hub, turret.
private struct WheelAHead: View, Equatable {
    let hexes: [String]
    let geometry: WheelGeometry
    let theme: WheelATheme

    var body: some View {
        Canvas { gc, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let metal = Color(hex: theme.metal)
            for segment in geometry.segments {
                let hex = hexes.indices.contains(segment.index) ? hexes[segment.index] : "#808080"
                gc.fill(sector(c, r * WheelATheme.pocketInner, r * WheelATheme.pocketOuter, segment.startAngle, segment.endAngle),
                        with: .color(shaded(hex, WheelATheme.pocketShade)))
                gc.fill(sector(c, r * WheelATheme.coneInner, r * WheelATheme.pocketInner, segment.startAngle, segment.endAngle),
                        with: .color(Color(hex: hex)))
            }
            gc.fill(ring(c, r * WheelATheme.coneInner, r * WheelATheme.pocketInner), with: .radialGradient(
                Gradient(colors: [.black.opacity(WheelATheme.coneShade), .black.opacity(0)]), center: c,
                startRadius: r * WheelATheme.coneInner, endRadius: r * WheelATheme.pocketInner), style: FillStyle(eoFill: true))
            var frets = Path(), hairlines = Path()
            for segment in geometry.segments {
                let a = segment.startAngle
                frets.move(to: point(c, r * WheelATheme.pocketInner, a)); frets.addLine(to: point(c, r * WheelATheme.fretOuter, a))
                hairlines.move(to: point(c, r * WheelATheme.coneInner, a)); hairlines.addLine(to: point(c, r * WheelATheme.pocketInner, a))
            }
            gc.stroke(frets, with: .color(metal), lineWidth: r * WheelATheme.fretWidth)
            gc.stroke(hairlines, with: .color(.white.opacity(WheelATheme.hairlineOpacity)),
                      lineWidth: max(1, r * WheelATheme.hairlineWidth))
            for (radius, width) in [(WheelATheme.fretOuter, 0.01), (WheelATheme.pocketInner, 0.008)] {
                let rr = r * radius
                gc.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                          with: .color(metal), lineWidth: r * width)
            }
            let hub = r * WheelATheme.hubRadius
            let hubRect = CGRect(x: c.x - hub, y: c.y - hub, width: hub * 2, height: hub * 2)
            gc.fill(Path(ellipseIn: hubRect), with: .radialGradient(
                Gradient(colors: [Color(hex: theme.hubInner), Color(hex: theme.hubOuter)]), center: c, startRadius: 0, endRadius: hub))
            gc.stroke(Path(ellipseIn: hubRect), with: .color(metal), lineWidth: r * 0.01)
            let end = r * WheelATheme.spokeEndRadius
            for k in 0..<4 {
                let p = point(c, r * WheelATheme.spokeRadius, Double(k) * 90 + 45)
                var spoke = Path(); spoke.move(to: c); spoke.addLine(to: p)
                gc.stroke(spoke, with: .color(metal), lineWidth: r * WheelATheme.spokeWidth)
                gc.fill(Path(ellipseIn: CGRect(x: p.x - end, y: p.y - end, width: end * 2, height: end * 2)),
                        with: .color(Color(hex: theme.metalHighlight)))
            }
            let knob = r * WheelATheme.knobRadius
            gc.fill(Path(ellipseIn: CGRect(x: c.x - knob, y: c.y - knob, width: knob * 2, height: knob * 2)), with: .color(metal))
        }
    }
}

/// The ball with its contact shadow and highlight, at `radius` (fraction of R) and a screen angle.
private struct WheelABall: View {
    let radius: Double
    let worldAngle: Double

    var body: some View {
        Canvas { gc, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let p = point(c, r * CGFloat(radius), worldAngle)
            let br = r * BallPath.ballRadius
            gc.fill(Path(ellipseIn: CGRect(x: p.x - br * 1.1, y: p.y - br * 0.8, width: br * 2.2, height: br * 2.2)),
                    with: .color(.black.opacity(90.0 / 255)))
            gc.fill(Path(ellipseIn: CGRect(x: p.x - br, y: p.y - br, width: br * 2, height: br * 2)),
                    with: .color(Color(hex: WheelATheme.ball)))
            gc.fill(Path(ellipseIn: CGRect(x: p.x - br * 0.55, y: p.y - br * 0.6, width: br * 0.5, height: br * 0.45)),
                    with: .color(Color(hex: WheelATheme.ballHighlight)))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Static art for widgets

/// `wheel-static-A-{light,dark}-{512,1024}[-nolabels].png`: the same view at rest, the ball seated
/// in the first pocket (Horror) under the pointer, transparent background. For WidgetKit, the
/// Control Center control and Glance (item 5). The label-free art drops only the category labels.
public enum WheelAStaticArt {
    static let sizes = [512, 1024]

    static func fileName(dark: Bool, pixels: Int, labels: Bool = true) -> String {
        "wheel-static-A-\(dark ? "dark" : "light")-\(pixels)\(labels ? "" : "-nolabels").png"
    }

    /// The wheel at rest, ball seated in the Horror pocket under the pointer (also used by the share card).
    /// `labels` false gives the label-free art (small widget, Lock Screen).
    @MainActor public static func view(categories: [RouletteCategory], labels: Bool = true) -> WheelAView? {
        let geometry = WheelGeometry(categories: categories)
        guard !geometry.segments.isEmpty else { return nil }
        let pocket = categories.firstIndex { $0.id == "cat-horror" } ?? 0
        return WheelAView(categories: categories, geometry: geometry,
                          rotation: -geometry.segments[pocket].midAngle, restingPocket: pocket,
                          showsLabels: labels)
    }

    @MainActor static func image(categories: [RouletteCategory], dark: Bool, pixels: Int,
                                 labels: Bool = true) -> UIImage? {
        guard let wheel = view(categories: categories, labels: labels) else { return nil }
        let view = wheel
            .frame(width: CGFloat(pixels), height: CGFloat(pixels))
            .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        renderer.isOpaque = false
        return renderer.uiImage
    }
}

#Preview {
    WheelAView(
        categories: [
            RouletteCategory(id: "cat-horror", name: "Horror", colorHex: "#C25B5E"),
            RouletteCategory(id: "cat-cult", name: "Cult", colorHex: "#8670AE"),
            RouletteCategory(id: "cat-criterion", name: "Criterion", colorHex: "#CFAE63"),
            RouletteCategory(id: "cat-love", name: "Love Hurts", colorHex: "#C66E8E"),
        ],
        geometry: WheelGeometry(segmentCount: 4),
        restingPocket: 0
    )
    .padding(40)
}
