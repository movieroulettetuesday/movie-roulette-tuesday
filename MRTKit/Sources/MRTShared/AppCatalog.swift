import Foundation
import MRTCore

/// App wiring for the movie list: show the cached remote copy (or the bundled
/// `movies.json`) at once, then refresh from GitHub in the background.
public enum AppCatalog {
    /// CFBundleVersion; a cache written by another build is ignored.
    public static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// DEBUG automation (unit-test host, or any `-MRT…` launch argument used by the
    /// smoke/screenshot UI tests) stays on the bundled list: deterministic and offline.
    public static var bundledOnly: Bool {
        #if DEBUG
        let info = ProcessInfo.processInfo
        return info.environment["XCTestConfigurationFilePath"] != nil
            || info.arguments.contains { $0.hasPrefix("-MRT") }
        #else
        return false
        #endif
    }

    public static func cache() -> CatalogCache? {
        bundledOnly ? nil : CatalogCache.standard(build: build)
    }

    /// Cached remote copy, else bundled. Never touches the network.
    public static func localSource() -> any MovieCatalogSource {
        let base = LocalCatalog.source(cache: cache(), bundled: BundleCatalogSource(resourceName: "movies"))
        #if DEBUG
        // `-MRTOffCatalogFixture`: UI tests and screenshots, since the bundled movies.json has no offCatalog yet.
        if ProcessInfo.processInfo.arguments.contains("-MRTOffCatalogFixture") { return OffCatalogFixtureSource(base: base) }
        #endif
        return base
    }

    /// nil in bundled-only mode (no network refresh).
    public static func refresher() -> CatalogRefresher? {
        bundledOnly ? nil : CatalogRefresher(cache: cache())
    }

    public static func dinnersCache() -> RemoteResourceCache? {
        bundledOnly ? nil : RemoteResourceCache.standard(fileName: RemoteResourceCache.dinnersFileName, build: build)
    }

    public static func dinnersRefresher() -> RemoteResourceRefresher<DinnerCatalog>? {
        bundledOnly ? nil : .dinners(cache: dinnersCache())
    }

    public static func enrichmentCache() -> RemoteResourceCache? {
        bundledOnly ? nil : RemoteResourceCache.standard(fileName: RemoteResourceCache.enrichmentFileName, build: build)
    }

    public static func enrichmentRefresher() -> RemoteResourceRefresher<EnrichmentCatalog>? {
        bundledOnly ? nil : .enrichment(cache: enrichmentCache())
    }

    public static func pollsCache() -> RemoteResourceCache? {
        bundledOnly ? nil : RemoteResourceCache.standard(fileName: RemoteResourceCache.pollsFileName, build: build)
    }

    public static func pollsRefresher() -> RemoteResourceRefresher<PollOverrides>? {
        bundledOnly ? nil : .polls(cache: pollsCache())
    }
}

#if DEBUG
/// DEBUG only: adds three off-catalog films to Hereditary's related list.
struct OffCatalogFixtureSource: MovieCatalogSource {
    let base: any MovieCatalogSource
    func loadCatalog() async throws -> MovieCatalog {
        var c = try await base.loadCatalog()
        c.offCatalog = [
            "tmdb:530385": OffCatalogMovie(tmdbId: 530385, title: "Midsommar", year: 2019, genre: "Horror"),
            "tmdb:310131": OffCatalogMovie(tmdbId: 310131, title: "The Witch", year: 2015, genre: "Horror"),
            "tmdb:419430": OffCatalogMovie(tmdbId: 419430, title: "Get Out", year: 2017, genre: "Horror"),
        ]
        if let i = c.movies.firstIndex(where: { $0.id == "hereditary-2018" }) {
            var refs = c.movies[i].related ?? []
            refs += [530385, 310131, 419430].map { MovieRelatedRef(tmdbId: $0) }
            c.movies[i].related = refs
        }
        return c
    }
}
#endif
