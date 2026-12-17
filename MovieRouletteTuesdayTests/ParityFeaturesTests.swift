import XCTest
@testable import MRTCore

/// 1.2 parity with Android: the For You page and Rewatch Favorites, If You
/// Like This visibility, and the Letterboxd import (parse, ZIP, report, apply).
final class ParityFeaturesTests: XCTestCase {
    private func movie(_ id: String, _ title: String, _ year: Int, _ genre: String = "Horror",
                       streaming: StreamingInfo? = nil) -> Movie {
        Movie(id: id, title: title, year: year, genre: genre, categories: ["c-\(genre)"], streaming: streaming)
    }

    private var movies: [Movie] {
        [movie("m1", "Alpha", 2001), movie("m2", "Beta, The", 1999), movie("m3", "Gamma", 2010),
         movie("m4", "Delta", 2012), movie("m5", "Epsilon", 1985), movie("m6", "Zeta", 2020, "Comedy")]
    }

    private func page(_ ratings: PersonalRatings, notForMe: [String] = [], loved: [String] = []) -> ForYouPage {
        var local = TasteLocalState()
        local.notForMe = notForMe
        local.lovedMovies = loved
        let catalog = MovieCatalog(categories: [], movies: movies)
        let st = TasteInputs.state(local: local, ratings: ratings, recentSpins: [], serviceNames: [], now: Date())
        return ForYouPage.build(TasteInputs.catalog(catalog), st, ratings: ratings, nowDay: 20_000)
    }

    // MARK: For You page

    func testRewatchKeepsWatchedMoviesRatedFourStarsOrMore() {
        var r = PersonalRatings()
        r.setHalfStars(10, for: "m1")
        r.setHalfStars(8, for: "m2")
        r.setHalfStars(7, for: "m3")            // 3.5 stars: not a favorite
        r.setStatus(.wantToWatch, for: "m4")
        r.setHalfStars(9, for: "m5")             // marked Not for Me below
        let p = page(r, notForMe: ["m5"])
        XCTAssertEqual(Set(p.rewatch.map(\.movieId)), ["m1", "m2"])
        XCTAssertFalse(p.newToMe.contains { ["m1", "m2", "m3", "m5"].contains($0.movieId) }, "New to Me hides watched and Not for Me")
        XCTAssertTrue(ForYouPage.isRewatchFavorite("m2", ratings: r))
        XCTAssertFalse(ForYouPage.isRewatchFavorite("m3", ratings: r))
    }

    /// Matthew, Dec 4: onboarding picks show in Rewatch Favorites once rated 4 stars or more.
    func testOnboardingPicksRatedFourStarsOrMoreAreRewatchFavorites() {
        var r = PersonalRatings()
        r.setHalfStars(10, for: "m1")   // picked in onboarding, rated 5 stars
        r.setHalfStars(8, for: "m2")    // picked, rated 4 stars
        r.setHalfStars(7, for: "m3")    // picked, rated 3.5 stars: not a favorite
        r.setHalfStars(9, for: "m4")    // not picked, rated 4.5 stars
        let p = page(r, loved: ["m1", "m2", "m3", "m5"])
        XCTAssertEqual(Set(p.rewatch.map(\.movieId)), ["m1", "m2", "m4"])
        XCTAssertFalse(p.newToMe.contains { ["m1", "m2", "m3", "m5"].contains($0.movieId) },
                       "New to Me still never suggests onboarding picks back")
    }

    func testRewatchRequiresWatchedStatus() {
        var r = PersonalRatings()
        r.setHalfStars(10, for: "m1")
        r.setStatus(.wantToWatch, for: "m1")   // rated, then put back on the watchlist
        XCTAssertFalse(ForYouPage.isRewatchFavorite("m1", ratings: r))
        XCTAssertTrue(page(r).rewatch.isEmpty)
    }

    func testEmptyProfileHasNoRewatchAndNewToMeIsCapped() {
        let p = page(PersonalRatings())
        XCTAssertTrue(p.rewatch.isEmpty)
        XCTAssertLessThanOrEqual(p.newToMe.count, ForYouPage.pageLimit)
        XCTAssertEqual(ForYouPage.pageLimit, 40)
    }

    func testPageDoesNotTurnOnTheSavedRewatchSetting() {
        XCTAssertFalse(TasteLocalState().rewatch, "the page uses an override; the shared default stays off")
    }

    func testWhereLinePrefersYourServicesThenFree() {
        let s = StreamingInfo(stream: [.init(id: 8, name: "Netflix"), .init(id: 15, name: "Hulu")],
                              free: [.init(id: 191, name: "Kanopy")])
        let m = movie("x", "X", 2000, streaming: s)
        XCTAssertEqual(ForYouPage.whereLine(m, services: ["Hulu"]), "Streaming on Hulu")
        XCTAssertEqual(ForYouPage.whereLine(m, services: ["Kanopy"]), "Free on Kanopy")
        XCTAssertEqual(ForYouPage.whereLine(m, services: []), "Free on Kanopy")
        let streamOnly = movie("y", "Y", 2000, streaming: StreamingInfo(stream: [.init(id: 8, name: "Netflix")]))
        XCTAssertEqual(ForYouPage.whereLine(streamOnly, services: []), "Streaming on Netflix")
        XCTAssertNil(ForYouPage.whereLine(movie("z", "Z", 2000), services: ["Hulu"]))
        XCTAssertNil(ForYouPage.whereLine(movie("r", "R", 2000, streaming: StreamingInfo(rent: [.init(id: 2, name: "Apple TV")])), services: []),
                     "no prices: rent and buy never show")
    }

    // MARK: If You Like This

    func testRelatedShowsOneToSixItems() {
        XCTAssertEqual(IfYouLikeThis.visible([]), [])
        XCTAssertEqual(IfYouLikeThis.visible(["a"]), ["a"], "one match still shows (Android parity)")
        XCTAssertEqual(IfYouLikeThis.visible(["a", nil, "b"]), ["a", "b"], "off-catalog items can't open a page")
        let eight = (1...8).map { "m\($0)" as String? }
        XCTAssertEqual(IfYouLikeThis.visible(eight).count, 6)
        XCTAssertEqual(IfYouLikeThis.visible(Array(eight.prefix(6))).count, 6)
        XCTAssertEqual(IfYouLikeThis.subtitle, "Similar genre, era and themes")
        XCTAssertEqual(IfYouLikeThis.title, "If You Like This")
    }

    func testRelatedShowsBelowTheBecauseYouLikedMinimum() {
        let small = MovieCatalog(categories: [], movies: [movie("a", "A", 1980), movie("b", "B", 1981)])
        let st = TasteInputs.state(local: TasteLocalState(), ratings: PersonalRatings(), recentSpins: [], serviceNames: [], now: Date())
        let tc = TasteInputs.catalog(small)
        let ids = IfYouLikeThis.movieIds(tc, st, movieId: "a", nowDay: 20_000)
        XCTAssertEqual(ids, ["b"])
        XCTAssertFalse(TasteModel.related(tc, st, movieId: "a", nowDay: 20_000).showRow, "the 3-item rule is only for Because You Liked")
        XCTAssertEqual(IfYouLikeThis.movieIds(tc, st, movieId: "missing", nowDay: 20_000), [])
    }

    // MARK: If You Like This, off-catalog films (1.3)

    private var offCatalogFixture: MovieCatalog {
        var a = movie("a", "Anchor", 2001)
        a.related = [MovieRelatedRef(tmdbId: 111), MovieRelatedRef(tmdbId: 222), MovieRelatedRef(tmdbId: 999)]
        return MovieCatalog(
            categories: [],
            movies: [a, movie("b", "Bee", 2004), movie("c", "Sea", 1995), movie("e", "Eee", 1985, "Comedy")],
            offCatalog: [
                "tmdb:111": OffCatalogMovie(tmdbId: 111, title: "Midsommar", year: 2005, genre: "Horror", posterPath: "/mid.jpg"),
                "tmdb:222": OffCatalogMovie(tmdbId: 222, title: "Old Laughs", year: 1985, genre: "Comedy"),
            ])
    }

    private func offCatalogItems() -> [IfYouLikeThis.Item] {
        var local = TasteLocalState()
        local.personalize = false   // plain relatedness, no taste term
        let st = TasteInputs.state(local: local, ratings: PersonalRatings(), recentSpins: [], serviceNames: [], now: Date())
        return IfYouLikeThis.items(TasteInputs.catalog(offCatalogFixture), st, movieId: "a", nowDay: 20_000)
    }

    /// Matthew, Dec 10: "yes, mix by relatedness". One score sorts catalog and off-catalog together
    /// (scores: Midsommar 1.3165, b 1.0, c 0.6667, Old Laughs 0.5); a ref with no `offCatalog` entry is skipped.
    func testOffCatalogFilmsMixWithCatalogFilmsByRelatedness() {
        let items = offCatalogItems()
        XCTAssertEqual(items.count, 4)
        guard items.count == 4 else { return }
        XCTAssertEqual(items[0], .offCatalog(offCatalogFixture.offCatalog["tmdb:111"]!))
        XCTAssertEqual(items[1], .catalog("b"))
        XCTAssertEqual(items[2], .catalog("c"))
        XCTAssertEqual(items[3], .offCatalog(offCatalogFixture.offCatalog["tmdb:222"]!))
    }

    func testOffCatalogRowIsCappedAtSix() {
        var many = offCatalogFixture
        for i in 300..<310 { many.offCatalog["tmdb:\(i)"] = OffCatalogMovie(tmdbId: i, title: "F\(i)", year: 2002, genre: "Horror") }
        many.movies[0].related = (300..<310).map { MovieRelatedRef(tmdbId: $0) }
        var local = TasteLocalState(); local.personalize = false
        let st = TasteInputs.state(local: local, ratings: PersonalRatings(), recentSpins: [], serviceNames: [], now: Date())
        XCTAssertEqual(IfYouLikeThis.items(TasteInputs.catalog(many), st, movieId: "a", nowDay: 20_000).count, 6)
    }

    func testCatalogWithoutOffCatalogDataIsUnchanged() {
        let plain = MovieCatalog(categories: [], movies: movies)
        let st = TasteInputs.state(local: TasteLocalState(), ratings: PersonalRatings(), recentSpins: [], serviceNames: [], now: Date())
        let tc = TasteInputs.catalog(plain)
        XCTAssertEqual(IfYouLikeThis.items(tc, st, movieId: "m1", nowDay: 20_000),
                       IfYouLikeThis.movieIds(tc, st, movieId: "m1", nowDay: 20_000).map { .catalog($0) })
    }

    func testOffCatalogMapDecodesTolerantly() throws {
        let json = """
        {"categories": [], "movies": [], "offCatalog": {
          "_note": "ignored",
          "tmdb:530385": {"tmdbId": 530385, "title": "Midsommar", "year": 2019, "genre": "Horror", "posterPath": "/abc.jpg"},
          "tmdb:1": {"tmdbId": 1, "title": "No Genre", "year": 2000},
          "tmdb:2": {"tmdbId": 3, "title": "Key Mismatch", "year": 2000, "genre": "Drama"},
          "tmdb:310131": {"tmdbId": 310131, "title": "The Witch", "year": 2015, "genre": "Horror"}}}
        """
        let c = try MovieCatalog.decode(from: Data(json.utf8))
        XCTAssertEqual(Set(c.offCatalog.keys), ["tmdb:530385", "tmdb:310131"])
        XCTAssertEqual(c.offCatalog["tmdb:310131"]?.posterPath, nil)
        let none = try MovieCatalog.decode(from: Data(#"{"categories": [], "movies": []}"#.utf8))
        XCTAssertTrue(none.offCatalog.isEmpty)
        // the model sees the same entries, with posterPath carried for the UI only
        XCTAssertEqual(TasteInputs.catalog(c).offCatalog["tmdb:530385"]?.posterPath, "/abc.jpg")
    }

    /// "Title (Year)" prefill and the email subject (to theMrtPodcast@gmail.com).
    func testSuggestItPrefillAndEmailSubject() {
        let film = OffCatalogMovie(tmdbId: 530385, title: "Midsommar", year: 2019, genre: "Horror")
        XCTAssertEqual(film.suggestionTitle, "Midsommar (2019)")
        XCTAssertEqual(film.suggestionSubject, "Movie suggestion: Midsommar (2019)")
        XCTAssertEqual(MovieSuggestion(title: film.suggestionTitle).subject, "Movie suggestion: Midsommar (2019)")
        XCTAssertTrue(MovieSuggestion(title: film.suggestionTitle).body.contains("Movie: Midsommar (2019)"))
        XCTAssertEqual(MovieSuggestion.address, "theMrtPodcast@gmail.com")
    }

    /// "real posters when available, otherwise the fallback tile".
    func testPosterIsRealWhenAvailableElseFallback() {
        func film(_ path: String?) -> OffCatalogMovie { OffCatalogMovie(tmdbId: 1, title: "T", year: 2000, genre: "Drama", posterPath: path) }
        XCTAssertEqual(film("/abc.jpg").poster, .remote(URL(string: "https://image.tmdb.org/t/p/w342/abc.jpg")!))
        XCTAssertEqual(film("abc.jpg").poster, .remote(URL(string: "https://image.tmdb.org/t/p/w342/abc.jpg")!))
        XCTAssertEqual(film(nil).poster, .fallback)
        XCTAssertEqual(film("").poster, .fallback)
    }

    func testOffCatalogCopyStrings() {
        XCTAssertEqual(OffCatalogMovie.notOnShowYet, "Not on the show yet")
        XCTAssertEqual(OffCatalogMovie.suggestIt, "Suggest it")
        XCTAssertEqual(OffCatalogMovie.cardLine, "The hosts haven’t covered this one on the show yet. Want to suggest it?")
    }

    // MARK: Letterboxd CSV

    func testCSVHandlesQuotesNewlinesCRLFAndBOM() {
        let text = "\u{FEFF}Name,Year\r\n\"Say \"\"Hi\"\"\",2001\r\n\"Two\nLines, Here\",1999\r\n\r\n,\n"
        XCTAssertEqual(LetterboxdCSV.parse(text), [["Name", "Year"], ["Say \"Hi\"", "2001"], ["Two\nLines, Here", "1999"]])
        XCTAssertEqual(LetterboxdCSV.parse("a,b"), [["a", "b"]], "last row without a newline")
    }

    func testRowsByHeaderName() {
        let ratings = "Rating,Year,Name,Date\n4.5,2001,Alpha,x\n,1999,No Rating,x\nabc,1999,Bad,x\n3,2010,Gamma,x\n"
        XCTAssertEqual(LetterboxdCSV.rows(ratings, kind: .ratings),
                       [LetterboxdRow(Name: "Alpha", Year: "2001", Rating: "4.5"), LetterboxdRow(Name: "Gamma", Year: "2010", Rating: "3")])
        XCTAssertEqual(LetterboxdCSV.rows("Date,Name\nx,Alpha\n", kind: .watched), [], "no Year column: nothing")
        XCTAssertEqual(LetterboxdCSV.rows("Name,Year\nAlpha,2001\n", kind: .ratings), [], "ratings need a Rating column")
        XCTAssertEqual(LetterboxdCSV.rows("Name,Year\nAlpha,2001\n , 2000\n", kind: .watchlist), [LetterboxdRow(Name: "Alpha", Year: "2001")])
    }

    func testKindByFileName() {
        XCTAssertEqual(LetterboxdCSV.kind(ofFileName: "Ratings.CSV"), .ratings)
        XCTAssertEqual(LetterboxdCSV.kind(ofFileName: "/tmp/x/watchlist.csv"), .watchlist)
        XCTAssertNil(LetterboxdCSV.kind(ofFileName: "diary.csv"))
    }

    /// Made with Python zipfile: deflated ratings.csv, stored watched.csv,
    /// a nested likes/ratings.csv and a diary.csv that must be ignored.
    private let exportZip = "UEsDBBQAAAAIAAAAIQD3eCP4WwAAACwBAAALAAAAcmF0aW5ncy5jc3ZzSSxJ1fFLzE3ViUxNLNLxSS0pSS1Kyq9IUQgN8tQJSizJzEvn5TIyMDLTNTAEIh3HnIKMRB0jAyCzVMdEzxRFUskptSRRRyEkI1VJx9DS0hKoxJiXy2WY2AEAUEsDBBQAAAAAABZNhF18gMPsLQAAAC0AAAALAAAAd2F0Y2hlZC5jc3ZEYXRlLE5hbWUsWWVhcixMZXR0ZXJib3hkIFVSSQp4LEdhbW1hLDIwMTAsdQpQSwMEFAAAAAAAFk2EXXRYcN03AAAANwAAABEAAABsaWtlcy9yYXRpbmdzLmNzdkRhdGUsTmFtZSxZZWFyLExldHRlcmJveGQgVVJJLFJhdGluZwp4LE5lc3RlZCwyMDAwLHUsNQpQSwMEFAAAAAAAFk2EXe87MGIKAAAACgAAAAkAAABkaWFyeS5jc3ZEYXRlLE5hbWUKUEsBAhQDFAAAAAgAAAAhAPd4I/hbAAAALAEAAAsAAAAAAAAAAAAAAIABAAAAAHJhdGluZ3MuY3N2UEsBAhQDFAAAAAAAFk2EXXyAw+wtAAAALQAAAAsAAAAAAAAAAAAAAIABhAAAAHdhdGNoZWQuY3N2UEsBAhQDFAAAAAAAFk2EXXRYcN03AAAANwAAABEAAAAAAAAAAAAAAIAB2gAAAGxpa2VzL3JhdGluZ3MuY3N2UEsBAhQDFAAAAAAAFk2EXe87MGIKAAAACgAAAAkAAAAAAAAAAAAAAIABQAEAAGRpYXJ5LmNzdlBLBQYAAAAABAAEAOgAAABxAQAAAAA="

    func testZipReadsOnlyTopLevelLetterboxdFiles() throws {
        let data = try XCTUnwrap(Data(base64Encoded: exportZip))
        XCTAssertTrue(LetterboxdCSV.isZip(data))
        let texts = LetterboxdCSV.readZip(data)
        XCTAssertEqual(Set(texts.keys), [.ratings, .watched])
        let files = LetterboxdCSV.files(texts)
        XCTAssertEqual(files.ratings?.count, 6)
        XCTAssertEqual(files.ratings?.first, LetterboxdRow(Name: "Alpha", Year: "2001", Rating: "4.5"))
        XCTAssertFalse(files.ratings?.contains { $0.Name == "Nested" } ?? true)
        XCTAssertEqual(files.watched, [LetterboxdRow(Name: "Gamma", Year: "2010")])
        XCTAssertEqual(LetterboxdCSV.readZip(Data("not a zip".utf8)), [:])
    }

    func testPickedFilesMixZipAndLooseCSVs() throws {
        let data = try XCTUnwrap(Data(base64Encoded: exportZip))
        let loose = Data("Date,Name,Year,Letterboxd URI\nx,Delta,2012,u\n".utf8)
        let texts = LetterboxdCSV.texts(fromFiles: [("letterboxd-export.zip", data), ("watchlist.csv", loose),
                                                    ("diary.csv", Data("Date,Name\n".utf8))])
        XCTAssertEqual(Set(texts.keys), [.ratings, .watched, .watchlist])
        XCTAssertTrue(LetterboxdCSV.texts(fromFiles: [("notes.txt", Data("hello".utf8))]).isEmpty)
    }

    // MARK: Import and report

    private func runImport(_ ratings: inout PersonalRatings, notForMe: [String] = [], files: LetterboxdFiles) -> LetterboxdImportResult {
        var local = TasteLocalState()
        local.notForMe = notForMe
        let st = TasteInputs.state(local: local, ratings: ratings, recentSpins: [], serviceNames: [], now: Date())
        let result = TasteModel.letterboxdImport(TasteInputs.catalog(MovieCatalog(categories: [], movies: movies)), st, files: files)
        ratings.applyLetterboxd(result)
        return result
    }

    func testImportFillsGapsOnceAndNeverOverwrites() {
        var r = PersonalRatings()
        r.setHalfStars(4, for: "m2")    // already rated 2 stars: kept
        let files = LetterboxdFiles(
            ratings: [LetterboxdRow(Name: "Alpha", Year: "2001", Rating: "4.5"), LetterboxdRow(Name: "Beta, The", Year: "1999", Rating: "5"),
                      LetterboxdRow(Name: "Epsilon", Year: "1985", Rating: "5"), LetterboxdRow(Name: "Nowhere", Year: "1990", Rating: "3")],
            watched: [LetterboxdRow(Name: "Gamma", Year: "2011")],
            watchlist: [LetterboxdRow(Name: "Delta", Year: "2012"), LetterboxdRow(Name: "Alpha", Year: "2001")])
        let first = runImport(&r, notForMe: ["m5"], files: files)
        XCTAssertEqual(r.halfStars(for: "m1"), 9)
        XCTAssertEqual(r.status(for: "m1"), .watched, "a rating implies watched; the watchlist row doesn't override it")
        XCTAssertEqual(r.halfStars(for: "m2"), 4, "existing rating wins")
        XCTAssertEqual(r.status(for: "m3"), .watched, "year off by one matches when unique")
        XCTAssertEqual(r.status(for: "m4"), .wantToWatch)
        XCTAssertNil(r.entry(for: "m5"), "Not for Me is left alone")
        let report = LetterboxdReport(first)
        XCTAssertEqual(report.summary, "Added 1 rating, 2 watched movies, 1 watchlist pick.")
        XCTAssertEqual(report.skippedLine, "1 movie you marked Not for Me was left alone.")
        XCTAssertEqual(report.notOnShow, ["Nowhere (1990)"])
        XCTAssertEqual(report.notOnShowHeader, "Not on the show yet (1)")

        let before = r
        let second = runImport(&r, notForMe: ["m5"], files: files)
        XCTAssertEqual(r, before, "re-running adds nothing")
        XCTAssertEqual(LetterboxdReport(second).summary, LetterboxdReport.addedNothing)
        XCTAssertEqual(r.letterboxdChanges(second).count, 0)
    }

    func testReportStrings() {
        func report(_ r: Int, _ w: Int, _ l: Int, skipped: Int = 0, unmatched: [String] = []) -> LetterboxdReport {
            LetterboxdReport(noFiles: false, ratings: r, watched: w, watchlist: l, skippedNotForMe: skipped, notOnShow: unmatched)
        }
        XCTAssertEqual(report(2, 0, 3).summary, "Added 2 ratings, 3 watchlist picks.")
        XCTAssertEqual(report(0, 1, 0).summary, "Added 1 watched movie.")
        XCTAssertEqual(report(0, 0, 0).summary, "Everything from Letterboxd that’s on the show is already in the app.")
        XCTAssertNil(report(1, 0, 0).skippedLine)
        XCTAssertEqual(report(1, 0, 0, skipped: 3).skippedLine, "3 movies you marked Not for Me were left alone.")
        let many = (1...60).map { "Film \($0) (2000)" }
        let list = report(0, 0, 0, unmatched: many).notOnShowList
        XCTAssertEqual(list.components(separatedBy: "\n").count, 51)
        XCTAssertTrue(list.hasSuffix("\n…"))
        XCTAssertFalse(report(0, 0, 0, unmatched: Array(many.prefix(50))).notOnShowList.contains("…"))
        XCTAssertNil(report(0, 0, 0).notOnShowHeader)
        XCTAssertTrue(LetterboxdReport.empty.noFiles)
        XCTAssertEqual(LetterboxdReport.empty.summary, LetterboxdReport.noFilesMessage)
        XCTAssertEqual(LetterboxdReport.noFilesTitle, "Nothing to Import")
        XCTAssertEqual(LetterboxdReport.footnote(device: "iPhone"), "Read on your iPhone. Nothing is sent, and nothing you already had was changed.")
    }

    func testDuplicateUnmatchedAndSkippedAreCountedOnce() {
        var r = PersonalRatings()
        let row = LetterboxdRow(Name: "Nowhere", Year: "1990", Rating: "3")
        let eps = LetterboxdRow(Name: "Epsilon", Year: "1985", Rating: "4")
        let result = runImport(&r, notForMe: ["m5"], files: LetterboxdFiles(ratings: [row, eps], watched: [row, eps]))
        let report = LetterboxdReport(result)
        XCTAssertEqual(report.notOnShow, ["Nowhere (1990)"])
        XCTAssertEqual(report.skippedNotForMe, 1)
    }

    // MARK: Navigation

    func testForYouRouteSurvivesSizeClassChanges() {
        XCTAssertEqual(MoviesNavigation.regular(fromCompactPath: [.forYou, .movie("m1")]).selectedMovieID, "m1")
        XCTAssertNil(MoviesNavigation.regular(fromCompactPath: [.forYou]).selectedMovieID)
        XCTAssertNil(MoviesRoute.forYou.movieID)
    }
}
