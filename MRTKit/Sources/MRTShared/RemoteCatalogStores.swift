import Foundation
import Observation
import MRTCore

/// Holds the live `dinners.json` catalog: initializes immediately from the cached
/// remote copy (or bundled fallback), then refreshes from GitHub in the background.
@MainActor
@Observable
public final class DinnerCatalogStore {
    public private(set) var catalog: DinnerCatalog
    private let refresher: RemoteResourceRefresher<DinnerCatalog>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var lastRefresh: ContinuousClock.Instant?
    public static let refreshMinInterval: Duration = .seconds(15)

    public init(
        cache: RemoteResourceCache? = nil,
        refresher: RemoteResourceRefresher<DinnerCatalog>? = nil,
        bundle: Bundle = .main
    ) {
        self.refresher = refresher
        self.catalog = LocalRemoteResource.loadSync(
            cache: cache,
            bundle: bundle,
            resourceName: "dinners",
            decode: DinnersValidator.decodeValidated
        ) ?? .empty
    }

    public func refresh(force: Bool = false) async {
        guard let refresher else { return }
        if let refreshTask { await refreshTask.value; return }
        let now = ContinuousClock.now
        if !force, let last = lastRefresh, now - last < Self.refreshMinInterval { return }
        lastRefresh = now
        let task = Task { [weak self] in
            guard let fresh = try? await refresher.refresh() else { return }
            guard let self, fresh != self.catalog else { return }
            self.catalog = fresh
        }
        refreshTask = task
        await task.value
        refreshTask = nil
    }
}

/// Holds the live `enrichment.json` catalog: initializes immediately from the cached
/// remote copy (or bundled fallback), then refreshes from GitHub in the background.
@MainActor
@Observable
public final class EnrichmentCatalogStore {
    public private(set) var catalog: EnrichmentCatalog
    private let refresher: RemoteResourceRefresher<EnrichmentCatalog>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var lastRefresh: ContinuousClock.Instant?
    public static let refreshMinInterval: Duration = .seconds(15)

    public init(
        cache: RemoteResourceCache? = nil,
        refresher: RemoteResourceRefresher<EnrichmentCatalog>? = nil,
        bundle: Bundle = .main
    ) {
        self.refresher = refresher
        self.catalog = LocalRemoteResource.loadSync(
            cache: cache,
            bundle: bundle,
            resourceName: "enrichment",
            decode: EnrichmentValidator.decodeValidated
        ) ?? .empty
    }

    public func refresh(force: Bool = false) async {
        guard let refresher else { return }
        if let refreshTask { await refreshTask.value; return }
        let now = ContinuousClock.now
        if !force, let last = lastRefresh, now - last < Self.refreshMinInterval { return }
        lastRefresh = now
        let task = Task { [weak self] in
            guard let fresh = try? await refresher.refresh() else { return }
            guard let self, fresh != self.catalog else { return }
            self.catalog = fresh
        }
        refreshTask = task
        await task.value
        refreshTask = nil
    }
}
