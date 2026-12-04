import Foundation
import Testing
@testable import Kaset

@Suite("AppleScript and command bar likes go to the active source", .serialized)
@MainActor
struct LikeRoutingTests {
    private static let albumURL = URL(string: "https://synthetic-artist.bandcamp.com/album/synthetic-release") ?? URL(fileURLWithPath: "/")

    private static let bandcampTrack = BandcampTrack(
        id: "synthetic-t1", title: "Synthetic Track", artist: "Synthetic Artist", trackNumber: 1, duration: 200,
        streamURL: nil, albumTitle: "Synthetic Release", albumURL: albumURL, artURL: nil
    )

    init() {
        PlayerService.shared = nil
        SongLikeStatusManager.shared.clearCache()
        SongLikeStatusManager.shared.setActiveAccountID(nil)
    }

    private func controller(bandcampPlaying: Bool) -> (DiggingLikeController, FakeBandcampWishlist) {
        var album = BandcampAlbum(
            title: "Synthetic Release", artist: "Synthetic Artist", url: Self.albumURL, artURL: nil, releaseDate: nil,
            about: nil, tags: [], tracks: [Self.bandcampTrack], packages: [], bandURL: nil, digitalPriceText: nil
        )
        album.itemID = 7
        album.itemType = "a"
        let wishlist = FakeBandcampWishlist(album: album)
        let store = DiggingMemoryStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("like-routing-tests-\(UUID().uuidString)", isDirectory: true)
                .appendingPathComponent("digging-memory.json"),
            persists: false
        )
        let controller = DiggingLikeController(store: store, toasts: UndoToastCenter(), bandcamp: wishlist)
        if bandcampPlaying {
            controller.bandcampNowPlaying = { (Self.bandcampTrack, 12) }
        } else {
            controller.bandcampNowPlaying = { nil }
        }
        return (controller, wishlist)
    }

    private func loggedInPlayer() -> PlayerService {
        let authService = AuthService(webKitManager: MockWebKitManager())
        authService.completeLogin(sapisid: "test-sapisid")
        let player = PlayerService()
        player.setAuthService(authService)
        return player
    }

    private func withScriptController<T>(_ controller: DiggingLikeController, _ body: () async -> T) async -> T {
        let previous = LikeTrackCommand.likeController
        LikeTrackCommand.likeController = { controller }
        defer { LikeTrackCommand.likeController = previous }
        return await body()
    }

    @Test("AppleScript like track wishlists the Bandcamp release while Bandcamp plays, even without a music player")
    func appleScriptLikesBandcamp() async {
        let (controller, wishlist) = self.controller(bandcampPlaying: true)
        await self.withScriptController(controller) {
            let command = LikeTrackCommand()
            _ = command.performDefaultImplementation()
            #expect(command.scriptErrorNumber == 0)
            for _ in 0 ..< 40 where wishlist.toggles == 0 || !controller.isNowPlayingLiked(.bandcamp) {
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
        #expect(wishlist.toggles == 1)
        #expect(controller.isNowPlayingLiked(.bandcamp))
    }

    @Test("AppleScript like track likes the YouTube Music track when nothing else plays")
    func appleScriptLikesMusic() async {
        let (controller, wishlist) = self.controller(bandcampPlaying: false)
        let player = self.loggedInPlayer()
        player.currentTrack = TestFixtures.makeSong(id: "v1")
        player.currentTrackLikeStatus = .indifferent
        PlayerService.shared = player
        defer { PlayerService.shared = nil }
        await self.withScriptController(controller) {
            let command = LikeTrackCommand()
            _ = command.performDefaultImplementation()
            #expect(command.scriptErrorNumber == 0)
            for _ in 0 ..< 40 where player.currentTrackLikeStatus != .like {
                try? await Task.sleep(for: .milliseconds(25))
            }
            #expect(player.currentTrackLikeStatus == .like)
        }
        #expect(wishlist.toggles == 0)
        #expect(controller.store.finds.contains { $0.liked })
    }

    @Test("AppleScript like track reports an error when nothing plays and there is no player")
    func appleScriptWithoutPlayer() async {
        let (controller, wishlist) = self.controller(bandcampPlaying: false)
        await self.withScriptController(controller) {
            let command = LikeTrackCommand()
            _ = command.performDefaultImplementation()
            #expect(command.scriptErrorNumber != 0)
        }
        #expect(wishlist.toggles == 0)
    }

    @Test("The command bar like goes to the Bandcamp wishlist while Bandcamp plays")
    func commandBarLikesBandcamp() async {
        guard #available(macOS 26.0, *) else { return }
        let (controller, wishlist) = self.controller(bandcampPlaying: true)
        let player = MockPlayerService()
        let executor = CommandExecutor(client: MockYTMusicClient(), playerService: player, likeController: { controller })
        let outcome = await executor.execute(.like)
        #expect(outcome.resultMessage == "Liked!")
        for _ in 0 ..< 40 where wishlist.toggles == 0 {
            try? await Task.sleep(for: .milliseconds(25))
        }
        #expect(wishlist.toggles == 1)
        #expect(player.likeCallCount == 0)
    }

    @Test("The command bar like falls back to the music player when no source is active")
    func commandBarFallsBackToMusic() async {
        guard #available(macOS 26.0, *) else { return }
        let (controller, wishlist) = self.controller(bandcampPlaying: false)
        let player = MockPlayerService()
        let executor = CommandExecutor(client: MockYTMusicClient(), playerService: player, likeController: { controller })
        _ = await executor.execute(.like)
        #expect(player.likeCallCount == 1)
        #expect(wishlist.toggles == 0)
    }

    @Test("A command bar like intent follows the same routing")
    func commandBarLikeIntent() async {
        guard #available(macOS 26.0, *) else { return }
        let (controller, wishlist) = self.controller(bandcampPlaying: true)
        let player = MockPlayerService()
        let executor = CommandExecutor(client: MockYTMusicClient(), playerService: player, likeController: { controller })
        _ = await executor.execute(.musicIntent(MusicIntent(
            action: .like, query: "", shuffleScope: "", artist: "", genre: "", mood: "", era: "", version: "", activity: ""
        ), originalQuery: "like this"))
        for _ in 0 ..< 40 where wishlist.toggles == 0 {
            try? await Task.sleep(for: .milliseconds(25))
        }
        #expect(wishlist.toggles == 1)
        #expect(player.likeCallCount == 0)
    }
}
