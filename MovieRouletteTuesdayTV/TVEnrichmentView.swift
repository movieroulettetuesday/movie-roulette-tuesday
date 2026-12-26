import SwiftUI
import MRTCore
import MRTShared

/// App-wide Apple TV enrichment catalog: cached remote copy or bundled `enrichment.json`
/// fallback, refreshed from GitHub in the background. Reading `shared` inside a SwiftUI view
/// tracks updates automatically via `EnrichmentCatalogStore`.
enum TVEnrichment {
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

/// Routing for a tag chip selected on a Movie or Episode page: the Movies tab shows that
/// single tag as its active filter (same `AppRouter.pendingTagFilter` hand-off as iOS).
@MainActor
enum TVTagFilterRoute {
    static func open(_ tag: String) {
        AppRouter.shared.openTagFilter(tag)
    }
}

/// Synopsis text followed by wrapping focusable tag chips (1.3 parity with iOS
/// `EnrichmentContentView`). Shown only for visible (`high` + `medium`) entries.
struct TVEnrichmentContentView: View {
    let entry: MovieEnrichment
    let tags: [String]
    var synopsisAccessibilityID: String = "tv.movie.synopsis.text"
    var onSelectTag: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    private var theme: TVTheme { TVTheme(scheme: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text(entry.synopsis)
                .font(.system(size: 30))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(synopsisAccessibilityID)
            if !tags.isEmpty {
                TVEnrichmentTagChipsView(tags: tags, onSelectTag: onSelectTag)
            }
        }
    }
}

/// Wrapping flow of teal pill buttons for movie enrichment tags (preserves
/// `enrichment.json` file order). Select on a chip filters the Movies tab by that tag.
struct TVEnrichmentTagChipsView: View {
    let tags: [String]
    let onSelectTag: (String) -> Void

    var body: some View {
        TVTagWrapLayout(horizontalSpacing: DS.Space.l, verticalSpacing: DS.Space.l) {
            ForEach(tags, id: \.self) { tag in
                TVTagChipButton(tag: tag) { onSelectTag(tag) }
            }
        }
        .focusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.enrichment.tags")
    }
}

private struct TVTagChipButton: View {
    let tag: String
    let action: () -> Void

    var body: some View {
        let label = EnrichmentCatalog.displayLabel(forTag: tag)
        Button(action: action) {
            Text(label)
        }
        .buttonStyle(TVTagChipButtonStyle())
        .accessibilityLabel(label)
        .accessibilityHint("Filters movies by \(label)")
        .accessibilityIdentifier("tv.tag-chip-\(tag)")
    }
}

/// Soft teal capsule (iOS chip style) that turns white with a teal glow under focus.
struct TVTagChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TVTagChip(configuration: configuration)
    }

    private struct TVTagChip: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused
        @Environment(\.colorScheme) private var scheme
        @Environment(\.seasonalHoliday) private var seasonalHoliday

        var body: some View {
            let theme = TVTheme(scheme: scheme)
            let palette = seasonalHoliday.flatMap { SeasonalTheme.palette(for: $0) }
            let dark = scheme == .dark
            configuration.label
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(isFocused ? theme.ink : (palette.map { Color(hex: $0.chipTextHex(dark: dark)) } ?? Brand.accentTeal))
                .padding(.horizontal, DS.Space.xl)
                .padding(.vertical, DS.Space.m)
                .background(
                    Capsule().fill(isFocused ? Color.white : (palette.map { Color(hex: $0.chipFillHex(dark: dark)) }
                        ?? Brand.teal.opacity(scheme == .dark ? 0.22 : 0.14)))
                )
                .overlay(Capsule().strokeBorder(theme.teal.opacity(isFocused ? 0.9 : 0), lineWidth: 4))
                .shadow(color: theme.teal.opacity(isFocused ? 0.7 : 0), radius: isFocused ? 20 : 0)
                .scaleEffect(isFocused ? (configuration.isPressed ? 1.03 : 1.08) : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}

/// "Synopsis" card on the tvOS movie page. Renders nothing for `low`-confidence or
/// missing entries (no heading, card, or gap).
struct TVSynopsisCard: View {
    let movieID: String
    var onSelectTag: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    private var theme: TVTheme { TVTheme(scheme: scheme) }

    var body: some View {
        if let entry = TVEnrichment.shared.visibleEntry(forMovieID: movieID) {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                Text("Synopsis")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(theme.text)
                    .accessibilityIdentifier("tv.movie.synopsis.heading")
                TVEnrichmentContentView(
                    entry: entry,
                    tags: TVEnrichment.shared.visibleTags(forMovieID: movieID),
                    synopsisAccessibilityID: "tv.movie.synopsis.text",
                    onSelectTag: onSelectTag
                )
            }
            .padding(DS.Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tv.movie.synopsis")
        }
    }
}

/// Active enrichment tag filter pill on the Movies tab (dark teal, white label + x).
/// Focusable; Select on it clears the tag filter.
struct TVActiveTagFilterPill: View {
    let tag: String
    let clear: () -> Void

    var body: some View {
        let label = EnrichmentCatalog.displayLabel(forTag: tag)
        Button(action: clear) {
            TVActiveTagFilterPillLabel(label: label)
        }
        .buttonStyle(TVPlainButtonStyle())
        .accessibilityLabel("Tag: \(label)")
        .accessibilityHint("Removes this tag filter")
        .accessibilityIdentifier("tv.movies.activeTagFilter")
    }
}

private struct TVActiveTagFilterPillLabel: View {
    let label: String
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        HStack(spacing: DS.Space.m) {
            Text(label)
            Image(systemName: "xmark.circle.fill")
                .accessibilityHidden(true)
        }
        .font(.system(size: 28, weight: .semibold))
        .foregroundStyle(isFocused ? TVPalette.ink : Color.white)
        .padding(.horizontal, DS.Space.xl)
        .padding(.vertical, DS.Space.m)
        .background(Capsule().fill(isFocused ? Color.white : Brand.tealDark))
        .overlay(Capsule().strokeBorder(Brand.teal.opacity(isFocused ? 0.9 : 0), lineWidth: 4))
        .shadow(color: Brand.teal.opacity(isFocused ? 0.7 : 0), radius: isFocused ? 20 : 0)
        .scaleEffect(isFocused ? 1.08 : 1)
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// Left-to-right wrapping layout for tag chips.
struct TVTagWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 16
    var verticalSpacing: CGFloat = 16

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 1200
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            x += size.width + horizontalSpacing
            widest = max(widest, x - horizontalSpacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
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
