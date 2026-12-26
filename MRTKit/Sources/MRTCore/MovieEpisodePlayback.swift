import Foundation

/// Resolves the podcast episode(s) a movie page can play in-app.
public enum MovieEpisodePlayback {
    /// Episodes linked from `movie.episodeIds` that have a playable audio URL,
    /// in catalog order. Missing feed rows and episodes without audio are skipped.
    public static func playableEpisodes(
        for movie: Movie,
        episodesByGUID: [String: PodcastEpisode]
    ) -> [PodcastEpisode] {
        movie.episodeIds.compactMap { guid in
            guard let episode = episodesByGUID[guid],
                  EpisodePlaybackCore.audioURL(for: episode) != nil else {
                return nil
            }
            return episode
        }
    }

    /// The primary episode for the movie-page Play Episode button: the first
    /// catalog `episodeIds` entry that is present in the feed and has audio.
    public static func primaryPlayableEpisode(
        for movie: Movie,
        episodesByGUID: [String: PodcastEpisode]
    ) -> PodcastEpisode? {
        playableEpisodes(for: movie, episodesByGUID: episodesByGUID).first
    }
}
