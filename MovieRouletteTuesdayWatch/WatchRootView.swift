import SwiftUI

struct WatchRootView: View {
    let catalogStore: WatchCatalogStore
    let episodeStore: WatchEpisodeStore

    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                WatchSpinView(catalogStore: catalogStore)
            }
            .tag(0)

            NavigationStack {
                WatchPicksView(catalogStore: catalogStore)
            }
            .tag(1)

            NavigationStack {
                WatchEpisodeView(episodeStore: episodeStore)
            }
            .tag(2)
        }
        .tabViewStyle(.page)
    }
}
