import SwiftUI
import MRTCore
import MRTShared

/// App-wide Apple TV dinner catalog: cached remote copy or bundled `dinners.json` fallback,
/// refreshed from GitHub in the background. Reading `shared` inside a SwiftUI view
/// tracks updates automatically via `DinnerCatalogStore`.
enum TVDinners {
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

/// 1.3 "What We Had for Dinner" (Option A, always expanded) on the Apple TV episode page,
/// between the episode description and "Movie Discussed". Same rules as iOS `DinnerSection`:
/// Main, Sides and Dessert rows, each omitted when its list is empty; the raw `description`
/// is never shown. The caller only inserts it when `DinnerCatalog.visibleDinner` returns a
/// dinner, so `not_found` and empty episodes leave no heading, card or gap.
struct TVDinnerSection: View {
    let dinner: EpisodeDinner

    @Environment(\.colorScheme) private var scheme
    private var theme: TVTheme { TVTheme(scheme: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("What We Had for Dinner")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(theme.text)
                .accessibilityIdentifier("tv.episode.dinner.heading")
            VStack(alignment: .leading, spacing: 0) {
                let rows = dinner.rows
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Rectangle()
                            .fill(theme.cardStroke)
                            .frame(height: 2)
                            .padding(.leading, 96)
                            .padding(.vertical, DS.Space.l)
                    }
                    TVDinnerRowView(row: row)
                }
            }
            .padding(.horizontal, DS.Space.xxl)
            .padding(.vertical, DS.Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous)
                    .strokeBorder(theme.cardStroke, lineWidth: 2)
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tv.episode.dinner.card")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.episode.dinner")
    }
}

private struct TVDinnerRowView: View {
    let row: DinnerRow

    @Environment(\.colorScheme) private var scheme
    private var theme: TVTheme { TVTheme(scheme: scheme) }

    var body: some View {
        HStack(alignment: .center, spacing: DS.Space.xl) {
            Image(systemName: row.kind.symbolName)
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(Brand.accentTeal)
                .frame(width: 72, height: 72)
                .background(
                    Brand.teal.opacity(scheme == .dark ? 0.22 : 0.14),
                    in: RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(row.label.uppercased())
                    .font(.system(size: 24, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(theme.secondary)
                Text(row.text)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.label): \(row.items.joined(separator: ", "))")
        .accessibilityIdentifier("tv.episode.dinner.row-\(row.kind.rawValue)")
    }
}
