import Foundation
import KasetWidgetKit
import Testing
@testable import Kaset

@Suite("Widget bridge like routing", .serialized)
@MainActor
struct KasetWidgetBridgeTests {
    private static let albumURL = URL(string: "https://synthetic-artist.bandcamp.com/album/synthetic-release") ?? URL(fileURLWithPath: "/")

    private static let track = BandcampTrack(
        id: "synthetic-t1", title: "Synthetic Track", artist: "Synthetic Artist", trackNumber: 1, duration: 200,
        streamURL: nil, albumTitle: "Synthetic Release", albumURL: albumURL, artURL: nil
    )

    private struct Rig {
        let bridge: KasetWidgetBridge
        let controller: DiggingLikeController
        let fake: FakeBandcampWishlist
        let player: PlayerService
        let youtube: YouTubePlayerService
        let arbiter: PlaybackArbiter
    }

    private func makeRig() -> Rig {
        let store = DiggingMemoryStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("widget-like-tests-\(UUID().uuidString)", isDirectory: true)
                .appendingPathComponent("digging-memory.json"),
            persists: false
        )
        var album = BandcampAlbum(
            title: "Synthetic Release", artist: "Synthetic Artist", url: Self.albumURL, artURL: nil, releaseDate: nil,
            about: nil, tags: [], tracks: [], packages: [], bandURL: nil, digitalPriceText: nil
        )
        album.itemID = 7
        album.itemType = "a"
        let fake = FakeBandcampWishlist(album: album)
        let controller = DiggingLikeController(store: store, toasts: UndoToastCenter(), bandcamp: fake)
        controller.bandcampNowPlaying = { nil }
        let player = PlayerService()
        let youtube = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        let arbiter = PlaybackArbiter(playerService: player, youtubePlayerService: youtube)
        controller.configureNowPlaying(playerService: player, youtubePlayer: youtube, arbiter: arbiter)
        let bridge = KasetWidgetBridge()
        bridge.likeController = controller
        bridge.bandcampTrack = { nil }
        bridge.attach(playerService: player, youtubePlayerService: youtube, arbiter: arbiter, isMusicEnabled: { true })
        return Rig(bridge: bridge, controller: controller, fake: fake, player: player, youtube: youtube, arbiter: arbiter)
    }

    @Test("toggleLike on Bandcamp adds the release to the wishlist and the snapshot turns liked")
    func bandcamp() async {
        let rig = self.makeRig()
        rig.bridge.bandcampTrack = { Self.track }
        rig.controller.bandcampNowPlaying = { (Self.track, 3) }
        rig.arbiter.bandcampWillStartPlaying()
        #expect(rig.bridge.makeSnapshot()?.source == .bandcamp)
        #expect(rig.bridge.makeSnapshot()?.isLiked == false)
        await rig.bridge.toggleLike()
        #expect(rig.fake.collects == 1)
        #expect(rig.fake.wishlisted.contains("a7"))
        #expect(rig.bridge.makeSnapshot()?.isLiked == true)
    }

    @Test("toggleLike on a playing video saves it and the snapshot turns liked")
    func video() async {
        let rig = self.makeRig()
        rig.youtube.play(video: MockYouTubeClient.makeVideo(videoId: "synthetic-video"))
        #expect(rig.bridge.makeSnapshot()?.source == .video)
        #expect(rig.bridge.makeSnapshot()?.isLiked == false)
        await rig.bridge.toggleLike()
        #expect(rig.bridge.makeSnapshot()?.isLiked == true)
        #expect(rig.fake.toggles == 0)
    }

    @Test("toggleLike on a music track saves it and the snapshot turns liked")
    func music() async {
        let rig = self.makeRig()
        rig.player.currentTrack = TestFixtures.makeSong(id: "synthetic-song")
        #expect(rig.bridge.makeSnapshot()?.source == .music)
        #expect(rig.bridge.makeSnapshot()?.isLiked == false)
        await rig.bridge.toggleLike()
        #expect(rig.bridge.makeSnapshot()?.isLiked == true)
        await rig.bridge.toggleLike()
        #expect(rig.bridge.makeSnapshot()?.isLiked == false)
        #expect(rig.fake.toggles == 0)
    }
}
