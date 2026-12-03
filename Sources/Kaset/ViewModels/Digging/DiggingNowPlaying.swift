import Foundation

@MainActor
enum DiggingNowPlaying {
    static func musicCandidate(playerService: PlayerService, tracklistProvider: NowPlayingTracklistProvider?) -> DigCaptureCandidate? {
        guard let song = playerService.currentTrack else { return nil }
        let position = playerService.progress
        return DigCaptureCandidateFactory.song(
            song,
            position: position,
            tracklistEntry: tracklistProvider?.currentEntry(at: position)
        )
    }

    static func youtubeCandidate(youtubePlayer: YouTubePlayerService) -> DigCaptureCandidate? {
        guard let video = youtubePlayer.currentVideo else { return nil }
        return DigCaptureCandidateFactory.youtubeVideo(
            video,
            channelName: video.channelName ?? youtubePlayer.currentChannel?.name,
            position: youtubePlayer.progress,
            duration: youtubePlayer.duration > 0 ? youtubePlayer.duration : nil,
            chapters: youtubePlayer.chapters
        )
    }

    static func bandcampCandidate(player: BandcampPlayerService = .shared) -> DigCaptureCandidate? {
        guard let track = player.currentTrack else { return nil }
        return DigCaptureCandidateFactory.bandcampTrack(track, position: player.progress)
    }

    static func activeCandidate(
        appSource: AppSource,
        routesToVideo: Bool,
        playerService: PlayerService,
        youtubePlayer: YouTubePlayerService,
        tracklistProvider: NowPlayingTracklistProvider?
    ) -> DigCaptureCandidate? {
        switch appSource {
        case .bandcamp:
            if let candidate = self.bandcampCandidate() {
                return candidate
            }
        case .video:
            if let candidate = self.youtubeCandidate(youtubePlayer: youtubePlayer) {
                return candidate
            }
        case .music:
            if !routesToVideo, let candidate = self.musicCandidate(playerService: playerService, tracklistProvider: tracklistProvider) {
                return candidate
            }
        }
        if routesToVideo, let candidate = self.youtubeCandidate(youtubePlayer: youtubePlayer) {
            return candidate
        }
        return self.musicCandidate(playerService: playerService, tracklistProvider: tracklistProvider)
            ?? self.bandcampCandidate()
            ?? self.youtubeCandidate(youtubePlayer: youtubePlayer)
    }
}
