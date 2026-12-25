import SwiftUI

@main
struct MovieRouletteTuesdayWatchApp: App {
    @State private var catalogStore = WatchCatalogStore()
    @State private var personalStore = WatchPersonalRatingsStore()
    @State private var episodeStore = WatchEpisodeStore()

    var body: some Scene {
        WindowGroup {
            WatchRootView(
                catalogStore: catalogStore,
                personalStore: personalStore,
                episodeStore: episodeStore
            )
            .task {
                WatchSyncManager.shared.start(
                    catalogStore: catalogStore,
                    personalStore: personalStore
                )
                await catalogStore.loadInitial()
            }
        }
    }
}
