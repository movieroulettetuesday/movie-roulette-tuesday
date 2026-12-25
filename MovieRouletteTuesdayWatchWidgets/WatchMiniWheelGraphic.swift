import SwiftUI
import WidgetKit
import MRTCore

/// Lightweight pure-SwiftUI vector MRT wheel badge for watchOS complications.
/// Uses vector `Path` wedges rather than bitmaps so it stays well under
/// WidgetKit's pixel-area cap and adapts cleanly to full-color and accented faces.
struct WatchMiniWheelGraphic: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    var accentHex: String? = nil

    private static let wedgeHexes: [String] = [
        "#E07A5F",
        "#6D597A",
        "#3D9991",
        "#E9C46A",
        "#B56576",
        "#457B9D",
        "#81B29A",
        "#F4A261",
    ]

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let radius = size * 0.44
            let count = Self.wedgeHexes.count
            let step = (2.0 * Double.pi) / Double(count)

            ZStack {
                ForEach(0..<count, id: \.self) { index in
                    let start = Double(index) * step - Double.pi / 2
                    let end = start + step
                    Path { path in
                        path.move(to: center)
                        path.addArc(
                            center: center,
                            radius: radius,
                            startAngle: .radians(start),
                            endAngle: .radians(end),
                            clockwise: false
                        )
                        path.closeSubpath()
                    }
                    .fill(wedgeColor(at: index))
                }

                Circle()
                    .stroke(rimColor, lineWidth: max(1.2, size * 0.06))
                    .frame(width: radius * 2, height: radius * 2)

                Circle()
                    .fill(hubColor)
                    .frame(width: size * 0.28, height: size * 0.28)
                    .overlay(
                        Circle()
                            .stroke(rimColor, lineWidth: max(0.8, size * 0.04))
                    )

                // Top pointer triangle
                Path { path in
                    let tipY = center.y - radius + size * 0.06
                    let baseY = center.y - radius - size * 0.07
                    let halfW = size * 0.09
                    path.move(to: CGPoint(x: center.x, y: tipY))
                    path.addLine(to: CGPoint(x: center.x - halfW, y: baseY))
                    path.addLine(to: CGPoint(x: center.x + halfW, y: baseY))
                    path.closeSubpath()
                }
                .fill(pointerColor)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func wedgeColor(at index: Int) -> Color {
        if renderingMode == .fullColor {
            return Color(watchWidgetHex: Self.wedgeHexes[index % Self.wedgeHexes.count])
        }
        return index.isMultiple(of: 2) ? Color.primary.opacity(0.85) : Color.primary.opacity(0.35)
    }

    private var rimColor: Color {
        renderingMode == .fullColor ? Color(watchWidgetHex: CleanProColors.rimDark[1]) : Color.primary
    }

    private var hubColor: Color {
        if renderingMode == .fullColor {
            let hex = accentHex ?? CleanProColors.hubTealDark
            return Color(watchWidgetHex: hex)
        }
        return Color.primary.opacity(0.9)
    }

    private var pointerColor: Color {
        renderingMode == .fullColor ? Color(watchWidgetHex: CleanProColors.pointerDark) : Color.primary
    }
}

extension Color {
    init(watchWidgetHex hex: String, fallback: Color = .teal) {
        guard let parsed = HexColor(hex) else {
            self = fallback
            return
        }
        self = Color(.sRGB, red: parsed.red, green: parsed.green, blue: parsed.blue, opacity: parsed.alpha)
    }
}
