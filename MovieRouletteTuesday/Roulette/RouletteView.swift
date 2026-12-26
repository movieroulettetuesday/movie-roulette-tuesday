import SwiftUI
import Combine
import MRTCore

struct RouletteView: View {
    @Bindable var model: RouletteViewModel
    var episodesByGUID: [String: PodcastEpisode] = [:]
    var showArtworkURL: URL? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Cold-launch opening (nil in previews): the wheel fades/scales in under it.
    @Environment(SplashState.self) private var splash: SplashState?
    #if DEBUG
    @State private var stressStarted = false
    @State private var debugHistoryOpened = false
    @State private var debugAutoSpun = false
    #endif
    @State private var subtitle = RouletteTaglines.random()
    /// Measured height of the "Tap to spin" hint under the wheel (reserved in the slot).
    @State private var hintHeight: CGFloat = 18
    #if DEBUG
    @State private var debugLoggedHub: CGPoint?
    #endif
    @State private var showingRules = false
    @State private var showingHistory = false
    @State private var showingSettings = false
    @State private var showingSpinOptions = false
    @AppStorage(SpinOptions.storageKey) private var spinOptionsRaw = ""
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    @State private var suggestions = SuggestionController()
    @AppStorage(AppSettings.haptics) private var hapticsEnabled = true
    @AppStorage(AppSettings.holidayTheme) private var holidayThemeOn = true
    @AppStorage(AppSettings.holidayIconOfferedYear) private var holidayOfferedYear = 0
    @AppStorage(AppSettings.holidayRevertAskedYear) private var holidayRevertAskedYear = 0
    @State private var motion = HolidayMotion(lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
    @State private var holidayPrompt: HolidayIconPrompt?
    @State private var holidayInSeason = false
    /// Classic through Jan 1, 2027, Wheel A from Jan 2 (`WheelStyle`). The December skin runs Dec 1–30.
    @State private var wheelStyle = WheelStyle.current
    /// Wheel A seasonal theme, set at the app root (`ContentView`).
    @Environment(\.seasonalTheme) private var seasonalTheme
    /// Wheel recoloring is Wheel A only. New Year still owns Dec 31–Jan 2 on the classic wheel
    /// (badge, background, accent) because Wheel A starts Jan 2, 2027.
    private var wheelATheme: SeasonalTheme? { wheelStyle == .wheelA ? seasonalTheme : nil }
    @Environment(PersonalRatingsStore.self) private var personal
    @Environment(CommunityService.self) private var community

    var body: some View {
        NavigationStack {
            Group {
                switch model.loadState {
                case .loading:
                    ProgressView("Loading movies…")
                case .failed(let message):
                    ContentUnavailableView {
                        Label("Couldn’t Load Movies", systemImage: "film.stack")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try again") { Task { await model.load() } }
                    }
                case .loaded:
                    loadedContent
                }
            }
            // Magic Tap (two-finger double tap) spins from anywhere on the screen.
            .accessibilityAction(.magicTap) { model.canStop ? model.stopEarly() : spinFromUser() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if let theme = wheelATheme, theme.showsMarginDecorations {
                    SeasonalDecorations(theme: theme)
                }
            }
            .overlay(alignment: .top) {
                if holidaySkin.active {
                    HolidaySnow(animate: holidaySkin.animate)
                        .id(motion.resumeCount)
                        .frame(height: 220)
                        .ignoresSafeArea(edges: .top)
                }
            }
            .background { CleanProBackground() }
            // Main thread, so the @State write is safe; iOS doesn't post this while we're suspended.
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
                .receive(on: DispatchQueue.main)) { _ in
                motion.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active {
                    // Low Power Mode may have flipped while suspended (the notification is missed),
                    // and a TimelineView can stay paused after a background trip: re-read and restart.
                    motion.resume(lowPowerNow: ProcessInfo.processInfo.isLowPowerModeEnabled)
                    refreshHoliday()
                }
            }
            .alert(holidayPrompt == .offerClassicIcon ? "Switch back to the classic icon?" : "Try the holiday app icon?",
                   isPresented: Binding(get: { holidayPrompt != nil }, set: { if !$0 { holidayPrompt = nil } })) {
                if holidayPrompt == .offerClassicIcon {
                    Button("Switch Back") { Task { await HolidayIcon.set(false) } }
                    Button("Keep Holiday Icon", role: .cancel) {}
                } else {
                    Button("Use Holiday Icon") { Task { await HolidayIcon.set(true) } }
                    Button("Not Now", role: .cancel) {}
                }
            } message: {
                Text(holidayPrompt == .offerClassicIcon
                     ? "The holidays are over. You can change the icon any time in Settings > Holidays."
                     : "A festive icon for December. You can switch back any time in Settings > Holidays.")
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingHistory = true } label: {
                        Label("Spin History", systemImage: "clock.arrow.circlepath")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showingSpinOptions = true } label: {
                        Label(SpinOptions.Copy.entryLabel, systemImage: "slider.horizontal.3")
                    }
                    .accessibilityIdentifier("spin-options")
                    Button { showingSettings = true } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsSheet(categories: model.catalog?.categories ?? [], knownEpisodes: Array(episodesByGUID.values),
                              movies: model.catalog?.movies ?? [])
                    .appAppearance()
                    .adaptiveSheetSizing()
                    .dsResizableSheet()
            }
            .sheet(isPresented: $showingSpinOptions) {
                SpinOptionsSheet(personalize: TasteStore.shared.local.personalize,
                                 hasServices: !MyServices(serialized: myServicesRaw).isEmpty)
                    .appAppearance()
                    .presentationDetents([.medium, .large])
                    .dsResizableSheet()
            }
            .onAppear { installSpinContext() }
            .sheet(isPresented: $showingRules) {
                RulesSheet(presenterIsRegularWidth: horizontalSizeClass == .regular)
                    .appAppearance()
                    .adaptiveSheetSizing()
                    .dsResizableSheet()
            }
            .sheet(isPresented: $showingHistory) {
                SpinHistoryView(
                    history: model.history,
                    catalog: model.catalog,
                    episodesByGUID: episodesByGUID,
                    showArtworkURL: showArtworkURL
                )
                    // Re-inject for the episode/movie pages pushed inside the sheet.
                    .environment(personal)
                    .environment(community)
                    .environment(model.history)
                    .appAppearance()
                    .adaptiveSheetSizing()
                    .dsResizableSheet()
            }
            .sheet(item: $model.reveal, onDismiss: { model.revealDismissed() }) { reveal in
                RevealSheet(
                    reveal: reveal,
                    catalog: model.catalog,
                    episodesByGUID: episodesByGUID,
                    showArtworkURL: showArtworkURL,
                    onSpinAgain: { model.spinAgain() },
                    presenterIsRegularWidth: horizontalSizeClass == .regular
                )
                // Re-inject for the movie page pushed inside the sheet.
                .environment(personal)
                .environment(community)
                .environment(model.history)
                .appAppearance()
                .adaptiveSheetSizing()
            }
            .sensoryFeedback(.impact(weight: .light), trigger: model.revealCount) { _, _ in hapticsEnabled }
            .task {
                await model.load()
                #if DEBUG
                if !debugHistoryOpened {
                    debugHistoryOpened = true
                    if DebugLaunch.showsHistory { showingHistory = true }
                    else if DebugLaunch.showsRules { showingRules = true }
                }
                // UI tests: start a spin the way VoiceOver activation / Magic Tap
                // do (an accessibility action, no touch gesture in flight).
                if !debugAutoSpun, DebugLaunch.value(for: "-MRTAutoSpin") != nil {
                    debugAutoSpun = true
                    try? await Task.sleep(for: .seconds(3))
                    spinFromUser()
                }
                if !stressStarted, let count = RouletteViewModel.stressSpinArgument {
                    stressStarted = true
                    await model.runStressSpins(count)
                }
                #endif
            }
            .task(id: reduceMotion) { model.reduceMotion = reduceMotion }
            .task(id: wheelStyle) { model.wheelA = wheelStyle == .wheelA }
            // Wheel A: VoiceOver hears where the ball landed (the reveal sheet takes focus right after).
            .onChange(of: model.landCount) { _, _ in
                guard wheelStyle == .wheelA, let category = model.lastCategory else { return }
                var text = AttributedString("Landed on \(category.name)")
                text.accessibilitySpeechAnnouncementPriority = .high
                AccessibilityNotification.Announcement(text).post()
            }
            // The spin sound (faded) and scheduled haptics never outlive the screen.
            .onDisappear { model.stopFeedback() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { model.stopFeedback() }
            }
            .onChange(of: model.revealCount) { _, _ in
                subtitle = RouletteTaglines.random(excluding: subtitle)
            }
            .task { suggestions.prewarm() }
            .sheet(isPresented: $suggestions.presented) {
                SuggestionSheet(
                    controller: suggestions,
                    catalog: model.catalog,
                    onOpenMovie: { id in
                        suggestions.dismiss()
                        AppRouter.shared.open(.movie(id: id))
                    },
                    onSpinInstead: {
                        suggestions.dismiss()
                        spinFromUser()
                    }
                )
            }
        }
    }

    /// Layout comes from the available size + size class (never the device
    /// type), so narrow iPad windows get the iPhone layout. There is no SPIN
    /// pill: the hub is the spin button and "Tap to spin" sits under the wheel,
    /// so the wheel fills the slot below the header (see
    /// `RouletteLayout.wheelDiameter`): it grows on big screens and shrinks on
    /// small phones or at large Dynamic Type sizes instead of crowding the text.
    /// Its diameter depends only on the slot size and the hint's (fixed per
    /// Dynamic Type size) height, so labels never resize mid-spin.
    private var loadedContent: some View {
        GeometryReader { proxy in
            let isRegular = horizontalSizeClass == .regular
            let layout = RouletteLayout.make(
                width: proxy.size.width,
                height: proxy.size.height,
                isRegularWidth: isRegular
            )
            Group {
                switch layout.arrangement {
                case .stacked:
                    VStack(spacing: 0) {
                        header
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 24)
                            .padding(.top, 4)
                        wheelSlot(arrangement: .stacked, isRegularWidth: isRegular)
                            .padding(.bottom, 8)
                    }
                case .sideBySide:
                    HStack(spacing: 40) {
                        wheelSlot(arrangement: .sideBySide, isRegularWidth: isRegular)
                        header
                            .frame(width: RouletteLayout.sideBySideControlsWidth(forWidth: proxy.size.width),
                                   alignment: .leading)
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 16)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    /// Flexible slot; the wheel and the hint under it are centered in it, the
    /// wheel at the largest diameter that fits.
    private func wheelSlot(arrangement: RouletteLayout.Arrangement, isRegularWidth: Bool) -> some View {
        GeometryReader { slot in
            let diameter = CGFloat(RouletteLayout.wheelDiameter(
                slotWidth: slot.size.width,
                slotHeight: slot.size.height,
                arrangement: arrangement,
                isRegularWidth: isRegularWidth,
                hintHeight: Double(hintHeight)
            ))
            // Recomputed from this slot every layout pass. A fold resizes the
            // window and, on iOS 27.1+, activates a division region; older
            // systems and an inactive hinge contribute no rects, so the shift
            // stays zero and the wheel stays centered.
            let shift = hingeShift(in: slot, diameter: diameter)
            // Centered in the slot: equal room above the pointer and below the
            // hint (the wheel's soft shadow uses the gap above the hint).
            VStack(spacing: CGFloat(RouletteLayout.hintSpacing)) {
                wheel(diameter: diameter)
                VStack(spacing: DS.Space.s) {
                    statusLine
                        #if DEBUG
                        .overlay(alignment: .bottom) { debugBallPocket }
                        #endif
                    if suggestions.showsButton {
                        PickForMeButton {
                            Task { await suggestions.tap() }
                        }
                        .disabled(!model.canSpin)
                    }
                }
                .padding(.horizontal, 16)
                .background {
                    GeometryReader { g in
                        Color.clear
                            .onAppear { hintHeight = g.size.height }
                            .onChange(of: g.size.height) { _, h in hintHeight = h }
                    }
                }
            }
                .offset(x: shift.width, y: shift.height)
                .frame(width: slot.size.width, height: slot.size.height)
                #if DEBUG
                .task(id: Int(diameter)) {
                    FileHandle.standardError.write(Data("MRT-WHEEL diameter=\(Int(diameter)) slot=\(Int(slot.size.width))x\(Int(slot.size.height))\n".utf8))
                }
                #endif
        }
    }

    /// Hub translation for the active hinge, in this slot's top-left coordinates.
    /// `.offset` does not flip in right-to-left layouts, so the region frames
    /// are requested unmirrored (`layoutDirectionBehavior: .fixed`) to match it.
    /// tvOS has no fold; this query stays on iOS even though the symbol also
    /// exists for tvOS 27.1. The shared math is a no-op when given no rects.
    private func hingeShift(in slot: GeometryProxy, diameter: CGFloat) -> CGSize {
        let divisions = activeHingeDivisions(in: slot)
        guard !divisions.isEmpty else { return .zero }
        let slotWidth = Double(slot.size.width)
        let slotHeight = Double(slot.size.height)
        let wheelDiameter = Double(diameter)
        let hint = Double(hintHeight)
        let offset = RouletteLayout.hingeClearanceOffset(
            hub: RouletteLayout.hubFrame(slotWidth: slotWidth, slotHeight: slotHeight,
                                         diameter: wheelDiameter, hintHeight: hint),
            wheel: RouletteLayout.wheelFrame(slotWidth: slotWidth, slotHeight: slotHeight,
                                             diameter: wheelDiameter, hintHeight: hint),
            slot: LayoutRect(x: 0, y: 0, width: slotWidth, height: slotHeight),
            divisions: divisions
        )
        return CGSize(width: offset.x, height: offset.y)
    }

    private func activeHingeDivisions(in slot: GeometryProxy) -> [LayoutRect] {
        #if os(iOS)
        guard #available(iOS 27.1, *) else { return [] }
        return slot.reservedRegions(kind: .division, layoutDirectionBehavior: .fixed).map { region in
            let frame = region.frame
            return LayoutRect(
                x: Double(frame.origin.x),
                y: Double(frame.origin.y),
                width: Double(frame.size.width),
                height: Double(frame.size.height)
            )
        }
        #else
        return []
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Movie Roulette")
                .font(.largeTitle.bold())
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            if let theme = seasonalTheme {
                SeasonalBadge(theme: theme)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
        }
        .multilineTextAlignment(.leading)
        // Keep the wheel a sensible size: the header stops growing at the
        // largest standard size (accessibility sizes still scale everything else).
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// The wheel (one combined "Roulette wheel" element; tapping it spins) with
    /// the hub spin button over its centre as a separate "Spin" button.
    private func wheel(diameter: CGFloat) -> some View {
        let pointer = RouletteLayout.pointerSize(forDiameter: Double(diameter))
        let hubSize = diameter * CGFloat(RouletteLayout.hubDiameterFraction)
        return ZStack(alignment: .top) {
            wheelArt(diameter: diameter, pointer: pointer)
            // Same square as the wheel face, so the button sits exactly on the hub.
            // Only the button itself takes touches; the rest of the face falls through.
            HubSpinButton(hubSize: hubSize, enabled: model.canSpin, canStop: model.canStop,
                          onStop: { model.stopEarly() }, showsGlowRing: wheelStyle == .classic) { spinFromUser() }
                .frame(width: diameter, height: diameter)
                .background {
                    GeometryReader { g in
                        Color.clear
                            .onAppear { reportHub(g.frame(in: .global), size: hubSize) }
                            .onChange(of: g.frame(in: .global)) { _, f in reportHub(f, size: hubSize) }
                    }
                    .allowsHitTesting(false)
                }
                .modifier(SplashWheelEffect(state: splash))
                .padding(.top, pointer.height * 0.5)
        }
        // Above the hub button, so the rare-outcome banner is never under its ring.
        .overlay {
            if let banner = model.rareBanner {
                Text(banner)
                    // Scales with the wheel (28pt on a typical iPhone wheel).
                    .font(.system(size: min(max(diameter * 0.1, 22), 44), weight: .black, design: .rounded))
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Color(hex: CleanProColors.peach), in: Capsule())
                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
                    .transition(.scale.combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(duration: 0.35), value: model.rareBanner)
        .frame(width: diameter, height: CGFloat(RouletteLayout.wheelFrameHeight(forDiameter: Double(diameter))))
    }

    private func wheelArt(diameter: CGFloat, pointer: (width: Double, height: Double)) -> some View {
        ZStack(alignment: .top) {
            // Only the face rotates inside WheelView (render-only transform, no
            // relayout); rim, hub, shadow and pointer stay static.
            // Its own view, so `rotation` has its own observer (see SpinningWheel).
            Group {
                if wheelStyle == .wheelA {
                    // Wheel A draws its own brass pointer in the bowl.
                    SpinningWheelA(model: model, seasonalTheme: wheelATheme)
                } else {
                    SpinningWheel(model: model)
                }
            }
                .overlay {
                    if holidayWheelSkin { HolidayWheelLights(animate: holidaySkin.animate).id(motion.resumeCount) }
                }
                .contentShape(Circle())
                .onTapGesture { spinFromUser() }  // idle only; the hub’s ■ stops a spin
                // Cold-launch opening: fades/scales in with a small settle (identity afterwards).
                .modifier(SplashWheelEffect(state: splash))
                .padding(.top, pointer.height * 0.5)

            if wheelStyle == .classic {
                WheelPointer()
                    .fill(holidaySkin.active ? HolidayPalette.red
                          : Color(hex: colorScheme == .dark ? CleanProColors.pointerDark : CleanProColors.pointerLight))
                    .frame(width: pointer.width, height: pointer.height)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.4 : 0.18), radius: 3, y: 2)
                    .overlay(alignment: .top) {
                        if holidaySkin.active {
                            HollySprig()
                                .frame(width: pointer.width * 0.9, height: pointer.width * 0.6)
                                .offset(y: -pointer.width * 0.3)
                        }
                    }
                    .allowsHitTesting(false)
            }
        }
        .frame(width: diameter, height: CGFloat(RouletteLayout.wheelFrameHeight(forDiameter: Double(diameter))))
        .allowsHitTesting(model.canSpin)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Roulette wheel")
        .accessibilityValue(model.lastCategory.map { wheelStyle == .wheelA ? "Landed on \($0.name)" : "Last landed on \($0.name)" } ?? "")
        .accessibilityIdentifier("roulette-wheel")
        .accessibilityHint(model.isSpinning ? "Use the Stop button in the center to stop early" : "Double tap to spin")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { spinFromUser() }
    }

    private func spinFromUser() {
        guard model.canSpin else { return }
        subtitle = RouletteTaglines.random(excluding: subtitle)
        model.spin()
    }

    private func reportHub(_ frame: CGRect, size: CGFloat) {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        splash?.reportHub(center: center, size: size)
        #if DEBUG
        let rounded = CGPoint(x: center.x.rounded(), y: center.y.rounded())
        if rounded != debugLoggedHub {
            debugLoggedHub = rounded
            FileHandle.standardError.write(Data("MRT-HUB center=\(Int(rounded.x)),\(Int(rounded.y)) size=\(Int(size.rounded()))\n".utf8))
        }
        #endif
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
                    .accessibilityIdentifier("wheel-a-ball-pocket")
            }
        }
    }
    #endif

    /// The skin's lights, red pointer and holly belong to the classic wheel (snow and the icon follow the season).
    private var holidayWheelSkin: Bool { holidaySkin.active && wheelStyle == .classic }

    private var holidaySkin: HolidaySkin {
        HolidaySkin.resolve(inSeason: holidayInSeason, themeOn: holidayThemeOn, reduceMotion: reduceMotion, lowPower: motion.lowPower)
    }

    /// Re-checks the date on each foreground (the skin turns itself off on Dec 31) and shows
    /// at most one icon prompt per season. In DEBUG the prompt needs `-MRTHolidayOffer`.
    private func refreshHoliday() {
        holidayInSeason = HolidaySeason.isActiveNow
        wheelStyle = WheelStyle.current
        model.wheelA = wheelStyle == .wheelA
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-MRTHolidayOffer") else { return }
        #endif
        let now = HolidaySeason.now
        let year = HolidaySeason.seasonYear(now)
        let prompt = HolidayIconPrompt.next(inSeason: HolidaySeason.isActive(now), seasonYear: year,
                                            usingHolidayIcon: HolidayIcon.isInUse, themeOn: holidayThemeOn,
                                            offeredYear: holidayOfferedYear, revertAskedYear: holidayRevertAskedYear,
                                            supportsIcons: HolidayIcon.isSupported,
                                            onboardingPending: HolidayIconPrompt.onboardingPending(
                                                TasteStore.shared.local, onboardingAllowed: TasteStore.onboardingAllowed))
        switch prompt {
        case .offerHolidayIcon: holidayOfferedYear = year
        case .offerClassicIcon: holidayRevertAskedYear = year
        case nil: break
        }
        holidayPrompt = prompt
    }

    private var effectiveSpinOptions: SpinOptions.Effective {
        SpinOptions(serialized: spinOptionsRaw).effective(personalize: TasteStore.shared.local.personalize,
                                                          hasServices: !MyServices(serialized: myServicesRaw).isEmpty)
    }

    /// Spin options are read when each spin starts (classic when everything is off).
    private func installSpinContext() {
        SpinOptionsStorage.resetForUITestsOnce()
        let personal = self.personal
        let history = model.history
        model.spinContext = { [weak model] in
            let defaults = UserDefaults.standard
            let services = MyServices(serialized: defaults.string(forKey: MyServices.storageKey) ?? "")
            let local = TasteStore.shared.local
            let options = SpinOptions(serialized: defaults.string(forKey: SpinOptions.storageKey) ?? "")
                .effective(personalize: local.personalize, hasServices: !services.isEmpty)
            guard !options.isClassic, let catalog = model?.catalog else { return .classic }
            let ratings = personal.ratings
            var context = RouletteViewModel.SpinContext(options: options, services: services)
            if options.spinForMe {
                let now = Date()
                context.taste = TasteInputs.state(local: local, ratings: ratings, recentSpins: history.results,
                                                  serviceNames: TasteInputs.serviceNames(services, catalog: catalog), now: now)
                context.nowDay = TasteInputs.dayNumber(now)
                context.halfStars = Dictionary(ratings.entries.compactMap { k, v in v.halfStars.map { (k, $0) } }, uniquingKeysWith: { a, _ in a })
                context.watched = Set(ratings.entries.keys.filter { ratings.status(for: $0) == .watched })
            }
            return context
        }
    }

    private var statusLine: some View {
        Group {
            if let notice = model.notice {
                Text(notice)
            } else if wheelStyle == .wheelA, model.isSpinning {
                // Same copy as the approved Wheel A mockup.
                Text(model.isStopping || model.isSlowingDown ? "Slowing down…" : "Spinning…")
            } else if wheelStyle == .wheelA, let category = model.lastCategory {
                Text("Landed on \(category.name)")
            } else if model.isStopping {
                Text("Slowing down…")
            } else if model.isSpinning {
                Text("Spinning…")
            } else if let category = model.lastCategory {
                Text("Last landed on \(category.name)")
            } else if let last = model.history.results.last,
                      let category = model.catalog?.category(withId: last.categoryId) {
                // Data nit: "Tap to spin" is only for someone who has never spun.
                Text("Last landed on \(category.name)")
            } else if model.history.totalSpins == 0 {
                Text(effectiveSpinOptions.spinForMe ? SpinOptions.Copy.hintSpinForMe : SpinOptions.Copy.hintClassic)
            } else {
                Text(verbatim: " ")
            }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        // Static status, not a control. XCUI hit-area audits should skip this
        // ("Hit area too small: Tap to spin" was a false positive on the hint).
        .accessibilityIdentifier("roulette-status")
        .accessibilityAddTraits(.updatesFrequently)
        // Fixed height per Dynamic Type size (one line, two at accessibility
        // sizes), so a longer status never resizes the wheel mid-spin.
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1, reservesSpace: true)
        .minimumScaleFactor(0.8)
        .frame(minHeight: 18)
    }
}

#Preview {
    RouletteView(model: .preview())
        .environment(PersonalRatingsStore(fileStore: nil))
        .environment(SpinHistoryStore(fileStore: nil))
        .environment(CommunityService.preview())
}


/// The rotating wheel, observing only what it draws (`catalog`, `geometry`,
/// `rotation`). Keep it this way: with `@Observable`, a view's change tracking
/// fires once per render, so if the parent also read `rotation` and some other
/// spin state (`isSpinning`, `notice`, …) changed first in the same update, the
/// animated `rotation` change was folded into that non-animated update and the
/// wheel jumped to its target instead of spinning. That only stayed hidden for
/// Button taps (whose updates SwiftUI batches); wheel taps, VoiceOver
/// activation, Magic Tap and Spin Again all froze.
private struct SpinningWheel: View {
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

/// Wheel A's counterpart of `SpinningWheel`: the wheel and ball follow the spin's `BallSpin`
/// on the frame clock; at rest the wheel shows `rotation`.
private struct SpinningWheelA: View {
    let model: RouletteViewModel
    var seasonalTheme: SeasonalTheme? = nil

    var body: some View {
        WheelAView(
            categories: model.catalog?.categories ?? [],
            geometry: model.geometry,
            rotation: model.rotation,
            ball: model.ballSpin,
            isSpinning: model.isSpinning,
            seasonalTheme: seasonalTheme
        )
    }
}
