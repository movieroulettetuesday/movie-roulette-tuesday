import SwiftUI
import UIKit
import UserNotifications
import AppIntents
import MRTCore

@main
struct MovieRouletteTuesdayApp: App {
    @State private var episodes = EpisodeStore()
    @State private var audioPlayer = EpisodeAudioPlayer()
    @State private var roulette: RouletteViewModel
    @State private var personal: PersonalRatingsStore
    @State private var community: CommunityService
    /// Cold-launch opening: created once per process, so it never replays when
    /// the app returns from the background.
    @State private var splash: SplashState

    init() {
        #if DEBUG
        UITestRatingSeed.applyIfRequested()
        #endif
        let personalStore = PersonalRatingsStore.shared
        _personal = State(initialValue: personalStore)
        let history = SpinHistoryStore.shared
        WatchSyncManager.shared.start(history: history, personal: personalStore)
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        MovieRouletteShortcuts.updateAppShortcutParameters()
        _episodes = State(initialValue: EpisodeStore())
        let community = CommunityService.makeDefault()
        _community = State(initialValue: community)
        _roulette = State(initialValue: RouletteViewModel(
            catalogSource: AppCatalog.localSource(),
            catalogRefresher: AppCatalog.refresher(),
            history: history,
            listenerAverages: { [weak community] in community?.listenerAverages ?? [:] }
        ))
        #if DEBUG
        _splash = State(initialValue: SplashState(
            enabled: !DebugLaunch.noSplash,
            reduceMotion: DebugLaunch.splashReduceMotion ? true : nil
        ))
        #else
        _splash = State(initialValue: SplashState())
        #endif
    }

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                ContentView(roulette: roulette, episodes: episodes)
                    .environment(personal)
                    .environment(community)
                    .environment(splash)
                    .environment(roulette.history)
                    .environment(audioPlayer)
                // Pure overlay: ContentView (and its data loading) runs underneath from the first frame.
                if splash.isActive {
                    SplashCover(state: splash)
                        .zIndex(1)
                }
            }
            .appAppearance()
            .task {
                splash.captureLaunchScheme(
                    from: UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
                #if DEBUG
                await splash.play(hold: DebugLaunch.splashHold)
                #else
                await splash.play()
                #endif
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                WidgetBridge.refreshOnForeground()
                WatchSyncManager.shared.syncOnForeground()
                Task {
                    await episodes.load()
                    await roulette.refreshRemoteCatalog()
                }
            case .inactive:
                audioPlayer.persistPlaybackPosition()
            case .background:
                audioPlayer.persistPlaybackPosition()
                NewEpisodeAlerts.scheduleIfEnabled()
                WhereToWatchAlerts.scheduleIfEnabled()
            default:
                break
            }
        }
        // New-episode alert (opt-in): iOS wakes the app now and then to check the RSS feed.
        .backgroundTask(.appRefresh(NewEpisodeAlerts.taskIdentifier)) {
            await NewEpisodeAlerts.checkNow()
            NewEpisodeAlerts.scheduleIfEnabled()
        }
        // Where to Watch alert (opt-in, 1.3): re-check the movie list's streaming data.
        .backgroundTask(.appRefresh(WhereToWatchAlerts.taskIdentifier)) {
            await WhereToWatchAlerts.checkInBackground()
            await WhereToWatchAlerts.scheduleIfEnabled()
        }
    }
}
