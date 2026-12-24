import SwiftUI
import MRTCore
import MRTShared

/// App-wide dinner catalog: cached remote copy or bundled `dinners.json` fallback,
/// refreshed from GitHub in the background.
enum AppDinners {
    @MainActor static let store = DinnerCatalogStore(
        cache: AppCatalog.dinnersCache(),
        refresher: AppCatalog.dinnersRefresher()
    )

    @MainActor static var shared: DinnerCatalog { store.catalog }

    @MainActor static func refreshRemote() async {
        await store.refresh()
    }

    static func load(from bundle: Bundle) -> DinnerCatalog {
        guard let url = bundle.url(forResource: "dinners", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? DinnerCatalog.decode(data) else {
            return .empty
        }
        return decoded
    }
}

/// 1.3 "What We Had for Dinner" (Option A, always expanded) on the episode page.
/// Main, Sides and Dessert rows, each omitted when its list is empty.
/// Only shown when `DinnerCatalog.visibleDinner` returns a dinner.
struct DinnerSection: View {
    let dinner: EpisodeDinner

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        CleanProSection("What We Had for Dinner") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(dinner.rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Divider()
                            .padding(.leading, 50)
                            .padding(.vertical, 11)
                    }
                    DinnerRowView(row: row, colorScheme: colorScheme)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("episode-dinner-card")
        }
    }
}

private struct DinnerRowView: View {
    let row: DinnerRow
    let colorScheme: ColorScheme

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: row.kind.symbolName)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(Brand.accentTeal)
                .frame(width: 38, height: 38)
                .background(
                    Brand.teal.opacity(colorScheme == .dark ? 0.22 : 0.14),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(row.label.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(0.4)
                    .foregroundStyle(.secondary)
                Text(row.text)
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.label): \(row.items.joined(separator: ", "))")
        .accessibilityIdentifier("episode-dinner-row-\(row.kind.rawValue)")
    }
}
