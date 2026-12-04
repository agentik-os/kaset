import Foundation

extension KasetApp {
    @MainActor
    static func makePlaybackArbiter(
        client: any YTMusicClientProtocol,
        playerService: PlayerService,
        youtubePlayerService: YouTubePlayerService
    ) -> PlaybackArbiter {
        let arbiter = PlaybackArbiter(playerService: playerService, youtubePlayerService: youtubePlayerService)
        DiggerToolbox.shared.configure(
            client: client,
            playerService: playerService,
            youtubePlayerService: youtubePlayerService,
            arbiter: arbiter
        )
        DiggingLikeController.shared.configureNowPlaying(
            playerService: playerService,
            youtubePlayer: youtubePlayerService,
            arbiter: arbiter
        )
        return arbiter
    }
}

extension PlayerService.RepeatMode {
    var commandTitle: String {
        switch self {
        case .off:
            String(localized: "Repeat All")
        case .all:
            String(localized: "Repeat One")
        case .one:
            String(localized: "Repeat Off")
        }
    }
}
