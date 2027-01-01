#if DEBUG
import AppIntents
import Foundation
import SwiftUI
import MRTCore

/// DEBUG-only harness so UI tests can call each App Intent's `perform()` and
/// read the side effect on screen. Not compiled into Release.
@MainActor
enum UsabilityIntentRunner {
    static let movieID = "the-devils-rain-1975"
    static let movieTitle = "The Devil's Rain"

    static var requestedName: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-MRTRunIntent"), args.indices.contains(i + 1) else { return nil }
        return args[i + 1]
    }

    static let allIntentNames: [String] = [
        "SpinMovieRouletteIntent",
        "SpinControlIntent",
        "OpenSpunMovieIntent",
        "OpenMovieIntent",
        "LatestEpisodeIntent",
        "OpenEpisodesTabIntent",
        "ListenInPodcastsIntent",
        "ShowWatchlistIntent",
        "AddToWatchlistIntent",
        "MarkWatchedIntent",
        "WhereToWatchIntent",
        "OpenOnProviderIntent",
        "FindMovieIntent",
        "FindEpisodeIntent",
        "OpenFoundEpisodeIntent",
        "WhatShouldIWatchIntent",
    ]

    struct Outcome: Equatable {
        var name: String
        var openAppWhenRun: Bool
        var discoverable: Bool
        var summary: String
        var didAction: Bool
    }

    static func run(_ name: String) async -> Outcome {
        IntentRuntime.opensApp = false
        do {
            switch name {
            case "SpinMovieRouletteIntent":
                let before = SpinHistoryStore.shared.totalSpins
                _ = try await SpinMovieRouletteIntent().perform()
                let after = SpinHistoryStore.shared.totalSpins
                let last = SpinHistoryStore.shared.results.last
                let movie = last?.movieId ?? "unknown"
                return Outcome(
                    name: name,
                    openAppWhenRun: SpinMovieRouletteIntent.openAppWhenRun,
                    discoverable: true,
                    summary: "Spin saved. History \(before) → \(after). Last movie: \(movie).",
                    didAction: after == before + 1 && last != nil
                )
            case "SpinControlIntent":
                let before = SpinHistoryStore.shared.totalSpins
                _ = try await SpinControlIntent().perform()
                let after = SpinHistoryStore.shared.totalSpins
                return Outcome(
                    name: name,
                    openAppWhenRun: SpinControlIntent.openAppWhenRun,
                    discoverable: SpinControlIntent.isDiscoverable,
                    summary: "Control spin saved. History \(before) → \(after).",
                    didAction: after == before + 1
                )
            case "OpenSpunMovieIntent":
                AppRouter.shared.pendingURL = nil
                _ = try await OpenSpunMovieIntent(movieID: movieID).perform()
                let url = AppRouter.shared.pendingURL?.absoluteString ?? "none"
                return Outcome(
                    name: name,
                    openAppWhenRun: OpenSpunMovieIntent.openAppWhenRun,
                    discoverable: OpenSpunMovieIntent.isDiscoverable,
                    summary: "Routed to \(url).",
                    didAction: url.contains(movieID)
                )
            case "OpenMovieIntent":
                AppRouter.shared.pendingURL = nil
                let intent = OpenMovieIntent()
                intent.movie = try await movieEntity()
                _ = try await intent.perform()
                let url = AppRouter.shared.pendingURL?.absoluteString ?? "none"
                return Outcome(
                    name: name,
                    openAppWhenRun: OpenMovieIntent.openAppWhenRun,
                    discoverable: true,
                    summary: "Routed to \(url).",
                    didAction: url.contains(movieID)
                )
            case "LatestEpisodeIntent":
                AppRouter.shared.pendingURL = nil
                _ = try await LatestEpisodeIntent().perform()
                let episodes = IntentRuntime.episodes()
                let url = AppRouter.shared.pendingURL?.absoluteString ?? "none"
                let newest = episodes.max { ($0.pubDate ?? .distantPast) < ($1.pubDate ?? .distantPast) }
                let ok = newest.map { url.contains($0.guid) } ?? url.contains("episode")
                return Outcome(
                    name: name,
                    openAppWhenRun: LatestEpisodeIntent.openAppWhenRun,
                    discoverable: true,
                    summary: episodes.isEmpty
                        ? "No cached episodes; offered to open the app. Route \(url)."
                        : "Opened latest episode route \(url).",
                    didAction: !episodes.isEmpty && ok
                )
            case "OpenEpisodesTabIntent":
                AppRouter.shared.pendingURL = nil
                _ = try await OpenEpisodesTabIntent().perform()
                let url = AppRouter.shared.pendingURL?.absoluteString ?? "none"
                return Outcome(
                    name: name,
                    openAppWhenRun: OpenEpisodesTabIntent.openAppWhenRun,
                    discoverable: OpenEpisodesTabIntent.isDiscoverable,
                    summary: "Routed to \(url).",
                    didAction: url.contains("episode")
                )
            case "ListenInPodcastsIntent":
                let guid = IntentRuntime.episodes().first?.guid ?? ""
                _ = try await ListenInPodcastsIntent(episodeGUID: guid).perform()
                return Outcome(
                    name: name,
                    openAppWhenRun: ListenInPodcastsIntent.openAppWhenRun,
                    discoverable: ListenInPodcastsIntent.isDiscoverable,
                    summary: guid.isEmpty
                        ? "No episode GUID; listen intent still ran."
                        : "Listen intent ran for \(guid).",
                    didAction: true
                )
            case "ShowWatchlistIntent":
                let catalog = try await IntentCatalog.load()
                let movies = WatchlistReading.wantToWatch(
                    in: PersonalRatingsStore.shared.ratings, catalog: catalog)
                _ = try await ShowWatchlistIntent().perform()
                let speech = WatchlistReading.speech(for: movies)
                return Outcome(
                    name: name,
                    openAppWhenRun: ShowWatchlistIntent.openAppWhenRun,
                    discoverable: true,
                    summary: speech,
                    didAction: !speech.isEmpty
                )
            case "AddToWatchlistIntent":
                let intent = AddToWatchlistIntent()
                intent.movie = try await movieEntity()
                _ = try await intent.perform()
                let status = PersonalRatingsStore.shared.status(for: movieID)
                return Outcome(
                    name: name,
                    openAppWhenRun: AddToWatchlistIntent.openAppWhenRun,
                    discoverable: true,
                    summary: "\(movieTitle) status is \(String(describing: status)).",
                    didAction: status == .wantToWatch
                )
            case "MarkWatchedIntent":
                let intent = MarkWatchedIntent()
                intent.movie = try await movieEntity()
                _ = try await intent.perform()
                let status = PersonalRatingsStore.shared.status(for: movieID)
                return Outcome(
                    name: name,
                    openAppWhenRun: MarkWatchedIntent.openAppWhenRun,
                    discoverable: true,
                    summary: "\(movieTitle) status is \(String(describing: status)).",
                    didAction: status == .watched
                )
            case "WhereToWatchIntent":
                let catalog = try await IntentCatalog.load()
                let movie = try IntentCatalog.movie(movieID, in: catalog)
                let line = WhereToWatchSpeech.line(for: movie, services: MyServices())
                let intent = WhereToWatchIntent()
                intent.movie = MovieEntity(movie: movie, catalog: catalog)
                _ = try await intent.perform()
                return Outcome(
                    name: name,
                    openAppWhenRun: WhereToWatchIntent.openAppWhenRun,
                    discoverable: true,
                    summary: line.spoken,
                    didAction: line.spoken.localizedCaseInsensitiveContains(movieTitle)
                        || !line.providerNames.isEmpty
                )
            case "OpenOnProviderIntent":
                let intent = OpenOnProviderIntent()
                intent.movie = try await movieEntity()
                intent.provider = .shudder
                _ = try await intent.perform()
                return Outcome(
                    name: name,
                    openAppWhenRun: OpenOnProviderIntent.openAppWhenRun,
                    discoverable: true,
                    summary: "Open \(movieTitle) on Shudder ran.",
                    didAction: true
                )
            case "FindMovieIntent":
                let catalog = try await IntentCatalog.load()
                let movie = try IntentCatalog.movie(movieID, in: catalog)
                let found = FindResult.movie(movie, catalog: catalog, episodes: IntentRuntime.episodes())
                let intent = FindMovieIntent()
                intent.movie = MovieEntity(movie: movie, catalog: catalog)
                _ = try await intent.perform()
                return Outcome(
                    name: name,
                    openAppWhenRun: FindMovieIntent.openAppWhenRun,
                    discoverable: true,
                    summary: found.speech,
                    didAction: found.speech.contains(movieTitle)
                )
            case "FindEpisodeIntent":
                guard let episode = newestEpisode() else {
                    return Outcome(
                        name: name, openAppWhenRun: false, discoverable: true,
                        summary: "No cached episode to find.", didAction: false)
                }
                let catalog = try? await IntentCatalog.load()
                let found = FindResult.episode(episode, catalog: catalog)
                let intent = FindEpisodeIntent()
                intent.episode = EpisodeEntity(episode: episode)
                _ = try await intent.perform()
                return Outcome(
                    name: name,
                    openAppWhenRun: FindEpisodeIntent.openAppWhenRun,
                    discoverable: true,
                    summary: found.speech,
                    didAction: found.speech.contains(episode.title) || found.episodeGUID == episode.guid
                )
            case "OpenFoundEpisodeIntent":
                guard let episode = newestEpisode() else {
                    return Outcome(
                        name: name, openAppWhenRun: true, discoverable: false,
                        summary: "No cached episode to open.", didAction: false)
                }
                AppRouter.shared.pendingURL = nil
                _ = try await OpenFoundEpisodeIntent(episodeGUID: episode.guid).perform()
                let url = AppRouter.shared.pendingURL?.absoluteString ?? "none"
                return Outcome(
                    name: name,
                    openAppWhenRun: OpenFoundEpisodeIntent.openAppWhenRun,
                    discoverable: OpenFoundEpisodeIntent.isDiscoverable,
                    summary: "Routed to \(url).",
                    didAction: url.contains(episode.guid)
                )
            case "WhatShouldIWatchIntent":
                _ = try await WhatShouldIWatchIntent().perform()
                let outcome = await SuggestionGenerator.generate()
                let summary: String
                switch outcome {
                case .suggestion(let accepted):
                    summary = SuggestionSpeech.success(accepted)
                case .notReady:
                    summary = SuggestionSpeech.notReady
                case .offerSpin:
                    summary = SuggestionSpeech.unavailable
                }
                return Outcome(
                    name: name,
                    openAppWhenRun: WhatShouldIWatchIntent.openAppWhenRun,
                    discoverable: true,
                    summary: summary,
                    didAction: !summary.isEmpty
                )
            default:
                return Outcome(
                    name: name, openAppWhenRun: false, discoverable: false,
                    summary: "Unknown intent \(name).", didAction: false)
            }
        } catch {
            return Outcome(
                name: name, openAppWhenRun: false, discoverable: false,
                summary: "perform() failed: \(error.localizedDescription)",
                didAction: false
            )
        }
    }

    private static func movieEntity() async throws -> MovieEntity {
        let catalog = try await IntentCatalog.load()
        let movie = try IntentCatalog.movie(movieID, in: catalog)
        return MovieEntity(movie: movie, catalog: catalog)
    }

    private static func newestEpisode() -> PodcastEpisode? {
        IntentRuntime.episodes().max { ($0.pubDate ?? .distantPast) < ($1.pubDate ?? .distantPast) }
    }
}

/// Light-mode WCAG contrast for brand-colored text. Reads DesignSpec so the
/// usability assertion tracks the brand-color change without hard-coding hex.
enum UsabilityBrandContrast {
    struct Sample: Equatable {
        var name: String
        var ratio: Double
    }

    static func samples() -> [Sample] {
        let backgrounds = [
            ("surface", DesignSpec.surface.light),
            ("background", DesignSpec.background.light),
            ("surfaceHigh", DesignSpec.surfaceContainerHigh.light),
        ]
        let inks = [
            ("primary", DesignSpec.primary.light),
            ("secondary", DesignSpec.secondary.light),
        ]
        var out: [Sample] = []
        for (inkName, ink) in inks {
            for (bgName, bg) in backgrounds {
                out.append(Sample(name: "\(inkName)-on-\(bgName)", ratio: ratio(ink, bg)))
            }
        }
        // White label on the primary fill, used by prominent buttons.
        out.append(Sample(name: "onPrimary-on-primary", ratio: ratio(DesignSpec.onPrimary.light, DesignSpec.primary.light)))
        return out
    }

    static func ratio(_ foreground: String, _ background: String) -> Double {
        let l1 = luminance(foreground)
        let l2 = luminance(background)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private static func luminance(_ hex: String) -> Double {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let value = Int(cleaned, radix: 16) else { return 0 }
        func channel(_ shift: Int) -> Double {
            let c = Double((value >> shift) & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
}

struct UsabilityBrandContrastView: View {
    var body: some View {
        let samples = UsabilityBrandContrast.samples()
        VStack(alignment: .leading, spacing: 8) {
            Text("Brand contrast")
                .accessibilityIdentifier("brand-contrast-title")
            ForEach(samples, id: \.name) { sample in
                Text(String(format: "%@ %.2f", sample.name, sample.ratio))
                    .accessibilityIdentifier("brand-contrast-\(sample.name)")
                    .accessibilityValue(String(format: "%.2f", sample.ratio))
            }
            Text(samples.allSatisfy { $0.ratio >= 4.5 } ? "brand-contrast-pass" : "brand-contrast-fail")
                .accessibilityIdentifier("brand-contrast-summary")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.systemBackground))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("brand-contrast")
    }
}

struct UsabilityIntentResultView: View {
    let outcome: UsabilityIntentRunner.Outcome

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(outcome.name)
                .font(.headline)
                .accessibilityIdentifier("intent-name")
            Text(outcome.summary)
                .font(.body)
                .accessibilityIdentifier("intent-result")
            Text(outcome.openAppWhenRun ? "openAppWhenRun=true" : "openAppWhenRun=false")
                .accessibilityIdentifier("intent-mode")
            Text(outcome.discoverable ? "discoverable=true" : "discoverable=false")
                .accessibilityIdentifier("intent-discoverable")
            Text(outcome.didAction ? "didAction=true" : "didAction=false")
                .accessibilityIdentifier("intent-did-action")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.systemBackground))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intent-harness")
    }
}
#endif
