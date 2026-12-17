import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore
import MRTShared

/// 1.3 Spin options (spec plan-1.3/spin-options-spec.md, Android #40): defaults,
/// gating, storage outside the taste state, the services filter, the jackpot
/// fallback, Spin for me aiming, and an unchanged RNG sequence for classic spins.
@MainActor
final class SpinOptionsTests: XCTestCase {
    private let netflix = StreamingInfo.Provider(id: 8, name: "Netflix")
    private let hulu = StreamingInfo.Provider(id: 15, name: "Hulu")
    private lazy var catalog: MovieCatalog = {
        let cats = ["horror", "cult", "scifi"].map { RouletteCategory(id: $0, name: $0.capitalized, colorHex: "#C25B5E") }
        var movies: [Movie] = []
        for (ci, c) in ["horror", "cult", "scifi"].enumerated() {
            for k in 0..<4 {
                let s: StreamingInfo? = k == 0 ? StreamingInfo(stream: [netflix]) : (k == 1 ? StreamingInfo(free: [hulu]) : (k == 2 ? StreamingInfo(rent: [netflix]) : nil))
                movies.append(Movie(id: "\(c)-\(k)", title: "\(c) \(k)", year: 1990 + ci * 4 + k, genre: "Horror", categories: [c], streaming: s))
            }
        }
        movies.append(Movie(id: "empty-ish", title: "Off", year: 2001, genre: "Drama", categories: ["dry"], streaming: StreamingInfo(buy: [netflix])))
        return MovieCatalog(categories: cats + [RouletteCategory(id: "dry", name: "Dry", colorHex: "#000000")], movies: movies)
    }()
    private var geometry: WheelGeometry { WheelGeometry(categories: catalog.categories) }
    private let selector = MovieSelector()
    private let netflixOnly = MyServices(ids: [8])

    // MARK: defaults, storage, gating

    func testDefaultsAreOffAndRoundTrip() {
        let off = SpinOptions()
        XCTAssertFalse(off.spinForMe); XCTAssertFalse(off.includeRewatches); XCTAssertFalse(off.onlyMyServices)
        XCTAssertEqual(SpinOptions(serialized: ""), off)
        XCTAssertEqual(off.effective(personalize: true, hasServices: true), .classic)
        let all = SpinOptions(spinForMe: true, includeRewatches: true, onlyMyServices: true)
        XCTAssertEqual(SpinOptions(serialized: all.serialized), all)
        XCTAssertEqual(SpinOptions(serialized: "onlyMyServices"), SpinOptions(onlyMyServices: true))
    }

    func testGating() {
        let all = SpinOptions(spinForMe: true, includeRewatches: true, onlyMyServices: true)
        XCTAssertEqual(all.effective(personalize: true, hasServices: true), .init(spinForMe: true, includeRewatches: true, onlyMyServices: true))
        // Personalize off hides Spin for me and rewatches; services still apply.
        XCTAssertEqual(all.effective(personalize: false, hasServices: true), .init(spinForMe: false, includeRewatches: false, onlyMyServices: true))
        // No services picked: Only my services is off.
        XCTAssertEqual(all.effective(personalize: true, hasServices: false), .init(spinForMe: true, includeRewatches: true, onlyMyServices: false))
        // Rewatches only with Spin for me.
        XCTAssertFalse(SpinOptions(includeRewatches: true).effective(personalize: true, hasServices: true).includeRewatches)
    }

    func testOptionsSurviveResetMyTaste() throws {
        let suite = "SpinOptionsTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNotEqual(SpinOptions.storageKey, TasteLocalState.storageKey)
        defaults.set(SpinOptions(spinForMe: true, onlyMyServices: true).serialized, forKey: SpinOptions.storageKey)
        let taste = TasteStore(defaults: defaults)
        taste.edit { $0.lovedMovies = ["horror-0"]; $0.rewatch = true }
        taste.edit { $0.resetTaste() }
        XCTAssertEqual(SpinOptions(serialized: defaults.string(forKey: SpinOptions.storageKey) ?? ""), SpinOptions(spinForMe: true, onlyMyServices: true))
    }

    func testCopy() {
        XCTAssertEqual(SpinOptions.Copy.youRated(halfStars: 9), "You rated 4½★")
        XCTAssertEqual(SpinOptions.Copy.youRated(halfStars: 10), "You rated 5★")
        XCTAssertEqual(SpinOptions.Copy.emptyCategory("Cult", servicesOnly: true), "No movies on your services in Cult yet. Spin again!")
        XCTAssertEqual(SpinOptions.Copy.emptyCategory("Cult", servicesOnly: false), "No movies in Cult yet. Spin again!")
        XCTAssertEqual(SpinOptions.Copy.hintClassic, "Tap to spin: the wheel picks at random.")
        XCTAssertEqual(SpinOptions.Copy.hintSpinForMe, "Tap to spin: Spin for me leans toward your taste.")
    }

    // MARK: classic spin is unchanged

    /// With every switch off, the planner makes exactly the 1.2 draws: target, then the movie pick
    /// (or the jackpot pick), in the same order, so the generator ends in the same state.
    func testClassicSpinDrawsTheSameRandomNumbers() {
        let state = TasteInputs.state(local: TasteLocalState(), ratings: PersonalRatings(), recentSpins: [], serviceNames: [], now: Date())
        for seed: UInt64 in 0..<300 {
            var old = SeededRandomNumberGenerator(seed: seed)
            var new = SeededRandomNumberGenerator(seed: seed)
            let jackpot = seed % 5 == 0
            // 1.2 path (RouletteViewModel before 1.3).
            let oldTarget = geometry.randomTargetRotation(from: 12, fullTurns: 5...8, using: &old)
            let landed = catalog.categories[geometry.segmentIndex(forRotation: oldTarget)]
            var oldMovie: Movie?
            if jackpot, let j = RareOutcomeRoller.jackpotPick(in: catalog, landed: landed, using: &old) { oldMovie = j.movie }
            else { oldMovie = selector.selectMovie(from: landed, in: catalog, history: [], using: &old) }
            // 1.3 path, all off.
            let aim = SpinPlanner.aim(options: .classic, catalog: catalog, state: state, services: netflixOnly, nowDay: 0, using: &new)
            XCTAssertNil(aim)
            let newTarget = SpinPlanner.target(geometry: geometry, from: 12, turns: 5...8, aim: aim, using: &new)
            XCTAssertEqual(newTarget, oldTarget, "seed \(seed)")
            let pick = SpinPlanner.pick(landed: landed, catalog: catalog, history: [], selector: selector, jackpot: jackpot,
                                        aim: nil, options: .classic, services: netflixOnly, listenerAverages: [:], using: &new)
            switch pick {
            case let .movie(m, _, isJackpot: j, pickedForYou: p):
                XCTAssertEqual(m.id, oldMovie?.id, "seed \(seed)"); XCTAssertEqual(j, jackpot); XCTAssertFalse(p)
            case let .empty(notice: n):
                XCTAssertNil(oldMovie, n)
            }
            XCTAssertEqual(new.next(), old.next(), "generator state after the spin, seed \(seed)")
        }
    }

    // MARK: Only my services

    func testOnlyMyServicesFiltersBeforeWeighting() {
        let svc = SpinOptions.Effective(spinForMe: false, includeRewatches: false, onlyMyServices: true)
        for seed: UInt64 in 0..<100 {
            var rng = SeededRandomNumberGenerator(seed: seed)
            let pick = SpinPlanner.pick(landed: catalog.categories[0], catalog: catalog, history: [], selector: selector, jackpot: false,
                                        aim: nil, options: svc, services: netflixOnly, listenerAverages: [:], using: &rng)
            // Only horror-0 streams on Netflix (horror-1 is free on Hulu, horror-2 is rent only).
            XCTAssertEqual(pick, .movie(catalog.movie(withId: "horror-0")!, catalog.categories[0], isJackpot: false, pickedForYou: false))
        }
        // Free counts too.
        var rng = SeededRandomNumberGenerator(seed: 1)
        let hulu = SpinPlanner.pick(landed: catalog.categories[1], catalog: catalog, history: [], selector: selector, jackpot: false,
                                    aim: nil, options: svc, services: MyServices(ids: [15]), listenerAverages: [:], using: &rng)
        XCTAssertEqual(hulu, .movie(catalog.movie(withId: "cult-1")!, catalog.categories[1], isJackpot: false, pickedForYou: false))
    }

    func testEmptyCategoryNotices() {
        let dry = catalog.categories[3]
        var rng = SeededRandomNumberGenerator(seed: 2)
        let svc = SpinOptions.Effective(spinForMe: false, includeRewatches: false, onlyMyServices: true)
        XCTAssertEqual(SpinPlanner.pick(landed: dry, catalog: catalog, history: [], selector: selector, jackpot: false, aim: nil,
                                        options: svc, services: netflixOnly, listenerAverages: [:], using: &rng),
                       .empty(notice: "No movies on your services in Dry yet. Spin again!"))
        let none = RouletteCategory(id: "none", name: "None", colorHex: "#000000")
        XCTAssertEqual(SpinPlanner.pick(landed: none, catalog: catalog, history: [], selector: selector, jackpot: false, aim: nil,
                                        options: .classic, services: netflixOnly, listenerAverages: [:], using: &rng),
                       .empty(notice: "No movies in None yet. Spin again!"))
    }

    func testOffServiceJackpotFallsBackToANormalPick() {
        let svc = SpinOptions.Effective(spinForMe: false, includeRewatches: false, onlyMyServices: true)
        var sawFallback = false, sawJackpot = false
        for seed: UInt64 in 0..<200 {
            var rng = SeededRandomNumberGenerator(seed: seed)
            guard case let .movie(m, _, isJackpot: j, pickedForYou: _) = SpinPlanner.pick(
                landed: catalog.categories[0], catalog: catalog, history: [], selector: selector, jackpot: true, aim: nil,
                options: svc, services: netflixOnly, listenerAverages: [:], using: &rng) else { return XCTFail("seed \(seed)") }
            XCTAssertTrue(StreamingCatalog.isOnMyServices(m, services: netflixOnly), "seed \(seed): \(m.id)")
            if j { sawJackpot = true } else { sawFallback = true; XCTAssertEqual(m.id, "horror-0") }
        }
        XCTAssertTrue(sawJackpot, "an on-service jackpot still wins")
        XCTAssertTrue(sawFallback, "an off-service jackpot falls back")
    }

    // MARK: Spin for me

    private func tasteState(_ ratings: PersonalRatings = PersonalRatings()) -> TasteState {
        TasteInputs.state(local: TasteLocalState(), ratings: ratings, recentSpins: [], serviceNames: [], now: Date())
    }

    func testSpinForMeAimsTheWheelAtThePicksCategoryIncludingTapToStop() throws {
        let sfm = SpinOptions.Effective(spinForMe: true, includeRewatches: false, onlyMyServices: false)
        for seed: UInt64 in 0..<40 {
            var rng = SeededRandomNumberGenerator(seed: seed)
            let aim = try XCTUnwrap(SpinPlanner.aim(options: sfm, catalog: catalog, state: tasteState(), services: MyServices(), nowDay: 20_000, using: &rng))
            let movie = try XCTUnwrap(catalog.movie(withId: aim.movieId))
            XCTAssertTrue(movie.categories.contains(catalog.categories[aim.categoryIndex].id))
            let target = SpinPlanner.target(geometry: geometry, from: 33, turns: 5...8, aim: aim, using: &rng)
            XCTAssertEqual(geometry.segmentIndex(forRotation: target), aim.categoryIndex)
            XCTAssertGreaterThanOrEqual(target - 33, 5 * 360)
            for current in [100.0, 1234.5, 2000] {
                let stop = try XCTUnwrap(SpinPlanner.stopTarget(from: current, geometry: geometry, aim: aim))
                XCTAssertEqual(geometry.segmentIndex(forRotation: stop), aim.categoryIndex)
                XCTAssertGreaterThan(stop, current + SpinStopPlan.minimumTravel)
                XCTAssertLessThanOrEqual(stop, current + SpinStopPlan.minimumTravel + 360)
            }
            // Landing there reveals the pick; a different landing (e.g. a forced re-spin) picks normally.
            let landed = catalog.categories[aim.categoryIndex]
            XCTAssertEqual(SpinPlanner.pick(landed: landed, catalog: catalog, history: [], selector: selector, jackpot: false, aim: aim,
                                            options: sfm, services: MyServices(), listenerAverages: [:], using: &rng),
                           .movie(movie, landed, isJackpot: false, pickedForYou: true))
            let other = catalog.categories[(aim.categoryIndex + 1) % 3]
            if case let .movie(_, _, isJackpot: _, pickedForYou: p) = SpinPlanner.pick(
                landed: other, catalog: catalog, history: [], selector: selector, jackpot: false, aim: aim,
                options: sfm, services: MyServices(), listenerAverages: [:], using: &rng) { XCTAssertFalse(p) }
        }
    }

    func testSpinForMeRespectsServicesAndRewatches() throws {
        let both = SpinOptions.Effective(spinForMe: true, includeRewatches: false, onlyMyServices: true)
        for seed: UInt64 in 0..<40 {
            var rng = SeededRandomNumberGenerator(seed: seed)
            let aim = try XCTUnwrap(SpinPlanner.aim(options: both, catalog: catalog, state: tasteState(), services: netflixOnly, nowDay: 20_000, using: &rng))
            XCTAssertTrue(StreamingCatalog.isOnMyServices(catalog.movie(withId: aim.movieId)!, services: netflixOnly), aim.movieId)
        }
        // Watched 5-star movie: out without rewatches, a candidate with them (shared rule: 4★ and up).
        var ratings = PersonalRatings()
        for m in catalog.movies where m.id != "cult-0" { ratings.setStatus(.watched, for: m.id) }
        ratings.setHalfStars(10, for: "cult-0"); ratings.setStatus(.watched, for: "cult-0")
        var rng = SeededRandomNumberGenerator(seed: 3)
        XCTAssertNil(SpinPlanner.aim(options: .init(spinForMe: true, includeRewatches: false, onlyMyServices: false), catalog: catalog,
                                     state: tasteState(ratings), services: MyServices(), nowDay: 20_000, using: &rng))
        let rewatch = SpinPlanner.aim(options: .init(spinForMe: true, includeRewatches: true, onlyMyServices: false), catalog: catalog,
                                      state: tasteState(ratings), services: MyServices(), nowDay: 20_000, using: &rng)
        XCTAssertEqual(rewatch?.movieId, "cult-0")
    }
}
