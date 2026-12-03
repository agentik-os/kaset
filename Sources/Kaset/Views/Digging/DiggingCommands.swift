import SwiftUI

struct DiggingCommands: Commands {
    let playerService: PlayerService
    let youtubePlayerService: YouTubePlayerService
    let playbackArbiter: PlaybackArbiter
    let tracklistProvider: NowPlayingTracklistProvider

    var body: some Commands {
        CommandMenu(String(localized: "Digging")) {
            Button(String(localized: "Save to Finds")) {
                self.save(openEditor: false)
            }
            .keyboardShortcut("d", modifiers: .command)

            Button(String(localized: "Save and Edit…")) {
                self.save(openEditor: true)
            }
            .keyboardShortcut("d", modifiers: [.command, .option])
        }
    }

    @MainActor
    private func save(openEditor: Bool) {
        guard let candidate = DiggingNowPlaying.activeCandidate(
            appSource: SettingsManager.shared.appSource,
            routesToVideo: self.playbackArbiter.routesMediaKeysToVideo,
            playerService: self.playerService,
            youtubePlayer: self.youtubePlayerService,
            tracklistProvider: self.tracklistProvider
        ) else {
            UndoToastCenter.shared.show(String(localized: "Nothing is playing"), systemImage: "speaker.slash")
            return
        }
        DiggingCaptureController.shared.save(candidate, via: .shortcut, openEditor: openEditor)
    }
}
