import SwiftUI
import WidgetKit
import MRTCore

struct WatchSpinOfTheDayEntry: TimelineEntry {
    let date: Date
    let data: WatchComplicationEntryData

    init(data: WatchComplicationEntryData) {
        self.date = data.date
        self.data = data
    }

    static var placeholder: WatchSpinOfTheDayEntry {
        WatchSpinOfTheDayEntry(data: WatchComplicationTimeline.placeholderEntry())
    }
}

struct WatchSpinOfTheDayProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchSpinOfTheDayEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchSpinOfTheDayEntry) -> Void) {
        if context.isPreview {
            completion(.placeholder)
            return
        }
        let catalog = Self.loadCatalog()
        let data = WatchComplicationTimeline.entry(for: Date(), catalog: catalog)
        completion(WatchSpinOfTheDayEntry(data: data))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchSpinOfTheDayEntry>) -> Void) {
        let now = Date()
        let catalog = Self.loadCatalog()
        let schedule = WatchComplicationTimeline.buildSpinOfTheDaySchedule(from: now, catalog: catalog)
        let entries = schedule.entries.map(WatchSpinOfTheDayEntry.init(data:))
        completion(Timeline(entries: entries, policy: .after(schedule.refreshAfter)))
    }

    private static func loadCatalog() -> MovieCatalog? {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return LocalCatalog.loadSync(cache: CatalogCache.standard(build: build))
    }
}

struct WatchSpinOfTheDayComplication: Widget {
    let kind = "WatchSpinOfTheDayComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchSpinOfTheDayProvider()) { entry in
            WatchSpinOfTheDayComplicationView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Spin of the Day")
        .description("Today’s deterministic pick from the Movie Roulette Tuesday wheel.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
            .accessoryCorner,
        ])
    }
}

private struct WatchSpinOfTheDayComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchSpinOfTheDayEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                rectangularView
            case .accessoryCircular:
                circularView
            case .accessoryInline:
                inlineView
            case .accessoryCorner:
                cornerView
            default:
                rectangularView
            }
        }
        .widgetURL(entry.data.deepLinkURL)
    }

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle()
                    .fill(Color(watchWidgetHex: entry.data.categoryColorHex))
                    .frame(width: 6, height: 6)
                    .widgetAccentable()
                Text("SPIN OF THE DAY")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(entry.data.movieTitle)
                .font(.headline.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            HStack(spacing: 4) {
                Text(entry.data.categoryName)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(watchWidgetHex: entry.data.categoryColorHex))
                    .widgetAccentable()
                    .lineLimit(1)
                if let year = entry.data.movieYear {
                    Text("• \(String(year))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var circularView: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                WatchMiniWheelGraphic(accentHex: entry.data.categoryColorHex)
                    .frame(width: 24, height: 24)
                    .widgetAccentable()
                Text(shortCategoryTag)
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(2)
        }
    }

    private var inlineView: some View {
        Label {
            Text(entry.data.movieTitle)
        } icon: {
            Image(systemName: "film.fill")
        }
    }

    private var cornerView: some View {
        WatchMiniWheelGraphic(accentHex: entry.data.categoryColorHex)
            .padding(3)
            .widgetAccentable()
            .widgetLabel {
                Text(entry.data.movieTitle)
            }
    }

    private var shortCategoryTag: String {
        let trimmed = entry.data.categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "MRT" }
        return String(trimmed.prefix(4)).uppercased()
    }
}
