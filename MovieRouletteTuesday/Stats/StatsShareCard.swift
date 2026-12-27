import SwiftUI
import MRTCore

/// Branded Stats card, rendered with `ImageRenderer` and shared via `ShareLink`.
/// Follows the app appearance (light or dark), matching the Wheel A spin card.
struct StatsShareCardView: View {
    enum Style: Equatable {
        case light, dark

        static func resolve(scheme: ColorScheme) -> Style {
            scheme == .dark ? .dark : .light
        }

        var isDark: Bool { self == .dark }
    }

    let facts: StatsShareFacts
    var categories: [RouletteCategory] = []
    var style: Style = .light

    static let size = CGSize(width: 360, height: 450)
    static let wheelSide: CGFloat = 168

    private var ink: Color { style.isDark ? .white : Color(hex: "#14181A") }
    private var secondaryInk: Color { style.isDark ? .white.opacity(0.75) : Color(hex: "#14181A").opacity(0.65) }
    private var panelFill: Color { style.isDark ? Color(hex: "#182022") : .white }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let wheel = WheelAStaticArt.view(categories: categories) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: Self.wheelSide)
                    .overlay { wheel.aspectRatio(1, contentMode: .fit) }
                    .padding(.top, 8)
                    .layoutPriority(-1)
            }
            factsPanel
                .padding(.top, categories.isEmpty ? 12 : -12)
                .zIndex(1)
            Spacer(minLength: 2).layoutPriority(-2)
            Text("Movie Roulette Tuesday")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(secondaryInk)
                .padding(.top, 8)
        }
        .padding(.top, 24)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            LinearGradient(
                colors: (style.isDark ? CleanProColors.backgroundDark : CleanProColors.backgroundLight).map { Color(hex: $0) },
                startPoint: .top, endPoint: .bottom
            )
        }
        .environment(\.colorScheme, style.isDark ? .dark : .light)
    }

    private var factsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MY STATS")
                .font(.system(size: 13, weight: .bold))
                .tracking(2)
                .foregroundStyle(Color(hex: style.isDark ? CleanProColors.headingDark : CleanProColors.headingLight))
                .frame(maxWidth: .infinity)
            factRow("Top category", facts.topCategoryName)
            factRow("Favorite decade", facts.favoriteDecade)
            factRow("Movies watched", facts.watchedLabel)
            factRow("Average rating", facts.averageStars == nil ? "—" : "\(facts.averageLabel) ★")
        }
        .padding(.top, 12)
        .padding(.bottom, 16)
        .padding(.horizontal, 16)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(panelFill)
                .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
                .shadow(color: .black.opacity(0.08), radius: 14, y: 8)
        }
    }

    private func factRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(secondaryInk)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ink)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image("BrandMark")
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 0) {
                Text("Movie Roulette")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(ink)
                Text("Tuesday")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color(hex: style.isDark ? CleanProColors.peach : CleanProColors.headingLight))
            }
            Spacer()
        }
    }
}

@MainActor
enum StatsShareCardRenderer {
    static func uiImage(
        facts: StatsShareFacts,
        categories: [RouletteCategory],
        scheme: ColorScheme
    ) -> UIImage? {
        let card = StatsShareCardView(
            facts: facts,
            categories: categories,
            style: .resolve(scheme: scheme)
        )
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.proposedSize = ProposedViewSize(StatsShareCardView.size)
        return renderer.uiImage
    }

    static func image(
        facts: StatsShareFacts,
        categories: [RouletteCategory],
        scheme: ColorScheme
    ) -> Image? {
        uiImage(facts: facts, categories: categories, scheme: scheme).map { Image(uiImage: $0) }
    }
}
