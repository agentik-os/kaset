import Foundation
import Testing
@testable import Kaset

@Suite("YouTube card hearts", .serialized)
@MainActor
struct YouTubeCardLikeTests {
    private struct Rig {
        let controller: DiggingLikeController
        let store: DiggingMemoryStore
        let toasts: UndoToastCenter
    }

    private func makeRig() -> Rig {
        let store = DiggingMemoryStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("youtube-card-like-tests-\(UUID().uuidString)", isDirectory: true)
                .appendingPathComponent("digging-memory.json"),
            persists: false
        )
        let toasts = UndoToastCenter()
        let controller = DiggingLikeController(store: store, toasts: toasts)
        controller.bandcampNowPlaying = { nil }
        return Rig(controller: controller, store: store, toasts: toasts)
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("The heart shows on hover, on keyboard focus, or when liked")
    func visibility() {
        #expect(!DigCoverHeartButton.isVisible(isHovering: false, isFocused: false, isLiked: false))
        #expect(DigCoverHeartButton.isVisible(isHovering: true, isFocused: false, isLiked: false))
        #expect(DigCoverHeartButton.isVisible(isHovering: false, isFocused: true, isLiked: false))
        #expect(DigCoverHeartButton.isVisible(isHovering: false, isFocused: false, isLiked: true))
    }

    @Test("A video card heart toggles the liked state of the video")
    func videoCardToggle() {
        let rig = self.makeRig()
        let controller = rig.controller
        let store = rig.store
        let video = MockYouTubeClient.makeVideo(videoId: "synthetic-card-video")
        #expect(!controller.isYouTubeVideoLiked(video, hasPersonalAccount: false))
        controller.toggleYouTubeVideo(video, hasPersonalAccount: false)
        #expect(controller.isYouTubeVideoLiked(video, hasPersonalAccount: false))
        #expect(store.finds.first?.liked == true)
        controller.toggleYouTubeVideo(video, hasPersonalAccount: false)
        #expect(!controller.isYouTubeVideoLiked(video, hasPersonalAccount: false))
    }

    @Test("A playlist card heart toggles the liked state of the playlist")
    func playlistCardToggle() {
        let rig = self.makeRig()
        let controller = rig.controller
        let store = rig.store
        let playlist = YouTubePlaylist(
            playlistId: "PLsynthetic-card", title: "Synthetic Playlist", channelName: "Synthetic",
            videoCountText: nil, thumbnailURL: nil, firstVideoId: nil
        )
        controller.toggleYouTubePlaylist(playlist)
        #expect(controller.isYouTubePlaylistLiked(playlist))
        #expect(store.finds.count(where: \.liked) == 1)
        controller.toggleYouTubePlaylist(playlist)
        #expect(!controller.isYouTubePlaylistLiked(playlist))
    }

    @Test("Undo after liking a disliked playing video restores the dislike")
    func undoRestoresDislike() async throws {
        let rig = self.makeRig()
        let controller = rig.controller
        let toasts = rig.toasts
        let player = PlayerService()
        let youtube = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        let client = MockYouTubeClient()
        youtube.youtubeClient = client
        let video = MockYouTubeClient.makeVideo(videoId: "synthetic-disliked")
        youtube.play(video: video)
        try await youtube.setRating(.dislike, forVideoId: video.videoId)
        let arbiter = PlaybackArbiter(playerService: player, youtubePlayerService: youtube)
        controller.configureNowPlaying(playerService: player, youtubePlayer: youtube, arbiter: arbiter)

        await controller.toggleYouTubeVideo(video, hasPersonalAccount: true)?.value
        #expect(youtube.currentRating == .like)
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        await controller.revertTask?.value
        #expect(youtube.currentRating == .dislike)
        #expect(client.ratedVideos.last?.0 == video.videoId)
        #expect(client.ratedVideos.last?.1 == .dislike)
    }
}
