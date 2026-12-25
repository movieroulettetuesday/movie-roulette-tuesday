import SwiftUI
import MRTCore

struct WatchRootView: View {
    let catalogStore: WatchCatalogStore
    let personalStore: WatchPersonalRatingsStore
    let episodeStore: WatchEpisodeStore

    @State private var selectedTab = 0
    @State private var deepLinkedMovieID: String?

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                WatchSpinView(catalogStore: catalogStore)
            }
            .tag(0)

            NavigationStack {
                WatchPicksView(
                    catalogStore: catalogStore,
                    personalStore: personalStore,
                    deepLinkedMovieID: $deepLinkedMovieID
                )
            }
            .tag(1)

            NavigationStack {
                WatchEpisodeView(episodeStore: episodeStore)
            }
            .tag(2)
        }
        .tabViewStyle(.page)
        .onOpenURL { url in
            handleDeepLink(url)
        }
    }

    private func handleDeepLink(_ url: URL) {
        guard let link = DeepLink(url: url) else { return }
        switch link {
        case .spin:
            selectedTab = 0
        case .movie(let id), .whereToWatch(let id):
            selectedTab = 1
            deepLinkedMovieID = id
        case .watchlist:
            selectedTab = 1
        case .episodes, .episode:
            selectedTab = 2
        }
    }
}
