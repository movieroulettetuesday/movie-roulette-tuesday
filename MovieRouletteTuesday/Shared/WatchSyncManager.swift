import Foundation
import MRTCore
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

/// Swift 6 strict-concurrency-safe WatchConnectivity bridge on iOS.
/// Syncs spin history and personal ratings/watchlist bidirectionally with the
/// paired Apple Watch, and is a no-op when `WCSession.isSupported()` is false
/// (e.g., iPad or unit test processes).
@MainActor
final class WatchSyncManager {
    static let shared = WatchSyncManager()

    private weak var history: SpinHistoryStore?
    private weak var personal: PersonalRatingsStore?
    private var isStarted = false

    #if canImport(WatchConnectivity)
    private var sessionDelegate: SessionDelegate?
    #endif

    private init() {}

    static var isRunningTests: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        return false
        #endif
    }

    func start(history: SpinHistoryStore, personal: PersonalRatingsStore) {
        self.history = history
        self.personal = personal

        history.onLocalChange = { [weak self] in
            self?.pushCurrentState(preferUserInfo: true)
        }
        personal.onLocalChange = { [weak self] in
            self?.pushCurrentState(preferUserInfo: true)
        }

        guard !isStarted else { return }
        isStarted = true

        #if canImport(WatchConnectivity)
        guard !Self.isRunningTests, WCSession.isSupported() else { return }
        let delegate = SessionDelegate(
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

    func syncOnForeground() {
        #if canImport(WatchConnectivity)
        guard !Self.isRunningTests, WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.activationState == .activated {
            if let data = session.receivedApplicationContext[WatchSyncPayload.messageKey] as? Data {
                handleIncomingData(data)
            }
            pushCurrentState(preferUserInfo: false)
        }
        #endif
    }

    func currentPayload() -> WatchSyncPayload {
        WatchSyncPayload(
            sentAt: Date(),
            spinResults: history?.results ?? [],
            personalEntries: personal?.ratings.entries ?? [:],
            clearedPersonalMovieIds: personal?.clearedTimestamps ?? [:]
        )
    }

    @discardableResult
    func applyIncomingPayload(_ payload: WatchSyncPayload) -> Bool {
        let spinsChanged = history?.mergeRemoteSpins(payload.spinResults) ?? false
        let personalChanged = personal?.mergeRemoteEntries(
            payload.personalEntries,
            tombstones: payload.clearedPersonalMovieIds
        ) ?? false
        return spinsChanged || personalChanged
    }

    func pushCurrentState(preferUserInfo: Bool = false) {
        #if canImport(WatchConnectivity)
        guard !Self.isRunningTests, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else { return }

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
}

#if canImport(WatchConnectivity)
private final class SessionDelegate: NSObject, WCSessionDelegate, Sendable {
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

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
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
