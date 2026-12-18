import XCTest
@testable import MovieRouletteTuesdayTV
import MRTCore
import MRTShared

/// 1.3 Spin options on Apple TV: defaults (all off), persistence and toggling on the
/// shared `spinOptions.v1` key, gating, the indicator labels, and the Spin for me
/// context the shared view model reads on Apple TV.
@MainActor
final class TVSpinOptionsTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suite = "TVSpinOptionsTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func store(_ options: SpinOptions) {
        defaults.set(options.serialized, forKey: SpinOptions.storageKey)
    }

    func testDefaultsAreAllOff() {
        let stored = TVSpinOptions.stored(defaults)
        XCTAssertEqual(stored, SpinOptions())
        XCTAssertFalse(stored.spinForMe); XCTAssertFalse(stored.includeRewatches); XCTAssertFalse(stored.onlyMyServices)
        XCTAssertEqual(TVSpinOptions.effective(defaults: defaults, personalize: true), .classic)
        XCTAssertTrue(TVSpinOptions.activeLabels(.classic).isEmpty)
    }

    func testTogglesPersistAndRoundTrip() {
        var o = TVSpinOptions.stored(defaults)
        o.spinForMe.toggle()
        store(o)
        XCTAssertEqual(TVSpinOptions.stored(defaults), SpinOptions(spinForMe: true))
        o = TVSpinOptions.stored(defaults); o.includeRewatches.toggle(); store(o)
        o = TVSpinOptions.stored(defaults); o.onlyMyServices.toggle(); store(o)
        XCTAssertEqual(defaults.string(forKey: SpinOptions.storageKey), "spinForMe,includeRewatches,onlyMyServices")
        // Same key and format as iPhone.
        XCTAssertEqual(SpinOptions.storageKey, "spinOptions.v1")
        o = TVSpinOptions.stored(defaults); o.spinForMe.toggle(); store(o)
        XCTAssertEqual(TVSpinOptions.stored(defaults), SpinOptions(includeRewatches: true, onlyMyServices: true))
    }

    func testGatingMatchesIPhone() {
        store(SpinOptions(spinForMe: true, includeRewatches: true, onlyMyServices: true))
        // No services picked: Only my services does not apply.
        XCTAssertEqual(TVSpinOptions.effective(defaults: defaults, personalize: true),
                       .init(spinForMe: true, includeRewatches: true, onlyMyServices: false))
        defaults.set("8", forKey: MyServices.storageKey)
        XCTAssertEqual(TVSpinOptions.effective(defaults: defaults, personalize: true),
                       .init(spinForMe: true, includeRewatches: true, onlyMyServices: true))
        // Personalize off: Spin for me and rewatches do not apply; services still do.
        XCTAssertEqual(TVSpinOptions.effective(defaults: defaults, personalize: false),
                       .init(spinForMe: false, includeRewatches: false, onlyMyServices: true))
        // Rewatches need Spin for me.
        store(SpinOptions(includeRewatches: true))
        XCTAssertEqual(TVSpinOptions.effective(defaults: defaults, personalize: true), .classic)
    }

    func testActiveIndicatorLabels() {
        XCTAssertEqual(TVSpinOptions.activeLabels(.init(spinForMe: true, includeRewatches: false, onlyMyServices: true)),
                       ["Spin for me", "Only my services"])
        XCTAssertEqual(TVSpinOptions.activeLabels(.init(spinForMe: true, includeRewatches: true, onlyMyServices: false)),
                       ["Spin for me", "Include rewatches"])
    }

    func testUITestResetAndSeedArgument() {
        store(SpinOptions(spinForMe: true))
        TVSpinOptions.resetForUITests(arguments: [], defaults: defaults)
        XCTAssertEqual(TVSpinOptions.stored(defaults), SpinOptions(spinForMe: true), "real launches keep the choice")
        TVSpinOptions.resetForUITests(arguments: ["-MRTUITest"], defaults: defaults)
        XCTAssertEqual(TVSpinOptions.stored(defaults), SpinOptions())
        TVSpinOptions.resetForUITests(arguments: ["-MRTUITest", "-MRTSpinOptions", "spinForMe,onlyMyServices"], defaults: defaults)
        XCTAssertEqual(TVSpinOptions.stored(defaults), SpinOptions(spinForMe: true, onlyMyServices: true))
    }

    func testSpinForMeContextUsesRatingsAndAimsAtThePicksCategory() async throws {
        let suite2 = "TVSpinOptionsVM.\(UUID().uuidString)"
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite2))
        settings.set(false, forKey: AppSettings.tickSound)
        defer { settings.removePersistentDomain(forName: suite2) }
        let model = RouletteViewModel(catalogSource: BundleCatalogSource(resourceName: "movies"),
                                      history: SpinHistoryStore(fileStore: nil), settings: settings)
        await model.load()
        let catalog = try XCTUnwrap(model.catalog)

        // Classic: nothing stored, the context is classic (RNG unchanged).
        var context = TVSpinOptions.context(model: model, ratings: PersonalRatings(), defaults: defaults)
        XCTAssertTrue(context.options.isClassic)
        XCTAssertNil(context.taste)

        // Spin for me on, with a 5-star rating and a watched movie.
        store(SpinOptions(spinForMe: true, includeRewatches: true))
        var ratings = PersonalRatings()
        let rated = try XCTUnwrap(catalog.movies.first)
        ratings.setHalfStars(10, for: rated.id)
        let personalize = TasteStore.shared.local.personalize
        context = TVSpinOptions.context(model: model, ratings: ratings, defaults: defaults)
        if personalize {
            XCTAssertTrue(context.options.spinForMe)
            XCTAssertTrue(context.options.includeRewatches)
            XCTAssertNotNil(context.taste, "Spin for me needs the taste state")
            XCTAssertEqual(context.halfStars[rated.id], 10)
            XCTAssertTrue(context.watched.contains(rated.id), "a rated movie counts as watched")
            var rng = AnyRandomNumberGenerator.system
            let aim = SpinPlanner.aim(options: context.options, catalog: catalog, state: try XCTUnwrap(context.taste),
                                      services: context.services, nowDay: context.nowDay, using: &rng)
            let a = try XCTUnwrap(aim, "Spin for me picks a movie")
            XCTAssertTrue(catalog.categories.indices.contains(a.categoryIndex))
        } else {
            XCTAssertFalse(context.options.spinForMe)
        }
    }

    func testCopyMatchesIPhone() {
        XCTAssertEqual(SpinOptions.Copy.title, "Spin options")
        XCTAssertEqual(SpinOptions.Copy.spinForMeSubtitle, "Lands on categories you like")
        XCTAssertEqual(SpinOptions.Copy.includeRewatchesSubtitle, "Adds your 4- and 5-star movies")
        XCTAssertEqual(SpinOptions.Copy.onlyMyServicesNoServices, "Pick your services in Settings › My services first")
        XCTAssertEqual(SpinOptions.Copy.pickedForYou, "Picked for you")
    }
}
