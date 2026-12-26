import SwiftUI
import MRTCore

/// Bottom sheet shown after the wheel stops.
struct RevealSheet: View {
    let reveal: RouletteViewModel.Reveal
    let catalog: MovieCatalog?
    var episodesByGUID: [String: PodcastEpisode] = [:]
    var showArtworkURL: URL? = nil
    let onSpinAgain: () -> Void
    /// True when presented from a regular-width window (iPad): a full form
    /// sheet instead of the iPhone's partial-height detent.
    var presenterIsRegularWidth = false

    @State private var shareImage: Image?
    @Environment(\.colorScheme) private var colorScheme

    private var movie: Movie { reveal.movie }
    private var episodeText: String {
        EpisodeLabel.discussedText(for: movie, episodesByGUID: episodesByGUID)
    }

    private var spinCountText: String {
        reveal.spinCount == 1
            ? "First spin"
            : "Spun \(reveal.spinCount) times"
    }

    var body: some View {
        NavigationStack {
            // Scroll only when the content doesn't fit the detent (longest
            // titles at large Dynamic Type). ViewThatFits prefers the
            // non-scrolling copy, so the sheet looks the same when it fits.
            ViewThatFits(in: .vertical) {
                revealMainContent
                ScrollView {
                    revealMainContent
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            // Episodes rows on the pushed movie page (same page as the Episodes tab / Spin History).
            // Movie Page and its Episodes rows (same pages as the Movies tab / Spin History).
            .navigationDestination(for: MoviesRoute.self) { destination(for: $0) }
            .background {
                if reveal.isJackpot {
                    LinearGradient(colors: CleanProColors.backgroundDark.map { Color(hex: $0) },
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                } else if LiquidGlassChrome.current == .liquidGlass {
                    // 1.4 Liquid Glass sheet chrome (iOS 26+): no opaque wash behind the card.
                    Color.clear
                } else {
                    CleanProBackground()
                }
            }
            // 1.4: on iOS 26+ the sheet's Liquid Glass chrome shows; the result card stays opaque.
            .lgSheetChrome(opaqueBackdrop: reveal.isJackpot)
            .environment(\.colorScheme, reveal.isJackpot ? .dark : colorScheme)
            .overlay {
                ConfettiView()
                    .ignoresSafeArea()
            }
            .navigationTitle(reveal.isJackpot ? "Infamous Jackpot" : "Tonight’s Movie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Jackpot: the gold banner *is* the bar title (navigationTitle stays for the back button / VoiceOver).
                if reveal.isJackpot {
                    ToolbarItem(placement: .principal) { jackpotBanner }
                }
            }
        }
        .onAppear {
            // ImageRenderer must run on the main actor; the card is small and local-only.
            if shareImage == nil { renderShareImage() }
        }
        // The card follows the appearance, so a switch while the sheet is open re-renders it.
        .onChange(of: colorScheme) { renderShareImage() }
        .presentationDetents(presenterIsRegularWidth ? [.large] : [.fraction(0.65), .large])
        .presentationDragIndicator(.visible)
    }

    private func renderShareImage() {
        shareImage = ShareCardRenderer.image(for: reveal, episodeText: episodeText,
                                             categories: catalog?.categories ?? [], scheme: colorScheme)
    }

    @ViewBuilder
    private func destination(for route: MoviesRoute) -> some View {
        switch route {
        case .movie(let id):
            if let page = id == movie.id ? movie : catalog?.movie(withId: id) {
                MoviePageView(
                    movie: page,
                    catalog: catalog,
                    episodesByGUID: episodesByGUID,
                    showArtworkURL: showArtworkURL,
                    context: .wheelReveal
                )
            } else {
                ContentUnavailableView("Movie Not Found", systemImage: "film")
            }
        case .episode(let guid):
            if let episode = episodesByGUID[guid] {
                EpisodeDetailView(
                    episode: episode,
                    catalog: catalog,
                    show: catalog?.showInfo ?? .mrt,
                    showArtworkURL: showArtworkURL,
                    episodesByGUID: episodesByGUID
                )
            } else {
                ContentUnavailableView("Episode Not Found", systemImage: "mic.slash")
            }
        case .forYou:
            // Only the Movies tab opens the For You page.
            EmptyView()
        }
    }

    private var revealMainContent: some View {
        VStack(spacing: CleanPro.spacing) {
            summaryCard
            VStack(spacing: 12) {
                // Same bordered family as Share / Movie Page (no SPIN pill anywhere
                // now; the hub is the spin button). Teal, full width, it leads.
                Button(action: onSpinAgain) {
                    Label("Spin again", systemImage: "arrow.clockwise")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .lgProminentActionButton(tint: Brand.tealDark)
                .controlSize(.large)
                .accessibilityIdentifier("reveal-spin-again")

                HStack(spacing: 12) {
                    shareButton
                    // Value route (not a view-destination link): the episode links on the
                    // pushed movie page are value routes too, and only resolve when the
                    // whole chain is value-based, as in the Movies tab and Spin History.
                    NavigationLink(value: MoviesRoute.movie(movie.id)) {
                        Label("Movie page", systemImage: "film")
                            .frame(maxWidth: .infinity)
                    }
                    .lgActionButton(tint: Brand.accentTeal)
                    .controlSize(.large)
                    .accessibilityIdentifier("reveal-movie-page")
                }
            }
        }
        .padding(24)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private var summaryCard: some View {
        VStack(spacing: 12) {
            categoryChip
            if reveal.pickedForYou { spinForMePills }

            Text(movie.title)
                .font(.largeTitle.bold())
                .foregroundStyle(reveal.isJackpot ? Brand.jackpotGold : .primary)
                .multilineTextAlignment(.center)
                // iPhone (0.65 detent): long titles shrink onto two lines so Share and
                // Movie page stay on screen; the iPad's large sheet has room for three.
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            // verbatim: avoid locale grouping ("1,988").
            Text(verbatim: catalog?.subtitle(for: movie) ?? "\(movie.year) · \(movie.genre)")
                .font(.headline)
                .foregroundStyle(.secondary)

            Label(episodeText, systemImage: "mic.fill")
                .font(.subheadline)
                .multilineTextAlignment(.center)

            Text(spinCountText)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .cleanProCard(padding: 20)
    }

    /// Always occupies the Share slot so ViewThatFits measures the final
    /// height. The ShareLink is enabled once the card image is ready.
    @ViewBuilder
    private var shareButton: some View {
        if let shareImage {
            ShareLink(
                item: shareImage,
                subject: Text(movie.title),
                message: Text(verbatim: ShareText.spin(movie: movie, episodesByGUID: episodesByGUID)),
                preview: SharePreview(movie.title, image: shareImage)
            ) {
                Label("Share", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .lgActionButton(tint: Brand.accentTeal)
            .controlSize(.large)
            .accessibilityIdentifier("reveal-share")
            .accessibilityLabel("Share")
        } else {
            Button(action: {}) {
                Label("Share", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .lgActionButton(tint: Brand.accentTeal)
            .controlSize(.large)
            .disabled(true)
            .accessibilityHidden(true)
            .accessibilityIdentifier("reveal-share")
        }
    }

    /// Transparent margin around the flattened jackpot banner (see `jackpotBanner`).
    static let jackpotBannerRasterHeadroom = CGSize(width: 16, height: 4)

    private var jackpotBanner: some View {
        Text("Infamous Jackpot")
            .font(.headline.weight(.black))
            .fontDesign(.rounded)
            .tracking(0.5)
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Brand.jackpotGold, in: Capsule())
            // iOS 26+ hosts bar items in the scroll-edge pocket, which runs SwiftUI content
            // through a vibrant color matrix keyed to the bar's (light) appearance: on the
            // iPhone light sheet the gold came out brown (118,78,0), about 2:1 behind the ink.
            // Drawing the banner flattened keeps it out of that filter, so it stays brand gold.
            // The flattened layer is sized in screen points, and the iPhone's inset sheet is
            // drawn scaled down (~0.96), so give it clear headroom or it crops the capsule.
            .padding(.horizontal, Self.jackpotBannerRasterHeadroom.width)
            .padding(.vertical, Self.jackpotBannerRasterHeadroom.height)
            .drawingGroup()
            .accessibilityLabel("Infamous jackpot")
    }

    /// 1.3 Spin for me: "Picked for you", "Rewatch pick" and the user's own rating.
    private var spinForMePills: some View {
        HStack(spacing: 8) {
            pill(SpinOptions.Copy.pickedForYou, fg: .white, bg: Brand.tealDark, id: "reveal-picked-for-you")
            if reveal.isRewatch {
                pill(SpinOptions.Copy.rewatchPick, fg: Brand.ink, bg: Brand.peach, id: "reveal-rewatch-pick")
            }
            if let half = reveal.userHalfStars, half > 0 {
                pill(SpinOptions.Copy.youRated(halfStars: half), fg: Brand.ink, bg: Brand.jackpotGold, id: "reveal-you-rated")
            }
        }
    }

    private func pill(_ text: String, fg: Color, bg: Color, id: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, DS.Space.s)
            .padding(.vertical, DS.Space.xs)
            .background(bg, in: Capsule())
            .accessibilityIdentifier(id)
    }

    private var categoryChip: some View {
        Text(reveal.category.name.uppercased())
            .font(.caption.weight(.bold))
            .tracking(1)
            .foregroundStyle(Color.labelColor(onHex: reveal.category.displayHex))
            .padding(.horizontal, 12)
            .padding(.vertical, DS.Space.s)
            .background(Color(hex: reveal.category.displayHex), in: Capsule())
    }
}

#Preview {
    Text("Wheel")
        .sheet(isPresented: .constant(true)) {
            RevealSheet(
                reveal: .init(
                    id: UUID(),
                    movie: Movie(id: "the-room-2003", title: "The Room", year: 2003, genre: "Drama",
                                 categories: ["cat-cult-classics"], episodeIds: ["sample-ep-6"]),
                    category: RouletteCategory(id: "cat-cult", name: "Cult", colorHex: "#7B2CBF"),
                    spinCount: 1
                ),
                catalog: nil,
                onSpinAgain: {}
            )
            .environment(PersonalRatingsStore(fileStore: nil))
            .environment(SpinHistoryStore(fileStore: nil))
            .environment(CommunityService.preview())
        }
}
