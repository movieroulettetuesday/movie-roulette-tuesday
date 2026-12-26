import SwiftUI
import MRTCore
import MRTShared

/// Roulette tab on Apple TV (mockups 01-wheel-home-dark and 02-result-dark).
///
/// Remote: Select on the focused pill spins (home) or spins again (result);
/// Play/Pause does the same from anywhere on this tab; Menu on the result goes
/// back to the wheel (on the idle home layout Menu keeps its system meaning).
/// During a spin (Matthew, Oct 21): Play/Pause stops it early (the result
/// still comes, as with the iOS hub Stop), swipes do nothing (focus stays on
/// the Spin pill), and Menu cancels the spin and goes back to the wheel home
/// with no result. The wheel is decorative and never focusable.
struct TVRouletteView: View {
    let model: RouletteViewModel
    var onOpenMovie: (Movie) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @Environment(PersonalRatingsStore.self) private var personal
    /// 1.3 Spin options: the stored switches and My Services, read for the indicator.
    @AppStorage(SpinOptions.storageKey) private var spinOptionsRaw = ""
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    @State private var showingSpinOptions = false
    @State private var taste = TasteStore.shared
    /// Rotates through all nine taglines, as on iOS: a random one at launch,
    /// a new one on every spin and after every result.
    @State private var tagline = RouletteTaglines.random()
    @FocusState private var focus: Control?
    @FocusState private var providerFocus: Int?
    @State private var providerNote: String?
    @AppStorage(HolidaySettings.theme) private var holidayThemeOn = true
    @State private var holidayInSeason = false
    @State private var motion = HolidayMotion()
    /// Classic through Jan 1, 2027, Wheel A from Jan 2 (`WheelStyle`). Winter skin is Dec 1–30.
    @State private var wheelStyle = WheelStyle.current
    /// Wheel A seasonal theme, set at the app root (`TVRootView`).
    @Environment(\.seasonalHoliday) private var seasonalHoliday
    /// Seasonal themes go on Wheel A only.
    private var wheelAHoliday: SeasonalHoliday? { wheelStyle == .wheelA ? seasonalHoliday : nil }
    private var holidaySkin: HolidaySkin {
        HolidaySkin.resolve(inSeason: holidayInSeason, themeOn: holidayThemeOn, reduceMotion: reduceMotion)
    }
    private var holidayWheelSkin: Bool { holidaySkin.active && wheelStyle == .classic }

    enum Control: Hashable { case spin, spinOptions, spinAgain, moviePage }

    private var theme: TVTheme { TVTheme(scheme: colorScheme) }
    private var spinLocked: Bool { model.isSpinning || model.isAwaitingForcedRespin }

    /// Mockup sizes (1920×1080 at 1×: mockup px = tvOS points).
    static let homeWheelDiameter: CGFloat = 760
    static let resultWheelDiameter: CGFloat = 520

    var body: some View {
        ZStack {
            TVBackground()
            if holidaySkin.active {
                HolidaySnow(animate: holidaySkin.animate)
                    .id(motion.resumeCount)
                    .frame(height: 420)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea()
            }
            content
            #if DEBUG
            debugBallPocket
            #endif
            if model.reveal?.isJackpot == true {
                ConfettiView(particleCount: 80)
                    .id(model.reveal?.id)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if let banner = model.rareBanner {
                Text(banner)
                    .font(.system(size: 72, weight: .heavy))
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, DS.Space.xxxl).padding(.vertical, DS.Space.l)
                    .background(Capsule().fill(Color(hex: CleanProColors.peach)))
                    .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
                    .accessibilityIdentifier("tv.rareBanner")
                    .transition(.scale.combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(duration: 0.35), value: model.rareBanner)
        // tvOS puts the initial focus on the tab bar; .defaultFocus alone does
        // not move it into the tab, so Spin takes focus once the wheel is loaded.
        .onAppear {
            installSpinContext()
            if model.loadState == .loaded { focusPrimarySoon() }
        }
        .onChange(of: model.loadState) { _, state in
            if state == .loaded { focusPrimarySoon() }
        }
        .fullScreenCover(isPresented: $showingSpinOptions, onDismiss: closeSpinOptions) {
            TVSpinOptionsView(personalize: taste.local.personalize,
                              hasServices: !MyServices(serialized: myServicesRaw).isEmpty) {
                showingSpinOptions = false
            }
        }
        .onPlayPauseCommand(perform: { if !showingSpinOptions { primaryAction() } })
        // Re-check on each foreground: the winter skin turns itself off on Dec 31.
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                // A TimelineView can stay paused after a background trip: rebuild the animations.
                motion.resume()
                holidayInSeason = HolidaySeason.isActiveNow
                wheelStyle = WheelStyle.current
            }
        }
        .onExitCommand(perform: exitAction)
        .onChange(of: model.reveal) { _, reveal in
            focus = reveal == nil ? Control.spin : Control.spinAgain
        }
        .onChange(of: focus) { _, newFocus in
            // Swipes do nothing during a spin: focus stays on the Spin pill.
            if isSpinLocked && newFocus != .spin { focus = .spin }
        }
        .onChange(of: isSpinLocked) { _, locked in
            if locked { focus = .spin }
        }
        .onChange(of: model.revealCount) { _, _ in
            tagline = RouletteTaglines.random(excluding: tagline)
            guard wheelStyle == .wheelA, let category = model.lastCategory else { return }
            var text = AttributedString("Landed on \(category.name)")
            text.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(text).post()
        }
        .task(id: reduceMotion) { model.reduceMotion = reduceMotion }
        .task(id: wheelStyle) { model.wheelA = wheelStyle == .wheelA }
        .onDisappear { model.stopFeedback() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.stopFeedback() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.loadState {
        case .loading:
            TVStatusView(title: "Loading the wheel…", systemImage: "film")
                .accessibilityIdentifier("tv.roulette.loading")
        case .failed(let message):
            TVStatusView(
                title: "Couldn’t Load the Wheel",
                systemImage: "exclamationmark.triangle",
                message: message,
                retryTitle: "Try again",
                retry: { Task { await model.load() } }
            )
            .accessibilityIdentifier("tv.roulette.error")
        case .loaded:
            loadedLayout
        }
    }

    /// One wheel view for both layouts: it sits in the same slot of the HStack
    /// (the columns around it are conditional), so it keeps its identity and a
    /// spin started from the result (Spin Again) animates on the same wheel.
    private var loadedLayout: some View {
        let reveal = model.reveal
        return HStack(alignment: .center, spacing: 60) {
            if let reveal {
                resultColumn(reveal)
            }
            wheel(diameter: reveal == nil ? Self.homeWheelDiameter : Self.resultWheelDiameter)
                .frame(width: reveal == nil ? 840 : 600)
            if reveal == nil {
                homeColumn
            }
        }
        .padding(.horizontal, 90)
        .defaultFocus($focus, reveal == nil ? Control.spin : Control.spinAgain)
    }

    // MARK: Home (mockup 01)

    private var homeColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Movie Roulette")
                .font(.system(size: 88, weight: .bold))
                .foregroundStyle(theme.text)
            Text(tagline)
                .font(.system(size: 40))
                .foregroundStyle(theme.secondary)
                .padding(.top, DS.Space.s)
            if let holiday = wheelAHoliday {
                SeasonalBadge(holiday: holiday)
                    .padding(.top, DS.Space.xl)
            }
            Button(action: spinButtonAction) {
                if spinLocked {
                    HStack(spacing: DS.Space.l) {
                        RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                            .fill(TVPalette.ink)
                            .frame(width: 28, height: 28)
                            .accessibilityHidden(true)
                        Text("Stop")
                    }
                } else {
                    Text("Spin")
                }
            }
            .buttonStyle(TVPillButtonStyle())
            .focused($focus, equals: .spin)
            .accessibilityIdentifier("tv.spin")
            .accessibilityLabel(spinLocked ? "Stop" : "Spin")
            .accessibilityHint(spinLocked ? "Stops the wheel" : "Spins the wheel")
            .padding(.top, 70)
            spinOptionsEntry
                .padding(.top, DS.Space.xxl)
            if spinLocked {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    Text("Spinning...")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(theme.text)
                        .accessibilityIdentifier("tv.spinning")
                    Text("Press Stop, or Play/Pause on the remote")
                        .font(.system(size: 30))
                        .foregroundStyle(theme.secondary)
                }
                .padding(.top, DS.Space.xxl)
            } else {
                lastLanded
                    .padding(.top, DS.Space.xxxl)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }

    private var effectiveSpinOptions: SpinOptions.Effective {
        SpinOptions(serialized: spinOptionsRaw).effective(personalize: taste.local.personalize,
                                                          hasServices: !MyServices(serialized: myServicesRaw).isEmpty)
    }

    /// 1.3 Spin options: a secondary pill under Spin, plus the options that are on.
    private var spinOptionsEntry: some View {
        let active = TVSpinOptions.activeLabels(effectiveSpinOptions)
        return VStack(alignment: .leading, spacing: DS.Space.l) {
            Button { showingSpinOptions = true } label: {
                HStack(spacing: DS.Space.l) {
                    Image(systemName: "slider.horizontal.3")
                        .accessibilityHidden(true)
                    Text(SpinOptions.Copy.entryLabel)
                }
            }
            .buttonStyle(TVPillButtonStyle(primary: false, width: 520, height: 92, fontSize: 34))
            .focused($focus, equals: .spinOptions)
            .disabled(spinLocked)
            .accessibilityIdentifier("tv.spinOptionsButton")
            .accessibilityLabel(SpinOptions.Copy.entryLabel)
            if !active.isEmpty {
                HStack(spacing: DS.Space.l) {
                    ForEach(active, id: \.self) { label in
                        Text(label)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, DS.Space.xl)
                            .padding(.vertical, DS.Space.s)
                            .background(Capsule().fill(Brand.tealDark))
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("On: " + active.joined(separator: ", "))
                .accessibilityIdentifier("tv.spinOptionsActive")
            }
        }
        .focusSection()
    }

    /// Spin options are read when each spin starts (classic when everything is off).
    private func installSpinContext() {
        TVSpinOptions.resetForUITests()
        let personal = self.personal
        model.spinContext = { [weak model] in
            TVSpinOptions.context(model: model, ratings: personal.ratings)
        }
    }

    private func closeSpinOptions() {
        showingSpinOptions = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            focus = .spinOptions
        }
    }

    @ViewBuilder
    private var lastLanded: some View {
        if let last = model.history.results.last,
           let catalog = model.catalog,
           let movie = catalog.movie(withId: last.movieId) {
            VStack(alignment: .leading, spacing: DS.Space.m) {
                Text("Last landed on")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(theme.secondary)
                Text(movie.title)
                    .font(.system(size: 52, weight: .bold))
                    .foregroundStyle(theme.text)
                    .lineLimit(2)
                HStack(spacing: DS.Space.xl) {
                    Text(String(movie.year))
                        .font(.system(size: 36))
                        .foregroundStyle(theme.secondary)
                    if let category = catalog.category(withId: last.categoryId) {
                        TVCategoryChip(category: category)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("tv.lastLanded")
        } else {
            // Keeps the column height stable before the first spin.
            Color.clear.frame(height: 170)
        }
    }

    // MARK: Result (mockup 02)

    private func resultColumn(_ reveal: RouletteViewModel.Reveal) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if reveal.isJackpot {
                Text("INFAMOUS JACKPOT")
                    .font(.system(size: 32, weight: .heavy))
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, DS.Space.xl)
                    .padding(.vertical, DS.Space.s)
                    .background(Capsule().fill(Brand.jackpotGold))
                    .accessibilityIdentifier("tv.jackpotBanner")
            } else {
                Text("THE WHEEL HAS SPOKEN")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(theme.teal)
            }
            if reveal.pickedForYou { spinForMePills(reveal).padding(.top, DS.Space.l) }
            Text(reveal.movie.title)
                .font(.system(size: 128, weight: .heavy))
                .foregroundStyle(theme.text)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .padding(.top, DS.Space.m)
                .accessibilityIdentifier("tv.result.title")
            HStack(spacing: DS.Space.xxl) {
                Text(String(reveal.movie.year))
                    .font(.system(size: 52, weight: .medium))
                    .foregroundStyle(theme.secondary)
                TVCategoryChip(category: reveal.category, text: reveal.category.displayName, size: 34)
            }
            .padding(.top, DS.Space.xl)
            whereToWatch(reveal.movie)
                .padding(.top, DS.Space.xxxl)
            HStack(spacing: DS.Space.xxxl) {
                Button(action: spinAgain) { Text("Spin Again") }
                    .buttonStyle(TVPillButtonStyle(width: 460, height: 132))
                    .focused($focus, equals: .spinAgain)
                    .accessibilityIdentifier("tv.spinAgain")
                Button { onOpenMovie(reveal.movie) } label: { Text("Movie Page") }
                    .buttonStyle(TVPillButtonStyle(primary: false, width: 420, height: 132))
                    .focused($focus, equals: .moviePage)
                    .accessibilityIdentifier("tv.moviePage")
            }
            .padding(.top, DS.Space.xxxl)
            .focusSection()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 1.3 Spin for me: "Picked for you", "Rewatch pick" and the user's own rating (as on iPhone).
    private func spinForMePills(_ reveal: RouletteViewModel.Reveal) -> some View {
        HStack(spacing: DS.Space.l) {
            pill(SpinOptions.Copy.pickedForYou, fg: .white, bg: Brand.tealDark, id: "tv.reveal.pickedForYou")
            if reveal.isRewatch {
                pill(SpinOptions.Copy.rewatchPick, fg: Brand.ink, bg: Brand.peach, id: "tv.reveal.rewatchPick")
            }
            if let half = reveal.userHalfStars, half > 0 {
                pill(SpinOptions.Copy.youRated(halfStars: half), fg: Brand.ink, bg: Brand.jackpotGold, id: "tv.reveal.youRated")
            }
        }
    }

    private func pill(_ text: String, fg: Color, bg: Color, id: String) -> some View {
        Text(text)
            .font(.system(size: 28, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, DS.Space.xl)
            .padding(.vertical, DS.Space.s)
            .background(bg, in: Capsule())
            .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func whereToWatch(_ movie: Movie) -> some View {
        let providers = Self.providers(for: movie)
        if !providers.isEmpty {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                Text("Where to watch")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(theme.secondary)
                HStack(spacing: DS.Space.l) {
                    ForEach(providers, id: \.id) { provider in
                        TVProviderButton(provider: provider, movie: movie, side: 112) { launch in
                            providerNote = launch.hint
                            TVOpen.first(of: launch.urls, with: openURL, failure: "Couldn’t open \(launch.appName).") {
                                providerNote = $0
                            }
                        }
                        .focused($providerFocus, equals: provider.id)
                    }
                }
                Text(providerNote ?? "Select a service to open its app")
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
                if let footer = WhereToWatchDisplay(movie: movie).footer {
                    Text(footer)
                        .font(.system(size: 23))
                        .foregroundStyle(theme.secondary)
                }
            }
        }
    }

    /// Subscription and free providers, by priority, at most 5. Tiles open the provider app.
    static func providers(for movie: Movie) -> [StreamingInfo.Provider] {
        TVProviderLaunching.tiles(for: movie, includeRentals: false, limit: 5)
    }

    // MARK: Wheel

    private func wheel(diameter: CGFloat) -> some View {
        let pointer = RouletteLayout.pointerSize(forDiameter: Double(diameter))
        return ZStack(alignment: .top) {
            Group {
                if wheelStyle == .wheelA {
                    // Wheel A draws its own brass pointer in the bowl.
                    TVSpinningWheelA(model: model, seasonalHoliday: wheelAHoliday)
                } else {
                    TVSpinningWheel(model: model)
                }
            }
            .overlay {
                if holidayWheelSkin { HolidayWheelLights(animate: holidaySkin.animate).id(motion.resumeCount) }
            }
            .frame(width: diameter, height: diameter)
            .padding(.top, pointer.height * 0.5)
            if wheelStyle == .classic {
                WheelPointer()
                    .fill(holidaySkin.active ? HolidayPalette.red
                          : Color(hex: colorScheme == .dark ? CleanProColors.pointerDark : CleanProColors.pointerLight))
                    .frame(width: pointer.width, height: pointer.height)
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
                    .overlay(alignment: .top) {
                        if holidaySkin.active {
                            HollySprig()
                                .frame(width: pointer.width * 0.9, height: pointer.width * 0.6)
                                .offset(y: -pointer.width * 0.3)
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Roulette wheel")
        .accessibilityValue(model.lastCategory.map { wheelStyle == .wheelA ? "Landed on \($0.name)" : "Last landed on \($0.name)" } ?? "")
        .accessibilityIdentifier("tv.wheel")
    }

    #if DEBUG
    /// UI tests: the category of the pocket the ball is drawn in once the wheel is at rest.
    @ViewBuilder private var debugBallPocket: some View {
        if wheelStyle == .wheelA, !model.isSpinning, let ball = model.ballSpin,
           let categories = model.catalog?.categories {
            let local = ball.playback.frame(at: .infinity, stop: ball.control.plan).localAngle
            let index = model.geometry.segmentIndex(forRotation: -local)
            if categories.indices.contains(index) {
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel(categories[index].name)
                    .accessibilityIdentifier("tv.wheel-a.ball-pocket")
            }
        }
    }
    #endif

    // MARK: Actions

    /// A spin is in flight (or a forced re-spin is pending) on the home layout.
    private var isSpinLocked: Bool {
        model.reveal == nil && model.canCancel
    }

    /// Menu: during a spin, cancel it (back to the wheel home, no result); on
    /// the result, back to the wheel; otherwise nil so the system behavior
    /// (tab bar, then Home) is unchanged.
    private var exitAction: (() -> Void)? {
        if model.canCancel { return { cancelSpin() } }
        return model.reveal != nil ? { backToWheel() } : nil
    }

    /// Play/Pause: stop a spin early, spin from home, spin again from the result.
    private func primaryAction() {
        if model.isSpinning {
            model.stopEarly()
        } else if model.reveal != nil {
            spinAgain()
        } else {
            spinFromUser()
        }
    }

    /// Focus Spin (home) or Spin Again (result) on the next turn, once the
    /// loaded layout is in the hierarchy.
    private func focusPrimarySoon() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            focus = model.reveal == nil ? Control.spin : Control.spinAgain
        }
    }

    /// Menu during a spin: no result; the wheel home stays with Spin focused.
    private func cancelSpin() {
        model.cancelSpin()
        focus = .spin
    }

    /// Select on the pill: spin when idle, stop while the wheel is moving,
    /// cancel a forced re-spin that's waiting to start.
    private func spinButtonAction() {
        if model.isSpinning {
            model.stopEarly()
        } else if model.isAwaitingForcedRespin {
            cancelSpin()
        } else {
            spinFromUser()
        }
    }

    private func spinFromUser() {
        guard model.canSpin else { return }
        tagline = RouletteTaglines.random(excluding: tagline)
        model.spin()
    }

    /// Same sequence as the iOS reveal sheet's Spin Again: request, clear the
    /// reveal, then the view model spins on the next main-actor turn.
    private func spinAgain() {
        guard model.reveal != nil else { return }
        model.spinAgain()
        model.revealDismissed()
    }

    /// Menu on the result: back to the wheel home (no spin).
    private func backToWheel() {
        model.reveal = nil
        model.revealDismissed()
    }
}

/// Its own view so `rotation` has its own observer (as on iOS).
private struct TVSpinningWheel: View {
    let model: RouletteViewModel

    var body: some View {
        WheelView(
            categories: model.catalog?.categories ?? [],
            geometry: model.geometry,
            rotation: model.rotation,
            stopOffset: model.stopOffset
        )
    }
}

/// Its own view so `ballSpin` has its own observer (as on iOS).
private struct TVSpinningWheelA: View {
    let model: RouletteViewModel
    var seasonalHoliday: SeasonalHoliday? = nil

    var body: some View {
        WheelAView(
            categories: model.catalog?.categories ?? [],
            geometry: model.geometry,
            rotation: model.rotation,
            ball: model.ballSpin,
            isSpinning: model.isSpinning,
            valentines: seasonalHoliday == .valentines,
            seasonalHoliday: seasonalHoliday
        )
    }
}
