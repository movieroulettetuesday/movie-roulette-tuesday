import SwiftUI
import Observation
import QuartzCore
import MRTCore

/// Platform hooks the view model calls after its own state changes. The iOS
/// app passes `.widgetBridge` (WidgetKit); tvOS has no widget and uses `.none`.
public struct RouletteSideEffects: Sendable {
    /// A refreshed movie list was offered (applied now or when idle).
    public var catalogUpdated: @MainActor @Sendable () -> Void
    /// A spin landed and was recorded in the history.
    public var spinRecorded: @MainActor @Sendable (_ movie: Movie, _ category: RouletteCategory, _ date: Date) -> Void
    /// The reveal sheet is showing a fresh pick (taste model: a possible kept spin).
    public var spinRevealed: @MainActor @Sendable (_ movieId: String, _ date: Date) -> Void
    /// "Spin again" from the reveal: the pending pick is not kept.
    public var spinRespun: @MainActor @Sendable () -> Void

    public init(
        catalogUpdated: @escaping @MainActor @Sendable () -> Void = {},
        spinRecorded: @escaping @MainActor @Sendable (_ movie: Movie, _ category: RouletteCategory, _ date: Date) -> Void = { _, _, _ in },
        spinRevealed: @escaping @MainActor @Sendable (_ movieId: String, _ date: Date) -> Void = { _, _ in },
        spinRespun: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.catalogUpdated = catalogUpdated
        self.spinRecorded = spinRecorded
        self.spinRevealed = spinRevealed
        self.spinRespun = spinRespun
    }

    /// No side effects (previews, tests, tvOS).
    public static var none: RouletteSideEffects { RouletteSideEffects() }
}

/// State and actions for the Roulette screen.
@MainActor
@Observable
public final class RouletteViewModel {
    public enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    public struct Reveal: Identifiable, Equatable {
        public let id: UUID // the SpinResult id
        public let movie: Movie
        public let category: RouletteCategory
        /// Spin count for this movie on this device, including this spin.
        public let spinCount: Int
        /// Rare "Infamous jackpot" outcome: special reveal styling.
        public var isJackpot = false
        /// 1.3 Spin for me: the shared taste model chose this movie ("Picked for you" pill).
        public var pickedForYou = false
        /// Spin for me picked a movie the user has watched ("Rewatch pick" pill).
        public var isRewatch = false
        /// The user's own rating, shown as "You rated 4½★" on a Spin for me pick.
        public var userHalfStars: Int?

        public init(
            id: UUID,
            movie: Movie,
            category: RouletteCategory,
            spinCount: Int,
            isJackpot: Bool = false,
            pickedForYou: Bool = false,
            isRewatch: Bool = false,
            userHalfStars: Int? = nil
        ) {
            self.id = id
            self.movie = movie
            self.category = category
            self.spinCount = spinCount
            self.isJackpot = isJackpot
            self.pickedForYou = pickedForYou
            self.isRewatch = isRewatch
            self.userHalfStars = userHalfStars
        }
    }

    /// 1.3 Spin options as they apply to the next spin, plus the inputs Spin for me needs.
    /// The default is a classic spin, which draws exactly the random numbers 1.2 drew.
    public struct SpinContext {
        public var options: SpinOptions.Effective = .classic
        public var services = MyServices()
        public var taste: TasteState?
        public var nowDay: Double = 0
        public var halfStars: [String: Int] = [:]
        public var watched: Set<String> = []
        public static let classic = SpinContext()

        public init(
            options: SpinOptions.Effective = .classic,
            services: MyServices = MyServices(),
            taste: TasteState? = nil,
            nowDay: Double = 0,
            halfStars: [String: Int] = [:],
            watched: Set<String> = []
        ) {
            self.options = options
            self.services = services
            self.taste = taste
            self.nowDay = nowDay
            self.halfStars = halfStars
            self.watched = watched
        }
    }

    /// The spin follows the recorded spin sound (`SpinMotion`): the wheel
    /// runs as long as the clip's ratchet and stops on its final thunk.
    /// Reduce Motion keeps that timeline but turns the wheel only 1–2 times.
    public static var spinDuration: Double { SpinSoundTrack.spinDuration }
    public static let fullTurns = 5...8
    public static let reducedMotionFullTurns = 1...2
    /// Selection haptics closer together than this are skipped.
    public static let hapticMinInterval = 0.045
    /// Pause on "Re-spin forced!" before the automatic re-spin.
    public static let forcedRespinDelay = 1.6

    public private(set) var loadState: LoadState = .loading
    public private(set) var catalog: MovieCatalog?
    public private(set) var geometry = WheelGeometry(segmentCount: 1)
    /// Total clockwise rotation in degrees. Accumulates across spins; never reset.
    public private(set) var rotation: Double = 0
    public private(set) var isSpinning = false
    /// Static extra rotation drawn while a stopped spin decelerates (SpinStopPlan.offset); 0 otherwise.
    public private(set) var stopOffset: Double = 0
    /// True from a stop tap until the wheel has settled.
    public private(set) var isStopping = false
    /// The spin in flight can be stopped early (clip-timed spins only).
    public private(set) var spinIsStoppable = false
    public private(set) var lastCategory: RouletteCategory?
    public private(set) var notice: String?
    /// Bumped on every reveal; drives the haptic.
    public private(set) var revealCount = 0
    /// Big overlay text for rare outcomes ("RE-SPIN FORCED!").
    public private(set) var rareBanner: String?
    /// True between a forced re-spin message and the automatic re-spin.
    public private(set) var isAwaitingForcedRespin = false
    public var reveal: Reveal?

    public let history: SpinHistoryStore

    /// Set by the view from the environment; shortens the spin.
    @ObservationIgnored public var reduceMotion = false
    /// Set by the view (`WheelStyle`): Wheel A spins script the ball (`BallPath`) and its strikes.
    @ObservationIgnored public var wheelA = false
    /// Wheel A: the ball of the spin in flight, or of the last spin (it stays seated). Nil before
    /// the first Wheel A spin and for spins without a scripted ball (short stress spins).
    public private(set) var ballSpin: BallSpin?
    /// Wheel A: the ball has left the track (Drop, 4.20 s on), or a stop is decelerating it.
    public private(set) var isSlowingDown = false
    /// Bumped each time the wheel lands (VoiceOver announces the landed category).
    public private(set) var landCount = 0
    @ObservationIgnored private var slowDownTask: Task<Void, Never>?

    private let catalogSource: any MovieCatalogSource
    /// Background GitHub refresh; nil = bundled/cached list only.
    private let catalogRefresher: CatalogRefresher?
    /// A refreshed list that arrived mid-spin or while a reveal is up; applied when idle.
    @ObservationIgnored private var pendingCatalog: MovieCatalog?
    /// Called after a refreshed movie list is applied (Where to Watch alerts check).
    @ObservationIgnored public var onRefreshApplied: @MainActor (MovieCatalog) -> Void = { _ in }
    @ObservationIgnored private var catalogRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var lastCatalogRefresh: ContinuousClock.Instant?
    /// Launch + pull-to-refresh can fire together; refreshes closer than this are skipped.
    public static let catalogRefreshMinInterval: Duration = .seconds(15)
    private let selector: MovieSelector
    @ObservationIgnored private var rng: AnyRandomNumberGenerator
    @ObservationIgnored private var spinAgainRequested = false
    private let feedback: SpinFeedback
    /// Fires the crossing haptics for the spin in flight (main actor).
    @ObservationIgnored private var hapticsTask: Task<Void, Never>?
    /// Identifies the spin in flight; a stale completion/watchdog is ignored.
    @ObservationIgnored private var spinToken = 0
    /// When the spin in flight should end (its animation's full duration).
    @ObservationIgnored private var spinEndsAt: ContinuousClock.Instant?
    /// The clip-timed spin in flight (for tap-to-stop).
    @ObservationIgnored private var activeSpin: (start: Double, target: Double, motion: SpinMotion, began: CFTimeInterval, control: SpinStopControl, wasForcedRespin: Bool)?
    /// Where a stopped spin lands; applied to `rotation` when it settles.
    @ObservationIgnored private var pendingFinalRotation: Double?
    /// Finishes the spin if SwiftUI never delivers the animation completion
    /// (e.g. the wheel was off-screen), so the wheel can't get stuck "spinning".
    @ObservationIgnored private var watchdogTask: Task<Void, Never>?
    /// Set by `cancelSpin()`: the spin in flight ends with no result.
    @ObservationIgnored private var cancelRequested = false
    /// The single pending automatic re-spin (never more than one).
    @ObservationIgnored private var forcedRespinTask: Task<Void, Never>?
    /// A Siri spin waiting until the wheel is idle and the catalog is loaded.
    @ObservationIgnored private var queuedHandoff: PendingSpin?
    /// The Siri spin currently animating. Finish uses it instead of rolling again.
    @ObservationIgnored private var activeHandoff: PendingSpin?
    /// DEBUG stress runs: very short spins (unless `stressRealTiming`), no forced-respin pause.
    @ObservationIgnored private var stressMode = false
    /// DEBUG stress runs with the real, full-length clip-timed spins.
    @ObservationIgnored private var stressRealTiming = false
    private let settings: UserDefaults
    private let sideEffects: RouletteSideEffects
    /// Read at the start of each spin (Spin options sheet, ratings, services). Set by RouletteView.
    @ObservationIgnored public var spinContext: @MainActor () -> SpinContext = { .classic }
    @ObservationIgnored private var activeContext = SpinContext.classic
    @ObservationIgnored private var aim: SpinPlanner.Aim?

    /// Cached listener averages (movie id -> stars) for the jackpot weighting.
    /// Read synchronously at spin time; never fetches.
    private let listenerAverages: @MainActor () -> [String: Double]

    public init(
        catalogSource: any MovieCatalogSource,
        catalogRefresher: CatalogRefresher? = nil,
        history: SpinHistoryStore,
        selector: MovieSelector = MovieSelector(),
        rng: AnyRandomNumberGenerator = .system,
        settings: UserDefaults = .standard,
        sideEffects: RouletteSideEffects = .none,
        listenerAverages: @escaping @MainActor () -> [String: Double] = { [:] }
    ) {
        self.catalogSource = catalogSource
        self.catalogRefresher = catalogRefresher
        self.history = history
        self.selector = selector
        self.rng = rng
        self.settings = settings
        self.sideEffects = sideEffects
        self.listenerAverages = listenerAverages
        self.feedback = SpinFeedback()
    }

    /// Tap-to-stop is available: spinning, not already stopping, not a stress run.
    public var canStop: Bool { isSpinning && spinIsStoppable && !isStopping }

    /// A spin (or a pending forced re-spin) can be called off: tvOS Menu.
    public var canCancel: Bool { isSpinning || isAwaitingForcedRespin }

    public var canSpin: Bool {
        catalog != nil && !isSpinning && reveal == nil && !isAwaitingForcedRespin
    }

    /// In-flight catalog load, shared so ContentView and RouletteView never load twice.
    @ObservationIgnored private var catalogLoadTask: Task<Void, Never>?

    /// Loads the catalog once. Safe to call from several views at the same time:
    /// later callers await the in-flight load. After a failure the next call retries.
    public func load() async {
        guard catalog == nil else { return }
        if let catalogLoadTask {
            await catalogLoadTask.value
            return
        }
        let task = Task { await performLoad() }
        catalogLoadTask = task
        await task.value
        catalogLoadTask = nil
    }

    private func performLoad() async {
        loadState = .loading
        do {
            let loaded = try await catalogSource.loadCatalog()
            guard !loaded.categories.isEmpty else {
                loadState = .failed("The movie list couldn’t be loaded. Check your connection and try again.")
                return
            }
            // A remote refresh may have landed first; it is newer, keep it.
            guard catalog == nil else { loadState = .loaded; return }
            apply(loaded.deduplicated())
        } catch {
            loadState = .failed("The movie list couldn’t be loaded. Check your connection and try again.")
        }
    }

    public func spin() {
        startSpin(isForcedRespin: false)
    }

    /// Plays a spin Siri already resolved and saved. The wheel lands on that
    /// category; history is not written again.
    public func enqueueHandedOffSpin(_ spin: PendingSpin) {
        queuedHandoff = spin
        beginQueuedHandoffIfPossible()
    }

    private func beginQueuedHandoffIfPossible() {
        guard let spin = queuedHandoff, catalog != nil, canSpin else { return }
        queuedHandoff = nil
        startSpin(isForcedRespin: false, handoff: spin)
    }

    // MARK: Remote catalog

    /// Fetches the latest movie list (short timeout, off the main actor) and swaps
    /// it in when it validates. Never blocks the UI; failures keep the current list.
    /// Swaps are deferred while a spin or reveal is in progress.
    public func refreshRemoteCatalog() async {
        guard let catalogRefresher else { return }
        if let catalogRefreshTask { await catalogRefreshTask.value; return }
        let now = ContinuousClock.now
        if let last = lastCatalogRefresh, now - last < Self.catalogRefreshMinInterval { return }
        lastCatalogRefresh = now
        let task = Task { [weak self] in
            guard let fresh = try? await catalogRefresher.refresh() else { return }
            self?.offerRefreshedCatalog(fresh)
        }
        catalogRefreshTask = task
        await task.value
        catalogRefreshTask = nil
    }

    /// Movie ids are the stable key for spin history, ratings and votes, so a new
    /// list simply replaces the old one; ids that disappear keep their history.
    public func offerRefreshedCatalog(_ fresh: MovieCatalog) {
        let clean = fresh.deduplicated()
        guard clean != catalog else { return }
        if catalog == nil || isIdleForCatalogSwap {
            apply(clean)
            onRefreshApplied(clean)
        } else {
            pendingCatalog = clean
        }
        sideEffects.catalogUpdated()
    }

    private var isIdleForCatalogSwap: Bool {
        !isSpinning && reveal == nil && !isAwaitingForcedRespin
    }

    private func applyPendingCatalogIfIdle() {
        guard let pending = pendingCatalog, isIdleForCatalogSwap else { return }
        pendingCatalog = nil
        defer { onRefreshApplied(pending) }
        if pending != catalog { apply(pending) }
    }

    private func apply(_ clean: MovieCatalog) {
        catalog = clean
        geometry = WheelGeometry(categories: clean.categories)
        loadState = .loaded
        // Next turn, so a catalog swap in the middle of startSpin can't start a second spin.
        Task { @MainActor [weak self] in self?.beginQueuedHandoffIfPossible() }
    }

    private func startSpin(isForcedRespin: Bool, handoff: PendingSpin? = nil) {
        if isForcedRespin {
            isAwaitingForcedRespin = false
        }
        applyPendingCatalogIfIdle()
        guard canSpin else {
            if let handoff { queuedHandoff = handoff }
            return
        }
        if let handoff, !canAnimate(handoff) {
            installHandedOffReveal(handoff)
            return
        }
        cancelRequested = false
        spinToken &+= 1
        let token = spinToken
        let start = rotation
        let shortStress = stressMode && !stressRealTiming
        let turns = (reduceMotion || shortStress) ? Self.reducedMotionFullTurns : Self.fullTurns
        let target: Double
        if let handoff {
            let index = catalog?.categories.firstIndex(where: { $0.id == handoff.landedCategoryID })
            let landed = index.flatMap {
                geometry.targetRotation(landingOn: $0, from: start, fullTurns: Int.random(in: turns, using: &rng))
            }
            guard let landed else {
                installHandedOffReveal(handoff)
                return
            }
            target = landed
            activeHandoff = handoff
            aim = nil
        } else {
            activeHandoff = nil
            let context = spinContext()
            activeContext = context
            aim = nil
            if let catalog, let taste = context.taste {
                aim = SpinPlanner.aim(options: context.options, catalog: catalog, state: taste,
                                      services: context.services, nowDay: context.nowDay, using: &rng)
            }
            target = SpinPlanner.target(geometry: geometry, from: start, turns: turns, aim: aim, using: &rng)
        }
        let duration: Double
        let animation: Animation
        let crossings: [Double]
        var playback: BallPlayback?
        var stopControl: SpinStopControl?
        activeSpin = nil
        pendingFinalRotation = nil
        if shortStress {
            duration = Self.stressSpinDuration
            animation = .easeOut(duration: duration)
            crossings = SpinTicks.tickTimes(from: start, to: target, geometry: geometry,
                                            curve: .easeOut, duration: duration, minInterval: 0)
        } else {
            // Timing (not outcome) is locked to the recorded clip.
            let motion = SpinMotion.plan(from: start, to: target, geometry: geometry)
            let control = SpinStopControl()
            duration = motion.duration
            animation = Animation(SpinMotionAnimation(motion: motion, id: token, stop: control))
            crossings = motion.crossingTimes
            activeSpin = (start, target, motion, CACurrentMediaTime(), control, isForcedRespin)
            stopControl = control
            if wheelA, let path = BallPath(seed: UInt64.random(in: .min ... .max), geometry: geometry,
                                           wheelStart: start, wheelEnd: target) {
                playback = BallPlayback(path: path, reduceMotion: reduceMotion)
            }
        }
        startFeedback(crossings: crossings, ball: playback)
        spinEndsAt = ContinuousClock.now.advanced(by: .seconds(duration))
        // The animated `rotation` change goes first, before any other observed
        // state changes in this update (see SpinningWheel in RouletteView).
        // `.removed` fires once the animation has fully finished (iOS 17).
        withAnimation(animation, completionCriteria: .removed) {
            rotation = target
        } completion: { [weak self] in
            self?.spinAnimationEnded(token: token, wasForcedRespin: isForcedRespin)
        }
        isSpinning = true
        isStopping = false
        isSlowingDown = false
        slowDownTask?.cancel()
        slowDownTask = nil
        if let playback, let stopControl {
            ballSpin = BallSpin(id: token, playback: playback, began: Date(), control: stopControl)
            slowDownTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(BallPath.orbitEnd))
                guard !Task.isCancelled, let self, self.spinToken == token, self.isSpinning else { return }
                self.isSlowingDown = true
            }
        } else if wheelA {
            ballSpin = nil
        }
        // A handed-off spin has to reach the snippet's category, so it can't be stopped early.
        spinIsStoppable = activeSpin != nil && activeHandoff == nil
        notice = isForcedRespin ? "Re-spin forced! Here we go again…" : nil
        watchdogTask?.cancel()
        watchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration + RouletteViewModel.watchdogGrace))
            guard !Task.isCancelled else { return }
            self?.finishSpin(token: token, wasForcedRespin: isForcedRespin)
        }
    }

    /// Tap to stop: picks a new random landing at least ~1/3 turn ahead and
    /// decelerates to it over ~0.8 s (SpinStopPlan). The spin sound fades out
    /// over the same time and the haptic ticks follow the slowing wheel. The
    /// result is recorded exactly once, by the usual completion/watchdog path.
    public func stopEarly() {
        guard canStop, let spin = activeSpin else { return }
        // Lead slightly: the animation clock starts a hair after `began`, so
        // the next frame is always past the plan's start (no one-frame jump).
        let elapsed = max(0, CACurrentMediaTime() - spin.began - Self.stopLead)
        guard var plan = SpinStopPlan.make(
            motion: spin.motion, start: spin.start, oldTarget: spin.target,
            elapsed: elapsed, geometry: geometry, using: &rng
        ) else { return }
        // Spin for me: tap-to-stop still lands on the pick's category.
        if let aim, let aimed = SpinPlanner.stopTarget(from: plan.currentAngle, geometry: geometry, aim: aim) {
            plan = SpinStopPlan(startTime: plan.startTime, start: plan.start, oldTarget: plan.oldTarget,
                                currentAngle: plan.currentAngle, newTarget: aimed)
        }
        guard spin.control.set(plan) else { return }
        isStopping = true
        pendingFinalRotation = plan.newTarget
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { stopOffset = plan.offset }

        // Sound fades over the decel; haptics follow the new, slowing crossings.
        feedback.stopClip(fade: true, duration: SpinStopPlan.duration)
        hapticsTask?.cancel()
        hapticsTask = nil
        if AppSettings.bool(AppSettings.haptics, store: settings) {
            let ticks = SpinTicks.thinned(plan.crossingTimes(geometry: geometry), minInterval: Self.hapticMinInterval)
            // Wheel A: the compressed drop and hop strike the frets too (times from the stop).
            let strikes = (ballSpin?.id == spinToken ? ballSpin?.playback.strikes(stop: plan) : nil) ?? []
            let events = Self.hapticEvents(ticks: ticks,
                                           strikes: strikes.map { BallPlayback.Strike(time: $0.time - plan.startTime, intensity: $0.intensity) })
            scheduleHaptics(events)
        }

        let token = spinToken
        let remaining = max(0, plan.endTime - (CACurrentMediaTime() - spin.began))
        spinEndsAt = ContinuousClock.now.advanced(by: .seconds(remaining))
        let wasForced = spin.wasForcedRespin
        watchdogTask?.cancel()
        watchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(remaining + RouletteViewModel.watchdogGrace))
            guard !Task.isCancelled else { return }
            self?.finishSpin(token: token, wasForcedRespin: wasForced)
        }
    }

    /// tvOS Menu during a spin: the spin is called off. The wheel slows to a
    /// stop as for `stopEarly()` (or, if it can't be stopped any more, runs
    /// out), then nothing is revealed or recorded and the last result stays.
    /// A pending forced re-spin is cancelled. iOS never calls this.
    public func cancelSpin() {
        if isAwaitingForcedRespin {
            forcedRespinTask?.cancel()
            forcedRespinTask = nil
            isAwaitingForcedRespin = false
            rareBanner = nil
            notice = nil
            applyPendingCatalogIfIdle()
            return
        }
        guard isSpinning else { return }
        cancelRequested = true
        notice = nil
        if canStop { stopEarly() } else { stopFeedback() }
    }

    public static let stopLead = 0.03
    public static let stressSpinDuration = 0.25
    public static let watchdogGrace = 1.5

    /// Stops the spin sound (fade) and pending haptics: view disappeared or
    /// app went to the background. The spin result itself is unaffected.
    public func stopFeedback() {
        slowDownTask?.cancel()

        hapticsTask?.cancel()
        hapticsTask = nil
        feedback.stopClip(fade: true)
    }

    /// Starts the recorded spin sound (whole clip, once; audio queue, never
    /// main) and schedules a selection haptic at each boundary crossing (main
    /// actor), both measured from this instant, the animation's start.
    /// Wheel A (`ball` set): the wheel's ticks stop when the ball leaves the track (4.20 s) and the
    /// ball's fret strikes take over, on the ball-drop clip's impacts (`BallPath.hopLandings`); the
    /// clip itself starts at `BallPath.soundStart` when it is bundled (never under Reduce Motion).
    private func startFeedback(crossings: [Double], ball: BallPlayback? = nil) {
        hapticsTask?.cancel()
        hapticsTask = nil
        let sound = AppSettings.bool(AppSettings.tickSound, store: settings)
        let haptics = AppSettings.bool(AppSettings.haptics, store: settings)
        feedback.stopClip(fade: false)  // a previous clip never overlaps a new spin
        guard sound || haptics else { return }
        feedback.prepare(sound: sound, haptics: haptics)
        if sound { feedback.startClip(startedAt: CACurrentMediaTime(), ballDrop: ball.map { !$0.reduceMotion } ?? false) }
        guard haptics else { return }
        let ticks = SpinTicks.thinned(ball == nil ? crossings : crossings.filter { $0 < BallPath.orbitEnd },
                                      minInterval: Self.hapticMinInterval)
        scheduleHaptics(Self.hapticEvents(ticks: ticks, strikes: ball?.strikes() ?? []))
    }

    enum HapticEvent: Equatable {
        case tick
        case strike(Double)
    }

    /// Ticks and strikes in time order (seconds from now).
    nonisolated static func hapticEvents(ticks: [Double], strikes: [BallPlayback.Strike]) -> [(time: Double, event: HapticEvent)] {
        (ticks.map { ($0, HapticEvent.tick) } + strikes.map { ($0.time, HapticEvent.strike($0.intensity)) })
            .sorted { $0.0 < $1.0 }
            .map { (time: $0.0, event: $0.1) }
    }

    private func scheduleHaptics(_ events: [(time: Double, event: HapticEvent)]) {
        guard !events.isEmpty else { return }
        let feedback = self.feedback
        hapticsTask = Task { @MainActor in
            let clock = ContinuousClock()
            let began = clock.now
            for item in events {
                try? await Task.sleep(until: began.advanced(by: .seconds(item.time)), clock: clock)
                if Task.isCancelled { return }
                switch item.event {
                case .tick: feedback.crossing()
                case .strike(let intensity): feedback.strike(intensity: intensity)
                }
            }
        }
    }

    /// The reveal must never come before the wheel has stopped: if SwiftUI
    /// reports the animation done early (e.g. its completion got tied to
    /// another transaction), finish at the planned end instead.
    private func spinAnimationEnded(token: Int, wasForcedRespin: Bool) {
        guard isSpinning, token == spinToken else { return }
        if let end = spinEndsAt, end - ContinuousClock.now > .milliseconds(50) {
            Task { @MainActor [weak self] in
                try? await Task.sleep(until: end, clock: ContinuousClock())
                self?.finishSpin(token: token, wasForcedRespin: wasForcedRespin)
            }
            return
        }
        finishSpin(token: token, wasForcedRespin: wasForcedRespin)
    }

    /// Called from the reveal sheet: dismiss, then spin once the sheet is gone.
    public func spinAgain() {
        // Port decision 2: a re-spun pick is not kept.
        sideEffects.spinRespun()
        spinAgainRequested = true
        reveal = nil
    }

    public func revealDismissed() {
        applyPendingCatalogIfIdle()
        if spinAgainRequested {
            spinAgainRequested = false
            // Next main-actor turn: outside the sheet-dismissal transaction, so the
            // spin's animation (and its completion) is entirely its own.
            Task { @MainActor [weak self] in self?.spin() }
            return
        }
        beginQueuedHandoffIfPossible()
    }

    private func finishSpin(token: Int, wasForcedRespin: Bool) {
        // Exactly once per spin: whichever of completion/watchdog comes first.
        guard isSpinning, token == spinToken else { return }
        defer { isSpinning = false; isStopping = false; isSlowingDown = false; spinIsStoppable = false; activeSpin = nil }
        slowDownTask?.cancel()
        slowDownTask = nil
        // A stopped spin: fold the offset into `rotation` (same drawn angle).
        if let final = pendingFinalRotation {
            pendingFinalRotation = nil
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                rotation = final
                stopOffset = 0
            }
        }
        watchdogTask?.cancel()
        watchdogTask = nil
        hapticsTask?.cancel()
        hapticsTask = nil
        // Normal spins end on the clip's last thunk (let its decay ring out);
        // short stress spins end early, so fade the clip.
        if stressMode && !stressRealTiming { feedback.stopClip(fade: true) }
        rareBanner = nil
        if let handoff = activeHandoff {
            activeHandoff = nil
            cancelRequested = false
            installHandedOffReveal(handoff)
            return
        }
        if cancelRequested {
            cancelRequested = false
            return
        }
        guard let catalog else { return }

        // The winner comes purely from the final angle, using the same geometry the wheel is drawn with.
        let index = geometry.segmentIndex(forRotation: rotation)
        guard catalog.categories.indices.contains(index) else { return }
        let landed = catalog.categories[index]
        lastCategory = landed
        landCount += 1

        // Rare outcomes (~1% each; always on). Re-spins never chain.
        let policy = RareOutcomePolicy(isEnabled: true)
        let outcome = RareOutcomeRoller.roll(
            policy: policy,
            infamousAvailable: !RareOutcomeRoller.jackpotCandidates(in: catalog).isEmpty,
            allowRespin: !wasForcedRespin,
            using: &rng
        )

        if outcome == .forcedRespin {
            notice = "Re-spin forced! The wheel demands a do-over."
            rareBanner = "RE-SPIN FORCED!"
            isAwaitingForcedRespin = true
            forcedRespinTask?.cancel()
            let delay = stressMode ? 0.2 : RouletteViewModel.forcedRespinDelay
            forcedRespinTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self else { return }
                self.forcedRespinTask = nil
                self.rareBanner = nil
                self.startSpin(isForcedRespin: true)
            }
            return
        }

        let context = activeContext
        let category: RouletteCategory
        let isJackpot: Bool
        let pickedForYou: Bool
        let movie: Movie
        switch SpinPlanner.pick(
            landed: landed, catalog: catalog, history: history.results, selector: selector,
            jackpot: outcome == .infamousJackpot, aim: aim, options: context.options, services: context.services,
            listenerAverages: listenerAverages(), using: &rng
        ) {
        case let .movie(m, c, isJackpot: jackpot, pickedForYou: picked):
            movie = m; category = c; isJackpot = jackpot; pickedForYou = picked
        case let .empty(notice: text):
            notice = text
            return
        }
        aim = nil
        if isJackpot { notice = "Infamous Jackpot!" }

        let result = SpinResult(movieId: movie.id, categoryId: category.id)
        history.record(result)
        sideEffects.spinRecorded(movie, category, result.timestamp)
        reveal = Reveal(
            id: result.id,
            movie: movie,
            category: category,
            spinCount: history.stats.spinCount(forMovie: movie.id),
            isJackpot: isJackpot,
            pickedForYou: pickedForYou,
            isRewatch: pickedForYou && context.watched.contains(movie.id),
            userHalfStars: pickedForYou ? context.halfStars[movie.id] : nil
        )
        revealCount += 1
        sideEffects.spinRevealed(movie.id, result.timestamp)
    }

    /// DEBUG-only: present the reveal sheet for a catalog movie without spinning
    /// (UI tests). No history is written.
    #if DEBUG
    @discardableResult
    public func installDebugReveal(movieId: String, jackpot: Bool = false) -> Bool {
        guard let catalog, let movie = catalog.movie(withId: movieId) else { return false }
        let category = movie.categories.compactMap { catalog.category(withId: $0) }.first
            ?? catalog.categories.first
        guard let category else { return false }
        if jackpot { notice = "Infamous Jackpot!" }
        reveal = Reveal(
            id: UUID(),
            movie: movie,
            category: category,
            spinCount: max(1, history.stats.spinCount(forMovie: movie.id)),
            isJackpot: jackpot
        )
        revealCount += 1
        return true
    }
    #endif

    private func canAnimate(_ handoff: PendingSpin) -> Bool {
        guard let catalog,
              catalog.movie(withId: handoff.movieID) != nil,
              catalog.categories.contains(where: { $0.id == handoff.landedCategoryID }) else { return false }
        return true
    }

    /// Shows the already-recorded spin. Does not write history or roll again.
    @discardableResult
    public func installHandedOffReveal(_ pending: PendingSpin) -> Bool {
        guard let catalog,
              let movie = catalog.movie(withId: pending.movieID),
              let category = catalog.category(withId: pending.creditedCategoryID) else { return false }
        if let landed = catalog.category(withId: pending.landedCategoryID) {
            lastCategory = landed
            landCount += 1
        }
        if pending.isJackpot { notice = "Infamous Jackpot!" }
        reveal = Reveal(
            id: pending.resultID,
            movie: movie,
            category: category,
            spinCount: history.stats.spinCount(forMovie: movie.id),
            isJackpot: pending.isJackpot
        )
        revealCount += 1
        return true
    }

}

#if DEBUG
extension RouletteViewModel {
    /// `-MRTStressRealTiming`: stress with full-length, clip-timed spins.
    public static var stressRealTimingArgument: Bool {
        ProcessInfo.processInfo.arguments.contains("-MRTStressRealTiming")
    }

    /// `-MRTStressSpins N` launch argument (DEBUG builds only).
    public static var stressSpinArgument: Int? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-MRTStressSpins"), args.indices.contains(i + 1),
              let n = Int(args[i + 1]), n > 0 else { return nil }
        return min(n, 10_000)
    }

    /// Unbuffered (stderr) so progress is visible even when output goes to a file.
    public static func stressLog(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    /// Performs `count` rapid spins with a shortened animation, presenting and
    /// auto-dismissing each reveal sheet. Progress goes to stdout as
    /// `MRT-STRESS ...` lines. Nothing else about spinning changes.
    public func runStressSpins(_ count: Int) async {
        stressMode = true
        stressRealTiming = Self.stressRealTimingArgument
        defer { stressMode = false; stressRealTiming = false }
        Self.stressLog("MRT-STRESS start \(count) realTiming=\(stressRealTiming)")
        let clock = ContinuousClock()
        var completed = 0
        var lastProgress = clock.now
        while completed < count, !Task.isCancelled {
            if reveal != nil {
                try? await Task.sleep(for: .milliseconds(400))  // let the sheet render its share card
                reveal = nil
                try? await Task.sleep(for: .milliseconds(600))  // let the dismissal finish
                lastProgress = clock.now
                continue
            }
            if canSpin {
                spin()
                completed += 1
                lastProgress = clock.now
                Self.stressLog("MRT-STRESS spin \(completed)/\(count)")
            } else if clock.now - lastProgress > .seconds(15) {
                Self.stressLog("MRT-STRESS STUCK isSpinning=\(isSpinning) awaitingRespin=\(isAwaitingForcedRespin)")
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        // Let the last spin finish and close its reveal.
        for _ in 0..<120 where isSpinning || isAwaitingForcedRespin || reveal != nil {
            if reveal != nil { try? await Task.sleep(for: .milliseconds(400)); reveal = nil }
            try? await Task.sleep(for: .milliseconds(100))
        }
        Self.stressLog("MRT-STRESS done \(completed) spins, totalSpins=\(history.totalSpins), detailed=\(history.results.count)")
    }
}
#endif

extension RouletteViewModel {
    /// Bundled data + in-memory history, for SwiftUI previews.
    public static func preview() -> RouletteViewModel {
        RouletteViewModel(
            catalogSource: BundleCatalogSource(),
            history: SpinHistoryStore(fileStore: nil)
        )
    }
}
