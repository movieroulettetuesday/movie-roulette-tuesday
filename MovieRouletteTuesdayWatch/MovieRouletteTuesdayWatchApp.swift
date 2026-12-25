import SwiftUI

@main
struct MovieRouletteTuesdayWatchApp: App {
    @State private var catalogStore = WatchCatalogStore()
    @State private var episodeStore = WatchEpisodeStore()

    var body: some Scene {
        WindowGroup {
            WatchRootView(
                catalogStore: catalogStore,
                episodeStore: episodeStore
            )
            .task {
                await catalogStore.loadInitial()
            }
        }
    }
}
