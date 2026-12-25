import SwiftUI
import MRTCore

struct WatchEpisodeView: View {
    let episodeStore: WatchEpisodeStore

    var body: some View {
        Group {
            if let latest = episodeStore.latestEpisode {
                List {
                    Section("Latest Episode") {
                        NavigationLink {
                            WatchEpisodeDetailView(episode: latest)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                if let badge = latest.seasonEpisodeLabel {
                                    Text(badge)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(WatchTheme.teal)
                                }
                                Text(latest.title)
                                    .font(.headline)
                                    .lineLimit(3)
                                if let date = latest.pubDate {
                                    Text(date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                if !latest.displaySummary.isEmpty {
                                    Text(latest.displaySummary)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    if !episodeStore.recentEpisodes.isEmpty {
                        Section("Recent") {
                            ForEach(episodeStore.recentEpisodes) { episode in
                                NavigationLink {
                                    WatchEpisodeDetailView(episode: episode)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(episode.title)
                                            .font(.footnote.weight(.medium))
                                            .lineLimit(2)
                                        if let date = episode.pubDate {
                                            Text(date.formatted(date: .abbreviated, time: .omitted))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Section {
                        Button {
                            Task { await episodeStore.refresh() }
                        } label: {
                            Label(
                                episodeStore.isLoading ? "Refreshing…" : "Refresh Feed",
                                systemImage: "arrow.clockwise"
                            )
                            .font(.footnote)
                        }
                        .disabled(episodeStore.isLoading)
                    }
                }
            } else if episodeStore.isLoading {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Loading latest episode…")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .font(.title3)
                        .foregroundStyle(WatchTheme.peach)
                    Text(episodeStore.errorMessage ?? "No episodes loaded yet.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Try Again") {
                        Task { await episodeStore.refresh() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WatchTheme.teal)
                }
                .padding(.horizontal, 8)
            }
        }
        .navigationTitle("Latest")
        .task {
            await episodeStore.loadIfNeeded()
        }
    }
}

private struct WatchEpisodeDetailView: View {
    let episode: PodcastEpisode

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let badge = episode.seasonEpisodeLabel {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(WatchTheme.teal)
                }

                Text(episode.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                if let date = episode.pubDate {
                    Text(date.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if !episode.displaySummary.isEmpty {
                    Text(episode.displaySummary)
                        .font(.caption2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
        .navigationTitle("Episode")
    }
}
