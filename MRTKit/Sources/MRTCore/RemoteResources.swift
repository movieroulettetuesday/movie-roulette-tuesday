import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Live resource URLs

extension RemoteCatalog {
    public static let dinnersURL = URL(string:
        "https://raw.githubusercontent.com/movieroulettetuesday/movie-roulette-tuesday/main/MovieRouletteTuesday/Resources/dinners.json")!
    public static let enrichmentURL = URL(string:
        "https://raw.githubusercontent.com/movieroulettetuesday/movie-roulette-tuesday/main/MovieRouletteTuesday/Resources/enrichment.json")!
    public static let pollsURL = URL(string:
        "https://raw.githubusercontent.com/movieroulettetuesday/movie-roulette-tuesday/main/MovieRouletteTuesday/Resources/polls.json")!
}

// MARK: - Validation

public enum RemoteResourceValidationError: Error, Equatable, LocalizedError {
    case unsupportedSchema(resource: String, version: Int)
    case empty(resource: String)
    case invalid(resource: String, detail: String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchema(let resource, let v):
            return "\(resource) uses an unsupported format (schema \(v))."
        case .empty(let resource):
            return "\(resource) is empty."
        case .invalid(let resource, let detail):
            return "\(resource) has invalid data: \(detail)"
        }
    }
}

/// Validates `dinners.json` before it can replace the cached or bundled dinner list.
public enum DinnersValidator {
    @discardableResult
    public static func validate(_ catalog: DinnerCatalog) throws -> DinnerCatalog {
        guard !catalog.records.isEmpty else {
            throw RemoteResourceValidationError.empty(resource: "dinners.json")
        }
        for record in catalog.records {
            guard record.season > 0, record.episode > 0 else {
                throw RemoteResourceValidationError.invalid(
                    resource: "dinners.json",
                    detail: "invalid season/episode on \(record.episodeID)"
                )
            }
        }
        return catalog
    }

    public static func decodeValidated(_ data: Data) throws -> DinnerCatalog {
        try validate(DinnerCatalog.decode(data))
    }
}

/// Validates `enrichment.json` before it can replace the cached or bundled enrichment data.
public enum EnrichmentValidator {
    public static let supportedSchemaVersions = 1...1

    @discardableResult
    public static func validate(_ catalog: EnrichmentCatalog) throws -> EnrichmentCatalog {
        guard supportedSchemaVersions.contains(catalog.schemaVersion) else {
            throw RemoteResourceValidationError.unsupportedSchema(
                resource: "enrichment.json",
                version: catalog.schemaVersion
            )
        }
        guard !catalog.enrichment.isEmpty else {
            throw RemoteResourceValidationError.empty(resource: "enrichment.json")
        }
        return catalog
    }

    public static func decodeValidated(_ data: Data) throws -> EnrichmentCatalog {
        try validate(JSONDecoder().decode(EnrichmentCatalog.self, from: data))
    }
}

/// Validates `polls.json` before it can replace the cached or bundled poll overrides.
/// An empty `polls` array is valid (every episode falls back to its deterministic default poll).
public enum PollOverridesValidator {
    public static func decodeValidated(_ data: Data) throws -> PollOverrides {
        try PollOverrides.decode(data)
    }
}

// MARK: - On-device cache

/// Stores the last good remote JSON for an auxiliary catalog resource
/// (`dinners.json`, `enrichment.json`, `polls.json`), plus a `.meta` sidecar
/// recording which app build wrote it. Same build-invalidation rules as `CatalogCache`.
public struct RemoteResourceCache: Sendable {
    public static let dinnersFileName = "dinners-remote-cache.json"
    public static let enrichmentFileName = "enrichment-remote-cache.json"
    public static let pollsFileName = "polls-remote-cache.json"

    public let fileURL: URL
    public let build: String

    struct Meta: Codable, Equatable {
        var build: String
        var fetchedAt: Date
    }

    public init(fileURL: URL, build: String) {
        self.fileURL = fileURL
        self.build = build
    }

    var metaURL: URL { fileURL.appendingPathExtension("meta") }

    /// App Group container when available, else the app's Application Support directory.
    /// nil off Apple platforms.
    public static func standard(fileName: String, build: String) -> RemoteResourceCache? {
        #if canImport(Darwin)
        let fm = FileManager.default
        if let group = fm.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier) {
            return RemoteResourceCache(fileURL: group.appendingPathComponent(fileName), build: build)
        }
        guard let support = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                        appropriateFor: nil, create: true) else { return nil }
        return RemoteResourceCache(fileURL: support.appendingPathComponent(fileName), build: build)
        #else
        return nil
        #endif
    }

    /// Cached bytes, or nil when missing or written by another build.
    public func loadData() -> Data? {
        guard let metaData = try? Data(contentsOf: metaURL),
              let meta = try? JSONDecoder().decode(Meta.self, from: metaData),
              meta.build == build else { return nil }
        return try? Data(contentsOf: fileURL)
    }

    /// When the cached copy was fetched (nil when there's no usable cache).
    public var fetchedAt: Date? {
        guard let metaData = try? Data(contentsOf: metaURL),
              let meta = try? JSONDecoder().decode(Meta.self, from: metaData),
              meta.build == build, FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        return meta.fetchedAt
    }

    public func save(_ data: Data, fetchedAt: Date = Date()) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        try JSONEncoder().encode(Meta(build: build, fetchedAt: fetchedAt)).write(to: metaURL, options: .atomic)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
        try? FileManager.default.removeItem(at: metaURL)
    }
}

// MARK: - Local load + background refresh

public enum LocalRemoteResource {
    /// Immediate offline load: cached remote copy if valid, else bundled JSON fallback.
    public static func loadSync<Value>(
        cache: RemoteResourceCache?,
        bundle: Bundle = .main,
        resourceName: String,
        decode: (Data) throws -> Value
    ) -> Value? {
        if let data = cache?.loadData(), let cached = try? decode(data) {
            return cached
        }
        guard let url = bundle.url(forResource: resourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? decode(data)
    }
}

/// Fetches a remote JSON resource, validates it, and only then replaces the cache.
/// Any failure (offline, timeout, HTTP error, bad JSON, failed validation) throws
/// and leaves the cache untouched.
public struct RemoteResourceRefresher<Value: Sendable>: Sendable {
    public let remote: RemoteCatalogSource
    public let cache: RemoteResourceCache?
    private let decode: @Sendable (Data) throws -> Value

    public init(
        remote: RemoteCatalogSource,
        cache: RemoteResourceCache?,
        decode: @escaping @Sendable (Data) throws -> Value
    ) {
        self.remote = remote
        self.cache = cache
        self.decode = decode
    }

    public func refresh(now: Date = Date()) async throws -> Value {
        let data = try await remote.fetchData()
        let value = try decode(data)
        try? cache?.save(data, fetchedAt: now)
        return value
    }
}

extension RemoteResourceRefresher where Value == DinnerCatalog {
    public static func dinners(
        remote: RemoteCatalogSource = RemoteCatalogSource(url: RemoteCatalog.dinnersURL),
        cache: RemoteResourceCache?
    ) -> RemoteResourceRefresher<DinnerCatalog> {
        RemoteResourceRefresher(remote: remote, cache: cache, decode: DinnersValidator.decodeValidated)
    }
}

extension RemoteResourceRefresher where Value == EnrichmentCatalog {
    public static func enrichment(
        remote: RemoteCatalogSource = RemoteCatalogSource(url: RemoteCatalog.enrichmentURL),
        cache: RemoteResourceCache?
    ) -> RemoteResourceRefresher<EnrichmentCatalog> {
        RemoteResourceRefresher(remote: remote, cache: cache, decode: EnrichmentValidator.decodeValidated)
    }
}

extension RemoteResourceRefresher where Value == PollOverrides {
    public static func polls(
        remote: RemoteCatalogSource = RemoteCatalogSource(url: RemoteCatalog.pollsURL),
        cache: RemoteResourceCache?
    ) -> RemoteResourceRefresher<PollOverrides> {
        RemoteResourceRefresher(remote: remote, cache: cache, decode: PollOverridesValidator.decodeValidated)
    }
}
