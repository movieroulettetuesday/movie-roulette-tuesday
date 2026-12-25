import SwiftUI
import WidgetKit
import MRTCore

struct WatchQuickSpinEntry: TimelineEntry {
    let date: Date
}

struct WatchQuickSpinProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchQuickSpinEntry {
        WatchQuickSpinEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchQuickSpinEntry) -> Void) {
        completion(WatchQuickSpinEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchQuickSpinEntry>) -> Void) {
        let entry = WatchQuickSpinEntry(date: Date())
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct WatchQuickSpinComplication: Widget {
    let kind = "WatchQuickSpinComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchQuickSpinProvider()) { _ in
            WatchQuickSpinComplicationView()
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Spin the Wheel")
        .description("Jump straight to the Movie Roulette Tuesday wheel.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
            .accessoryCorner,
        ])
    }
}

private struct WatchQuickSpinComplicationView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularView
            case .accessoryRectangular:
                rectangularView
            case .accessoryInline:
                inlineView
            case .accessoryCorner:
                cornerView
            default:
                circularView
            }
        }
        .widgetURL(WatchComplicationTimeline.quickSpinURL)
    }

    private var circularView: some View {
        ZStack {
            AccessoryWidgetBackground()
            WatchMiniWheelGraphic()
                .padding(5)
                .widgetAccentable()
        }
    }

    private var rectangularView: some View {
        HStack(spacing: 8) {
            WatchMiniWheelGraphic()
                .frame(width: 34, height: 34)
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 2) {
                Text("Spin the Wheel")
                    .font(.headline.weight(.semibold))
                    .lineLimit(1)
                Text("Movie Roulette")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var inlineView: some View {
        Label("Spin Movie Roulette", systemImage: "dial.medium.fill")
    }

    private var cornerView: some View {
        WatchMiniWheelGraphic()
            .padding(3)
            .widgetAccentable()
            .widgetLabel {
                Text("Spin MRT")
            }
    }
}
