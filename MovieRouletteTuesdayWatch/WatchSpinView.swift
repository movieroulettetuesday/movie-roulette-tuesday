import SwiftUI
import WatchKit
import MRTCore

struct WatchSpinView: View {
    let catalogStore: WatchCatalogStore

    @State private var rotation: Double = 0
    @State private var isSpinning = false
    @State private var revealedOutcome: WatchSpinOutcome?
    @State private var crownValue: Double = 0
    @State private var lastCrownTrigger: Double = 0

    private var categories: [RouletteCategory] {
        catalogStore.categories
    }

    var body: some View {
        GeometryReader { proxy in
            let wheelSize = min(proxy.size.width * 0.84, proxy.size.height * 0.72)

            VStack(spacing: 6) {
                if categories.isEmpty {
                    if let error = catalogStore.loadError {
                        VStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(WatchTheme.peach)
                            Text(error)
                                .font(.caption2)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 8)
                    } else {
                        ProgressView("Loading…")
                    }
                } else {
                    ZStack(alignment: .top) {
                        WatchWheelCanvas(
                            categories: categories,
                            rotation: rotation
                        )
                        .frame(width: wheelSize, height: wheelSize)
                        .onTapGesture {
                            triggerSpin()
                        }

                        // Fixed 12 o'clock pointer
                        WatchPointerTriangle()
                            .fill(WatchTheme.pointer)
                            .frame(width: 14, height: 11)
                            .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
                            .offset(y: -3)

                        // Center hub button
                        Button(action: triggerSpin) {
                            ZStack {
                                Circle()
                                    .fill(WatchTheme.hubDisc)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(WatchTheme.teal, lineWidth: 2.5)
                                    )
                                Text(isSpinning ? "…" : "SPIN")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(WatchTheme.teal)
                            }
                            .frame(width: wheelSize * 0.34, height: wheelSize * 0.34)
                        }
                        .buttonStyle(.plain)
                        .disabled(isSpinning)
                        .frame(width: wheelSize, height: wheelSize)
                    }
                    .frame(width: wheelSize, height: wheelSize)

                    Button(action: triggerSpin) {
                        Label(isSpinning ? "Spinning…" : "Spin Wheel", systemImage: "die.face.5.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WatchTheme.teal)
                    .disabled(isSpinning)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("MRT")
        .focusable()
        .digitalCrownRotation(
            $crownValue,
            from: -100,
            through: 100,
            by: 1,
            sensitivity: .medium,
            isContinuous: true,
            isHapticFeedbackEnabled: false
        )
        .onChange(of: crownValue) { _, newValue in
            guard !isSpinning, !categories.isEmpty else { return }
            if abs(newValue - lastCrownTrigger) >= 4.0 {
                lastCrownTrigger = newValue
                triggerSpin()
            }
        }
        .sheet(item: $revealedOutcome) { outcome in
            WatchRevealSheet(
                outcome: outcome,
                onSpinAgain: {
                    revealedOutcome = nil
                    Task {
                        try? await Task.sleep(for: .milliseconds(250))
                        triggerSpin()
                    }
                }
            )
        }
    }

    private func triggerSpin() {
        guard !isSpinning, !categories.isEmpty else { return }
        guard let outcome = catalogStore.performSpin(from: rotation) else { return }

        isSpinning = true
        WKInterfaceDevice.current().play(.start)

        let duration: Double = 2.4
        withAnimation(.timingCurve(0.12, 0.85, 0.20, 1.0, duration: duration)) {
            rotation = outcome.targetRotation
        }

        Task {
            // Light rhythmic haptic ticks while decelerating
            let tickDelaysMs: [UInt64] = [350, 350, 400, 450, 500]
            for delay in tickDelaysMs {
                try? await Task.sleep(for: .milliseconds(delay))
                WKInterfaceDevice.current().play(.click)
            }
            try? await Task.sleep(for: .milliseconds(400))
            WKInterfaceDevice.current().play(.success)
            isSpinning = false
            revealedOutcome = outcome
        }
    }
}

private struct WatchWheelCanvas: View {
    let categories: [RouletteCategory]
    let rotation: Double

    var body: some View {
        let geometry = WheelGeometry(categories: categories)
        ZStack {
            Circle()
                .strokeBorder(WatchTheme.rim, lineWidth: 3)

            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 - 3

                for segment in geometry.segments {
                    guard categories.indices.contains(segment.index) else { continue }
                    let category = categories[segment.index]
                    let hex = CategoryPalette.hex(forCategoryId: category.id, catalogHex: category.colorHex)

                    // WheelGeometry measures 0 deg at 12 o'clock clockwise; SwiftUI Path 0 deg is 3 o'clock.
                    let start = Angle.degrees(segment.startAngle - 90)
                    let end = Angle.degrees(segment.endAngle - 90)

                    var slice = Path()
                    slice.move(to: center)
                    slice.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
                    slice.closeSubpath()

                    context.fill(slice, with: .color(Color(hex: hex)))
                    context.stroke(slice, with: .color(.black.opacity(0.35)), lineWidth: 1)
                }
            }
            .rotationEffect(.degrees(rotation))
        }
    }
}

private struct WatchPointerTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

private struct WatchRevealSheet: View {
    let outcome: WatchSpinOutcome
    let onSpinAgain: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var categoryHex: String {
        CategoryPalette.hex(forCategoryId: outcome.category.id, catalogHex: outcome.category.colorHex)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(outcome.category.displayName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.labelColor(onHex: categoryHex))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: categoryHex), in: Capsule())

                Text(outcome.movie.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                Text("\(String(outcome.movie.year)) • \(outcome.movie.genre)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let providers = streamingSummary(for: outcome.movie) {
                    Label(providers, systemImage: "tv")
                        .font(.caption2)
                        .foregroundStyle(WatchTheme.peach)
                }

                Button(action: onSpinAgain) {
                    Label("Spin Again", systemImage: "arrow.trianglehead.2.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .tint(WatchTheme.teal)
                .padding(.top, 4)

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
    }

    private func streamingSummary(for movie: Movie) -> String? {
        guard let streaming = movie.streaming, !streaming.isEmpty else { return nil }
        let names = (streaming.stream + streaming.free).map(\.name)
        if !names.isEmpty {
            return "Stream: " + names.prefix(3).joined(separator: ", ")
        }
        let rentBuy = (streaming.rent + streaming.buy).map(\.name)
        if !rentBuy.isEmpty {
            return "Rent/Buy: " + rentBuy.prefix(2).joined(separator: ", ")
        }
        return nil
    }
}
