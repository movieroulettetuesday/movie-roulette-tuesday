import XCTest
@testable import MRTCore
import MRTShared

final class TasteInputsTests: XCTestCase {
    func testExistingUserIsSetOnceAndNeverRecomputed() {
        var local = TasteLocalState()
        var ratings = PersonalRatings()
        local.markExistingUserIfUnset(ratings: ratings, spinCount: 0, services: MyServices())
        XCTAssertEqual(local.existingUser, false)
        ratings.setRating(4, for: "m1")
        local.markExistingUserIfUnset(ratings: ratings, spinCount: 3, services: MyServices(ids: [8]))
        XCTAssertEqual(local.existingUser, false, "never recomputed")

        var other = TasteLocalState()
        other.markExistingUserIfUnset(ratings: PersonalRatings(), spinCount: 1, services: MyServices())
        XCTAssertEqual(other.existingUser, true)
        var third = TasteLocalState()
        third.markExistingUserIfUnset(ratings: PersonalRatings(), spinCount: 0, services: MyServices(ids: [8]))
        XCTAssertEqual(third.existingUser, true)
    }

    func testKeptSpinRule() {
        var t = KeptSpinTracker()
        t.revealed(movieId: "a", day: 10)
        t.respun()
        XCTAssertNil(t.keep(), "a re-spun pick is not kept")
        t.revealed(movieId: "b", day: 11)
        XCTAssertEqual(t.keep(), TasteSpin(movieId: "b", day: 11))
        XCTAssertNil(t.keep(), "kept once")
    }

    func testLocalStateDecodesMissingKeysToDefaults() throws {
        let s = try JSONDecoder().decode(TasteLocalState.self, from: Data("{}".utf8))
        XCTAssertEqual(s, TasteLocalState())
        XCTAssertTrue(s.personalize)
        XCTAssertFalse(s.rewatch)
        XCTAssertNil(s.existingUser)
    }

    func testStateMapsStoresAndNotForMeWins() {
        var ratings = PersonalRatings()
        ratings.setRating(5, for: "m1")
        ratings.setStatus(.wantToWatch, for: "m2")
        var local = TasteLocalState()
        local.notForMe = ["m2", "m3"]
        local.existingUser = true
        let st = TasteInputs.state(local: local, ratings: ratings, recentSpins: [], serviceNames: ["Netflix"], now: Date())
        XCTAssertEqual(st.personal?["m1"]?.halfStars, 10)
        XCTAssertEqual(st.personal?["m2"]?.status, "wantToWatch")
        XCTAssertEqual(st.personal?["m2"]?.notInterested, true)
        XCTAssertEqual(st.personal?["m3"]?.notInterested, true)
        XCTAssertEqual(st.services, ["Netflix"])
        XCTAssertEqual(st.existingUser, true)
    }

    func testRecentSpinsCappedToWindow() {
        let spins = (0..<15).map { SpinResult(movieId: "m\($0)", categoryId: "c") }
        let st = TasteInputs.state(local: TasteLocalState(), ratings: PersonalRatings(), recentSpins: spins, serviceNames: [], now: Date())
        XCTAssertEqual(st.recentSpins?.count, TasteModel.recentSpinWindow)
        XCTAssertEqual(st.recentSpins?.last?.movieId, "m14")
    }

    func testDayNumberIsWholeLocalDays() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/New_York")!
        let late = ISO8601DateFormatter().date(from: "2026-12-02T04:30:00Z")! // 11:30 PM ET Dec 1
        let next = ISO8601DateFormatter().date(from: "2026-12-02T05:30:00Z")! // 12:30 AM ET Dec 2
        XCTAssertEqual(TasteInputs.dayNumber(next, calendar: cal) - TasteInputs.dayNumber(late, calendar: cal), 1)
    }

    func testServiceNamesFromCatalogProviders() {
        let movie = Movie(id: "m1", title: "T", year: 2000, genre: "Drama", streaming: StreamingInfo(stream: [.init(id: 8, name: "Netflix")]))
        let cat = MovieCatalog(categories: [], movies: [movie])
        XCTAssertEqual(TasteInputs.serviceNames(MyServices(ids: [8, 99]), catalog: cat), ["Netflix"])
    }

    func testResetTasteClearsModelInputsOnly() {
        var s = TasteLocalState()
        s.lovedMovies = ["a"]; s.notForMe = ["b"]; s.keptSpins = [TasteSpin(movieId: "c", day: 1)]; s.rewatch = true
        s.resetTaste()
        XCTAssertTrue(s.lovedMovies.isEmpty && s.notForMe.isEmpty && s.keptSpins.isEmpty)
        XCTAssertTrue(s.rewatch)
    }
}

final class TasteReasonTextTests: XCTestCase {
    let look = TasteReasonText.Lookup(
        movieTitle: { ["h": "Hereditary", "x": "Alien"][$0] }, halfStars: { $0 == "h" ? 9 : nil },
        categoryName: { $0 == "c1" ? "Cult Classics" : nil }, episodeTitle: { $0 == "Buzzsprout-1" ? "Possession" : nil })

    func testCopy() {
        func t(_ r: TasteReason) -> String? { TasteReasonText.text(r, look) }
        XCTAssertEqual(t(.init(kind: "becauseYouLiked", movieId: "h")), "Because you rated Hereditary 4½ stars")
        XCTAssertEqual(t(.init(kind: "becauseYouLiked", movieId: "x")), "Because you love Alien")
        XCTAssertEqual(t(.init(kind: "freeOn", provider: "Kanopy")), "Free on Kanopy")
        XCTAssertEqual(t(.init(kind: "onYourServices", provider: "Hulu")), "Streaming on Hulu")
        XCTAssertEqual(t(.init(kind: "onWatchlist")), "On your watchlist")
        XCTAssertEqual(t(.init(kind: "fromEpisode", episodeId: "Buzzsprout-1")), "From the episode “Possession”")
        XCTAssertEqual(t(.init(kind: "fromEpisode", episodeId: "Buzzsprout-2")), "From an episode of the show")
        XCTAssertEqual(t(.init(kind: "sameCategory", categoryId: "c1")), "Also in Cult Classics")
        XCTAssertEqual(t(.init(kind: "sameDecade", decade: 1980)), "Also from the 1980s")
        XCTAssertNil(t(.init(kind: "unknownKind")))
        XCTAssertEqual(TasteReasonText.first([.init(kind: "becauseYouLiked", movieId: "zz"), .init(kind: "onWatchlist")], look), "On your watchlist")
    }
}

final class OnboardingInputsTests: XCTestCase {
    func testGridOrderNewestEpisodeFirst() {
        let ms = [Movie(id: "a", title: "Zed", year: 1, genre: "g", episodeIds: ["Buzzsprout-9"]),
                  Movie(id: "b", title: "Bee", year: 1, genre: "g"),
                  Movie(id: "c", title: "Cee", year: 1, genre: "g", episodeIds: ["Buzzsprout-10", "Buzzsprout-2"]),
                  Movie(id: "d", title: "Ant", year: 1, genre: "g")]
        XCTAssertEqual(TasteInputs.onboardingOrder(ms).map(\.id), ["c", "a", "d", "b"])
    }

    func testSheetForNewUsersCardForExisting() {
        var s = TasteLocalState()
        XCTAssertFalse(TasteInputs.showsOnboardingSheet(s), "not before the flag is set")
        s.existingUser = false
        XCTAssertTrue(TasteInputs.showsOnboardingSheet(s)); XCTAssertFalse(TasteInputs.showsOnboardingCard(s))
        s.existingUser = true
        XCTAssertTrue(TasteInputs.showsOnboardingCard(s)); XCTAssertFalse(TasteInputs.showsOnboardingSheet(s))
        s.onboardingDismissed = true
        XCTAssertFalse(TasteInputs.showsOnboardingCard(s))
    }
}

final class RateAfterWatchingTests: XCTestCase {
    func testPromptsOnlyWhenNewlyWatchedAndUnrated() {
        XCTAssertTrue(RateAfterWatching.shouldPrompt(from: nil, to: .watched, halfStars: nil))
        XCTAssertTrue(RateAfterWatching.shouldPrompt(from: .wantToWatch, to: .watched, halfStars: nil))
        XCTAssertFalse(RateAfterWatching.shouldPrompt(from: .watched, to: .watched, halfStars: nil))
        XCTAssertFalse(RateAfterWatching.shouldPrompt(from: nil, to: .watched, halfStars: 6))
        XCTAssertFalse(RateAfterWatching.shouldPrompt(from: nil, to: .wantToWatch, halfStars: nil))
    }
}
