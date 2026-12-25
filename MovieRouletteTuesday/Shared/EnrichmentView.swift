import SwiftUI
import MRTCore

/// Holds the live `enrichment.json` catalog: initializes immediately from the cached
/// remote copy (or bundled fallback), then refreshes from GitHub in the background.
@MainActor
@Observable
final class EnrichmentCatalogStore {
    private(set) var catalog: EnrichmentCatalog
    private let refresher: RemoteResourceRefresher<EnrichmentCatalog>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var lastRefresh: ContinuousClock.Instant?
    static let refreshMinInterval: Duration = .seconds(15)

    init(
        cache: RemoteResourceCache? = nil,
        refresher: RemoteResourceRefresher<EnrichmentCatalog>? = nil,
        bundle: Bundle = .main
    ) {
        self.refresher = refresher
        self.catalog = LocalRemoteResource.loadSync(
            cache: cache,
            bundle: bundle,
            resourceName: "enrichment",
            decode: EnrichmentValidator.decodeValidated
        ) ?? .empty
    }

    func refresh(force: Bool = false) async {
        guard let refresher else { return }
        if let refreshTask { await refreshTask.value; return }
        let now = ContinuousClock.now
        if !force, let last = lastRefresh, now - last < Self.refreshMinInterval { return }
        lastRefresh = now
        let task = Task { [weak self] in
            guard let fresh = try? await refresher.refresh() else { return }
            guard let self, fresh != self.catalog else { return }
            self.catalog = fresh
        }
        refreshTask = task
        await task.value
        refreshTask = nil
    }
}

/// App-wide enrichment catalog: cached remote copy or bundled `enrichment.json` fallback,
/// refreshed from GitHub in the background. Reading `shared` inside a SwiftUI view
/// tracks updates automatically via `EnrichmentCatalogStore`.
enum AppEnrichment {
    @MainActor static let store = EnrichmentCatalogStore(
        cache: AppCatalog.enrichmentCache(),
        refresher: AppCatalog.enrichmentRefresher()
    )

    @MainActor static var shared: EnrichmentCatalog { store.catalog }

    @MainActor static func refreshRemote() async {
        await store.refresh()
    }

    static func load(from bundle: Bundle) -> EnrichmentCatalog {
        guard let url = bundle.url(forResource: "enrichment", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(EnrichmentCatalog.self, from: data) else {
            return .empty
        }
        return decoded
    }
}

/// Synopsis text followed by wrapping tappable tag chips, shared by MoviePageView
/// and EpisodeDetailView's Movie Discussed card.
struct EnrichmentContentView: View {
    let entry: MovieEnrichment
    let tags: [String]
    var synopsisAccessibilityID: String = "movie-synopsis-text"
    var onSelectTag: (String) -> Void = { AppRouter.shared.openTagFilter($0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(entry.synopsis)
                .font(.body)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(synopsisAccessibilityID)

            if !tags.isEmpty {
                EnrichmentTagChipsView(tags: tags, onSelectTag: onSelectTag)
            }
        }
    }
}

/// Wrapping flow of teal pill buttons for movie enrichment tags (preserves
/// `enrichment.json` file order).
struct EnrichmentTagChipsView: View {
    let tags: [String]
    let onSelectTag: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.valentinesTheme) private var valentines

    var body: some View {
        let dark = colorScheme == .dark
        TagWrapLayout(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(tags, id: \.self) { tag in
                let label = EnrichmentCatalog.displayLabel(forTag: tag)
                Button {
                    onSelectTag(tag)
                } label: {
                    Text(label)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(valentines
                            ? Color(hex: dark ? ValentinesPalette.chipTextDark : ValentinesPalette.chipTextLight)
                            : Brand.accentTeal)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            valentines
                            ? Color(hex: dark ? ValentinesPalette.chipFillDark : ValentinesPalette.chipFillLight)
                            : Brand.teal.opacity(dark ? 0.22 : 0.14),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityHint("Filters movies by \(label)")
                .accessibilityIdentifier("tag-chip-\(tag)")
            }
        }
    }
}

/// Left-to-right wrapping layout for tag chips.
struct TagWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
