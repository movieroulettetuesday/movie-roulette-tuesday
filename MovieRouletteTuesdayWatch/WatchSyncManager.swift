import Foundation
import MRTCore
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Swift 6 strict-concurrency-safe WatchConnectivity bridge on watchOS.
/// Syncs spin history and personal ratings/watchlist bidirectionally with iPhone
/// and reloads watchOS complication timelines when updated data arrives.
@MainActor
final class WatchSyncManager {
    static let shared = WatchSyncManager()

    private weak var catalogStore: WatchCatalogStore?
    private weak var personalStore: WatchPersonalRatingsStore?
    private var isStarted = false

    #if canImport(WatchConnectivity)
    private var sessionDelegate: WatchSessionDelegate?
    #endif

    private init() {}

    static var isRunningTests: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        return false
        #endif
    }

    func start(catalogStore: WatchCatalogStore, personalStore: WatchPersonalRatingsStore) {
        self.catalogStore = catalogStore
        self.personalStore = personalStore

        catalogStore.onLocalChange = { [weak self] in
            self?.pushCurrentState(preferUserInfo: true)
        }
        personalStore.onLocalChange = { [weak self] in
            self?.pushCurrentState(preferUserInfo: true)
        }

        guard !isStarted else { return }
        isStarted = true

        #if canImport(WatchConnectivity)
        guard !Self.isRunningTests, WCSession.isSupported() else { return }
        let delegate = WatchSessionDelegate(
            onIncomingData: { data in
                Task { @MainActor in
                    WatchSyncManager.shared.handleIncomingData(data)
                }
            },
            onActivated: {
                Task { @MainActor in
                    WatchSyncManager.shared.handleSessionActivated()
                }
            }
        )
        self.sessionDelegate = delegate
        let session = WCSession.default
        session.delegate = delegate
        session.activate()
        #endif
    }

    func currentPayload() -> WatchSyncPayload {
        WatchSyncPayload(
            sentAt: Date(),
            spinResults: catalogStore?.allSpins ?? [],
            personalEntries: personalStore?.ratings.entries ?? [:],
            clearedPersonalMovieIds: personalStore?.clearedTimestamps ?? [:]
        )
    }

    @discardableResult
    func applyIncomingPayload(_ payload: WatchSyncPayload) -> Bool {
        let spinsChanged = catalogStore?.mergeRemoteSpins(payload.spinResults) ?? false
        let personalChanged = personalStore?.mergeRemoteEntries(
            payload.personalEntries,
            tombstones: payload.clearedPersonalMovieIds
        ) ?? false
        let changed = spinsChanged || personalChanged
        if changed {
            reloadComplications()
        }
        return changed
    }

    func pushCurrentState(preferUserInfo: Bool = false) {
        #if canImport(WatchConnectivity)
        guard !Self.isRunningTests, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        let payload = currentPayload()
        guard let dict = try? payload.encodedDictionary() else { return }

        try? session.updateApplicationContext(dict)
        if preferUserInfo {
            session.transferUserInfo(dict)
        }
        if session.isReachable {
            session.sendMessage(dict, replyHandler: nil, errorHandler: nil)
        }
        #endif
    }

    private func handleSessionActivated() {
        #if canImport(WatchConnectivity)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if let data = session.receivedApplicationContext[WatchSyncPayload.messageKey] as? Data {
            handleIncomingData(data)
        }
        pushCurrentState(preferUserInfo: false)
        #endif
    }

    private func handleIncomingData(_ data: Data) {
        guard let payload = try? WatchSyncPayload.decode(from: data) else { return }
        _ = applyIncomingPayload(payload)
    }

    private func reloadComplications() {
        #if canImport(WidgetKit)
        guard !Self.isRunningTests else { return }
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}

#if canImport(WatchConnectivity)
private final class WatchSessionDelegate: NSObject, WCSessionDelegate, Sendable {
    private let onIncomingData: @Sendable (Data) -> Void
    private let onActivated: @Sendable () -> Void

    init(
        onIncomingData: @escaping @Sendable (Data) -> Void,
        onActivated: @escaping @Sendable () -> Void
    ) {
        self.onIncomingData = onIncomingData
        self.onActivated = onActivated
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        if activationState == .activated {
            onActivated()
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[WatchSyncPayload.messageKey] as? Data else { return }
        onIncomingData(data)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[WatchSyncPayload.messageKey] as? Data else { return }
        onIncomingData(data)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message[WatchSyncPayload.messageKey] as? Data else { return }
        onIncomingData(data)
    }

    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        if let data = message[WatchSyncPayload.messageKey] as? Data {
            onIncomingData(data)
        }
        replyHandler([:])
    }
}
#endif
