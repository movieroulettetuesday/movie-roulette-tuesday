import Foundation
import Observation
import MRTCore

@MainActor
@Observable
final class WatchEpisodeStore {
    private(set) var episodes: [PodcastEpisode] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var lastUpdated: Date?

    private let feedURL: URL
    private let cacheURL: URL?

    var latestEpisode: PodcastEpisode? {
        episodes.first
    }

    var recentEpisodes: [PodcastEpisode] {
        Array(episodes.dropFirst().prefix(10))
    }

    init(
        feedURL: URL = EpisodeFeedIO.defaultFeedURL,
        cacheURL: URL? = try? EpisodeFeedIO.cacheURL()
    ) {
        self.feedURL = feedURL
        self.cacheURL = cacheURL
    }

    func loadIfNeeded() async {
        if episodes.isEmpty {
            await loadCache()
        }
        if episodes.isEmpty {
            await refresh()
        }
    }

    func loadCache() async {
        guard let cached = await EpisodeFeedIO.loadCacheIfPresent(from: cacheURL) else { return }
        episodes = cached.episodes
        lastUpdated = cached.fetchedAt
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let feed = try await EpisodeFeedIO.refresh(from: feedURL, cacheURL: cacheURL)
            episodes = feed.episodes
            lastUpdated = Date()
            errorMessage = nil
        } catch {
            if episodes.isEmpty {
                errorMessage = "Couldn't reach the podcast feed. Check your connection and try again."
            }
        }
    }
}
