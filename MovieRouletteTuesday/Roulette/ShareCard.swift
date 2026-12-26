import SwiftUI
import MRTCore

/// Branded result card, rendered to an image with `ImageRenderer` and shared
/// via `ShareLink`. Fixed 4:5 layout (1080×1350 px at scale 3): brand header, the labeled
/// Wheel A at rest, then the result panel overlapping the wheel's lower rim. The card follows
/// the app's appearance (light or dark); the Infamous Jackpot card is always the dark gold one.
struct ShareCardView: View {
    /// The card's look. The jackpot keeps its own dark gold look in either appearance.
    enum Style: Equatable {
        case light, dark, jackpot

        static func resolve(isJackpot: Bool, scheme: ColorScheme) -> Style {
            isJackpot ? .jackpot : (scheme == .dark ? .dark : .light)
        }

        var isDark: Bool { self != .light }
    }

    let title: String
    let year: Int
    let categoryName: String
    let categoryHex: String
    let episodeText: String
    var style: Style = .light
    /// The wheel's categories (the labeled Wheel A art); empty leaves the wheel out.
    var categories: [RouletteCategory] = []

    static let size = CGSize(width: 360, height: 450)
    /// The wheel's side when the card has room (shrinks for long titles).
    static let wheelSide: CGFloat = 176
    static let wheelOverlap: CGFloat = 14

    private var isJackpot: Bool { style == .jackpot }
    private var ink: Color { style.isDark ? .white : Color(hex: "#14181A") }
    private var secondaryInk: Color { style.isDark ? .white.opacity(0.75) : Color(hex: "#14181A").opacity(0.65) }
    private var panelFill: Color {
        switch style {
        case .light: .white
        case .dark: Color(hex: "#182022")
        case .jackpot: Color(hex: "#1C2427")
        }
    }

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
            resultPanel
                .padding(.top, categories.isEmpty ? 12 : -Self.wheelOverlap)
                .zIndex(1)
            Spacer(minLength: 2).layoutPriority(-2)
            Label(episodeText, systemImage: "mic.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(hex: "#14181A"))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, DS.Space.l)
                .padding(.vertical, DS.Space.s)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(colors: [Color(hex: CleanProColors.peach), Color(hex: "#F9D3AE")],
                                   startPoint: .leading, endPoint: .trailing),
                    in: Capsule()
                )
            Text("Spun in the Movie Roulette Tuesday app")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(secondaryInk)
                .padding(.top, 8)
        }
        .padding(.top, 24)
        .padding(.horizontal, 24)
        .padding(.bottom, DS.Space.l)
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            LinearGradient(
                colors: (style.isDark ? CleanProColors.backgroundDark : CleanProColors.backgroundLight).map { Color(hex: $0) },
                startPoint: .top, endPoint: .bottom
            )
        }
        .overlay {
            if isJackpot {
                RoundedRectangle(cornerRadius: 0).strokeBorder(Brand.jackpotGold, lineWidth: 6)
            }
        }
        .environment(\.colorScheme, style.isDark ? .dark : .light)
    }

    private var resultPanel: some View {
        VStack(spacing: DS.Space.xs) {
            Text(isJackpot ? "💀 INFAMOUS JACKPOT 💀" : "TONIGHT'S SPIN")
                .font(.system(size: 13, weight: .bold))
                .tracking(2)
                .foregroundStyle(isJackpot ? Brand.jackpotGold : Color(hex: style.isDark ? CleanProColors.headingDark : CleanProColors.headingLight))
            Text(title)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(isJackpot ? Brand.jackpotGold : ink)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.5)
            Text(verbatim: "\(year)")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(secondaryInk)
            Text(categoryName.uppercased())
                .font(.system(size: 12, weight: .bold))
                .tracking(1)
                .foregroundStyle(Color.labelColor(onHex: categoryHex))
                .padding(.horizontal, 12)
                .padding(.vertical, DS.Space.s)
                .background(Color(hex: categoryHex), in: Capsule())
                .padding(.top, DS.Space.xs)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.bottom, DS.Space.l)
        .padding(.horizontal, 16)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(panelFill)
                .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
                .shadow(color: .black.opacity(0.08), radius: 14, y: 8)
        }
    }

    private var header: some View {
        HStack(spacing: DS.Space.s) {
            Image("BrandMark")
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous))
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
enum ShareCardRenderer {
    /// The card as a 1080×1350 image (scale 3). `scheme` is the app's current appearance; the
    /// jackpot card ignores it and stays dark gold.
    static func uiImage(for reveal: RouletteViewModel.Reveal, episodeText: String,
                        categories: [RouletteCategory], scheme: ColorScheme) -> UIImage? {
        let card = ShareCardView(
            title: reveal.movie.title,
            year: reveal.movie.year,
            categoryName: reveal.category.displayName,
            categoryHex: reveal.category.displayHex,
            episodeText: episodeText,
            style: .resolve(isJackpot: reveal.isJackpot, scheme: scheme),
            categories: categories
        )
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.proposedSize = ProposedViewSize(ShareCardView.size)
        return renderer.uiImage
    }

    static func image(for reveal: RouletteViewModel.Reveal, episodeText: String,
                      categories: [RouletteCategory], scheme: ColorScheme) -> Image? {
        uiImage(for: reveal, episodeText: episodeText, categories: categories, scheme: scheme).map { Image(uiImage: $0) }
    }
}

#Preview {
    ShareCardView(
        title: "The Outsiders", year: 1983, categoryName: "Listener Picks", categoryHex: "#5E7DC0",
        episodeText: "Discussed on The Outsiders (S4E34)"
    )
}
