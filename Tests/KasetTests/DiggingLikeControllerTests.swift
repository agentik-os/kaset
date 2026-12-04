import Foundation
import Testing
@testable import Kaset

private func tempFileURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("digging-like-tests-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("digging-memory.json")
}

private func trackCandidate(
    videoId: String = "abc123",
    title: String = "Mango Drive",
    artist: String = "Rhythm & Sound",
    source: DigSource = .youtubeMusic
) -> DigCaptureCandidate {
    DigCaptureCandidate(
        subject: DigSubject(kind: .track, title: title, artist: artist, ids: DigIdentifiers(ytmVideoId: videoId)),
        source: source,
        pageURL: URL(string: "https://music.youtube.com/watch?v=\(videoId)")
    )
}

@Suite("Digging like control", .serialized)
@MainActor
struct DiggingLikeControllerTests {
    private static let albumURL = URL(string: "https://goatjp.bandcamp.com/album/rhythm-sound") ?? URL(fileURLWithPath: "/")

    private static func album() -> BandcampAlbum {
        var album = BandcampAlbum(
            title: "Rhythm Sound", artist: "GOAT", url: Self.albumURL, artURL: nil, releaseDate: nil, about: nil,
            tags: [], tracks: [], packages: [], bandURL: nil, digitalPriceText: nil
        )
        album.itemID = 42
        album.itemType = "a"
        return album
    }

    private static let track = BandcampTrack(
        id: "t1", title: "Rhythm Sound", artist: "GOAT", trackNumber: 1, duration: 439,
        streamURL: nil, albumTitle: "Rhythm Sound", albumURL: albumURL, artURL: nil
    )

    private static let secondTrack = BandcampTrack(
        id: "t2", title: "Run Run Run", artist: "GOAT", trackNumber: 2, duration: 301,
        streamURL: nil, albumTitle: "Rhythm Sound", albumURL: albumURL, artURL: nil
    )

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private struct Rig {
        let controller: DiggingLikeController
        let store: DiggingMemoryStore
        let toasts: UndoToastCenter
        let fake: FakeBandcampWishlist
    }

    private func make(_ fake: FakeBandcampWishlist? = nil) -> Rig {
        let store = DiggingMemoryStore(fileURL: tempFileURL(), persists: false)
        let toasts = UndoToastCenter()
        let bandcamp = fake ?? FakeBandcampWishlist(album: Self.album())
        return Rig(controller: DiggingLikeController(store: store, toasts: toasts, bandcamp: bandcamp), store: store, toasts: toasts, fake: bandcamp)
    }

    @Test("A like saves a liked find, applies the remote and Undo reverts both")
    func likeAndUndo() async throws {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        var applied = 0
        var reverted = 0
        let remote = DigLikeRemote(apply: { applied += 1 }, revert: { reverted += 1 }, failureMessage: "x")
        await controller.toggle(trackCandidate(), isLiked: false, remote: remote)?.value
        #expect(applied == 1)
        #expect(store.finds.count == 1)
        #expect(store.finds.first?.liked == true)
        let toast = try #require(toasts.current)
        #expect(toast.undo != nil)
        toasts.performUndo(toast.id)
        try await Task.sleep(for: .milliseconds(50))
        #expect(reverted == 1)
        #expect(store.finds.isEmpty)
    }

    @Test("Unliking keeps the find and clears liked")
    func unlike() async throws {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        await controller.toggle(trackCandidate(), isLiked: false, remote: nil)?.value
        let id = try #require(store.finds.first?.id)
        store.update(id) { $0.why = "keeper" }
        controller.toggle(trackCandidate(), isLiked: true, remote: nil)
        #expect(store.find(id: id)?.liked == false)
        #expect(store.find(id: id)?.why == "keeper")
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        #expect(store.find(id: id)?.liked == true)
    }

    @Test("A failing remote rolls the like back and offers Retry")
    func remoteFailure() async throws {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        var fails = true
        var applied = 0
        let remote = DigLikeRemote(
            apply: {
                if fails {
                    throw BandcampError.rejected("synthetic reason")
                }
                applied += 1
            },
            revert: {},
            failureMessage: "Nope."
        )
        await controller.toggle(trackCandidate(), isLiked: false, remote: remote)?.value
        #expect(store.finds.isEmpty)
        let toast = try #require(toasts.current)
        #expect(toast.isError)
        #expect(toast.message == "Nope. synthetic reason")
        let retry = try #require(toast.actions.first)
        #expect(retry.title == String(localized: "Retry"))
        fails = false
        toasts.perform(retry, in: toast.id)
        await self.waitUntil { applied == 1 && toasts.current?.isError == false && toasts.current?.undo != nil }
        #expect(store.finds.first?.liked == true)
        #expect(toasts.current?.message == String(localized: "Liked and saved to Finds"))
    }

    @Test("A remote like shows Adding… until the service answers, then the success")
    func pendingThenSuccess() async {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        let fake = rig.fake
        fake.holdsToggles = true
        let task = controller.toggleBandcamp(Self.track, position: nil)
        await self.waitUntil { fake.startedToggles == 1 }
        #expect(toasts.current?.message == String(localized: "Adding…"))
        #expect(store.finds.first?.liked == true)
        fake.releaseHeldToggles()
        await task?.value
        #expect(toasts.current?.message == String(localized: "Added to your Bandcamp wishlist and saved to Finds"))
    }

    @Test("A refused wishlist add rolls back, shows Bandcamp's reason, and the next tap collects again")
    func bandcampFailureRollback() async throws {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        let fake = rig.fake
        fake.toggleError = BandcampError.rejected("synthetic refusal")
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(!controller.isBandcampLiked(Self.track))
        #expect(store.finds.allSatisfy { !$0.liked })
        #expect(fake.wishlisted.isEmpty)
        let toast = try #require(toasts.current)
        #expect(toast.isError)
        #expect(toast.message.contains("synthetic refusal"))
        #expect(toast.actions.map(\.title) == [String(localized: "Retry")])

        fake.toggleError = nil
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.wishlisted.contains("a42"))
        #expect(controller.isBandcampLiked(Self.track))
    }

    @Test("Retry from the error toast reaches the Bandcamp wishlist")
    func bandcampRetry() async throws {
        let rig = self.make()
        let controller = rig.controller
        let toasts = rig.toasts
        let fake = rig.fake
        fake.toggleError = BandcampError.badResponse(429)
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        let toast = try #require(toasts.current)
        #expect(toast.message.contains("429"))
        fake.toggleError = nil
        let retry = try #require(toast.actions.first)
        toasts.perform(retry, in: toast.id)
        await self.waitUntil { fake.wishlisted.contains("a42") && !controller.isBandcampPending(Self.track) }
        #expect(fake.toggles == 1)
        #expect(controller.isBandcampLiked(Self.track))
    }

    @Test("The heart waits for the account before choosing collect or uncollect")
    func waitsForAccount() async {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.isSignedIn = false
        fake.becomesSignedInWhenReady = true
        let rig = self.make(fake)
        let controller = rig.controller
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.readyWaits == 1)
        #expect(fake.toggles == 1)
        #expect(fake.wishlisted.contains("a42"))
    }

    @Test("An explicit tap bypasses the album cache cooldown")
    func tapBypassesCooldown() async {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.albumLoadError = BandcampError.badResponse(429)
        let rig = self.make(fake)
        let controller = rig.controller
        let toasts = rig.toasts
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(toasts.current?.isError == true)
        fake.albumLoadError = nil
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.albumLoads == 2)
        #expect(fake.wishlisted.contains("a42"))
    }

    @Test("The album page shares the in-flight guard and records the release find after ok")
    func albumPageToggle() async throws {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        let fake = rig.fake
        fake.holdsToggles = true
        let task = controller.toggleBandcampAlbum(Self.album())
        #expect(controller.isBandcampAlbumPending(Self.album()))
        #expect(controller.isBandcampPending(Self.track))
        #expect(controller.toggleBandcampAlbum(Self.album()) == nil)
        #expect(controller.toggleBandcamp(Self.track, position: nil) == nil)
        await self.waitUntil { fake.startedToggles == 1 }
        #expect(store.finds.isEmpty)
        fake.releaseHeldToggles()
        await task?.value
        #expect(fake.wishlisted.contains("a42"))
        #expect(store.finds.first?.liked == true)
        #expect(!controller.isBandcampAlbumPending(Self.album()))
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        await controller.revertTask?.value
        #expect(fake.wishlisted.isEmpty)
        #expect(store.finds.allSatisfy { !$0.liked })
    }

    @Test("A refused album-page toggle keeps the reason for the page")
    func albumPageFailure() async {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let fake = rig.fake
        fake.toggleError = BandcampError.rejected("synthetic refusal")
        await controller.toggleBandcampAlbum(Self.album())?.value
        #expect(controller.bandcampFailure(for: Self.albumURL)?.contains("synthetic refusal") == true)
        #expect(store.finds.isEmpty)
    }

    @Test("Tracking parameters share one pending guard and cache entry")
    func trackingParameters() async {
        let rig = self.make()
        let controller = rig.controller
        let fake = rig.fake
        fake.holdsToggles = true
        let tagged = BandcampTrack(
            id: "t1", title: "Rhythm Sound", artist: "GOAT", trackNumber: 1, duration: 439, streamURL: nil,
            albumTitle: "Rhythm Sound", albumURL: URL(string: Self.albumURL.absoluteString + "?from=synthetic"), artURL: nil
        )
        let task = controller.toggleBandcamp(tagged, position: nil)
        #expect(controller.isBandcampPending(Self.track))
        await self.waitUntil { fake.startedToggles == 1 }
        fake.releaseHeldToggles()
        await task?.value
        #expect(controller.albums.cachedAlbum(for: Self.albumURL) != nil)
    }

    @Test("The now-playing heart picks the active source")
    func nowPlayingSource() {
        typealias State = DigNowPlayingState
        let cases: [(State, AppSource?)] = [
            (State(activeSource: .bandcamp, hasBandcampTrack: true, hasVideo: true, videoRoutes: true, hasMusicTrack: true), .bandcamp),
            (State(activeSource: .video, hasVideo: true, videoRoutes: true, hasMusicTrack: true), .video),
            (State(activeSource: .music, hasVideo: true, hasMusicTrack: true), .music),
            (State(activeSource: .music, hasVideo: true, musicEnabled: false), .video),
            (State(activeSource: .bandcamp, hasMusicTrack: true), .music),
            (State(), nil),
        ]
        for (state, expected) in cases {
            #expect(DiggingLikeController.likeSource(state) == expected)
        }
    }

    @Test("toggleNowPlaying on Bandcamp reaches the wishlist")
    func nowPlayingBandcamp() async {
        let rig = self.make()
        let controller = rig.controller
        let fake = rig.fake
        controller.bandcampNowPlaying = { (Self.track, 12) }
        #expect(controller.nowPlayingSource == .bandcamp)
        await controller.toggleNowPlaying()?.value
        #expect(fake.wishlisted.contains("a42"))
        #expect(controller.isNowPlayingLiked())
    }

    @Test("Cover hearts for albums and playlists save liked finds without a remote")
    func coverHeartsLocal() {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        controller.bandcampNowPlaying = { nil }
        let album = Album(id: "MPREb_synthetic", title: "Synthetic Album", artists: nil, thumbnailURL: nil, year: nil, trackCount: nil)
        controller.toggleMusicItem(.album(album), hasPersonalAccount: true)
        #expect(controller.isMusicItemLiked(.album(album), hasPersonalAccount: true))
        let playlist = YouTubePlaylist(playlistId: "PLsynthetic", title: "Synthetic Playlist", channelName: "Synthetic", videoCountText: nil, thumbnailURL: nil, firstVideoId: nil)
        controller.toggleYouTubePlaylist(playlist)
        #expect(controller.isYouTubePlaylistLiked(playlist))
        #expect(store.finds.count(where: \.liked) == 2)
        controller.toggleYouTubePlaylist(playlist)
        #expect(!controller.isYouTubePlaylistLiked(playlist))
    }

    @Test("A cover heart on a video without a personal account saves to Finds only")
    func coverHeartVideoLocal() {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        let video = YouTubeVideo(videoId: "synthetic01", title: "Synthetic Video", channelName: "Synthetic")
        let task = controller.toggleYouTubeVideo(video, hasPersonalAccount: false)
        #expect(task == nil)
        #expect(controller.isYouTubeVideoLiked(video, hasPersonalAccount: false))
        #expect(store.finds.first?.liked == true)
        #expect(toasts.current?.message == String(localized: "Saved to Finds as liked"))
    }

    @Test("A song cover heart without an account stays local, artists have no heart")
    func coverHeartSong() {
        let rig = self.make()
        let controller = rig.controller
        let song = Song(id: "synthetic02", title: "Synthetic Song", artists: [], videoId: "synthetic02")
        #expect(controller.toggleMusicItem(.song(song), hasPersonalAccount: false) == nil)
        #expect(controller.isMusicItemLiked(.song(song), hasPersonalAccount: false))
        let artist = Artist(id: "UCsynthetic", name: "Synthetic Artist")
        #expect(controller.toggleMusicItem(.artist(artist), hasPersonalAccount: false) == nil)
        #expect(!controller.isMusicItemLiked(.artist(artist), hasPersonalAccount: false))
    }

    @Test("Bandcamp like adds to the wishlist once and Undo removes it")
    func bandcampLike() async throws {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        let fake = rig.fake
        await controller.toggleBandcamp(Self.track, position: 10)?.value
        #expect(fake.toggles == 1)
        #expect(fake.wishlisted.contains("a42"))
        #expect(store.finds.first?.liked == true)
        #expect(store.finds.first?.subject.ids.bandcampTralbumKey == "a42")
        #expect(controller.isBandcampLiked(Self.track))
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        try await Task.sleep(for: .milliseconds(50))
        #expect(fake.toggles == 2)
        #expect(!fake.wishlisted.contains("a42"))
        #expect(store.finds.isEmpty)
    }

    @Test("An already wishlisted release is not removed by a first press")
    func bandcampAlreadyWishlisted() async {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.wishlisted = ["a42"]
        let rig = self.make(fake)
        let controller = rig.controller
        let store = rig.store
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.toggles == 0)
        #expect(fake.wishlisted.contains("a42"))
        #expect(store.finds.first?.liked == true)
    }

    @Test("A displayed like removes the wishlist entry")
    func bandcampUnlike() async {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let fake = rig.fake
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.toggles == 2)
        #expect(fake.wishlisted.isEmpty)
        #expect(store.finds.first?.liked == false)
        #expect(fake.albumLoads == 1)
    }

    @Test("Owned releases and signed-out users never touch the wishlist")
    func bandcampOwnedAndSignedOut() async {
        let owned = FakeBandcampWishlist(album: Self.album())
        owned.owned = ["a42"]
        let rig = self.make(owned)
        let controller = rig.controller
        let store = rig.store
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(owned.toggles == 0)
        #expect(store.finds.first?.liked == true)

        let signedOut = FakeBandcampWishlist(album: Self.album())
        signedOut.isSignedIn = false
        let otherRig = self.make(signedOut)
        let other = otherRig.controller
        let otherStore = otherRig.store
        await other.toggleBandcamp(Self.track, position: nil)?.value
        #expect(signedOut.toggles == 0)
        #expect(signedOut.albumLoads == 0)
        #expect(otherStore.finds.first?.liked == true)
    }

    @Test("Undo during a running wishlist request waits and then removes the release")
    func bandcampUndoWhileApplying() async throws {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        let fake = rig.fake
        fake.holdsToggles = true
        let task = controller.toggleBandcamp(Self.track, position: nil)
        await self.waitUntil { fake.startedToggles == 1 && toasts.current != nil }
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        fake.releaseHeldToggles()
        await task?.value
        await controller.revertTask?.value
        #expect(fake.toggles == 2)
        #expect(!fake.wishlisted.contains("a42"))
        #expect(store.finds.isEmpty)
    }

    @Test("Undo of a remote like runs after the apply finishes")
    func remoteUndoOrdering() async throws {
        let rig = self.make()
        let controller = rig.controller
        let toasts = rig.toasts
        var events: [String] = []
        let remote = DigLikeRemote(
            apply: {
                try? await Task.sleep(for: .milliseconds(50))
                events.append("apply")
            },
            revert: { events.append("revert") },
            failureMessage: "x"
        )
        let task = controller.toggle(trackCandidate(), isLiked: false, remote: remote)
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        await task?.value
        await controller.revertTask?.value
        #expect(events == ["apply", "revert"])
    }

    @Test("The Bandcamp heart follows each track of a wishlisted release")
    func bandcampPerTrack() async {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let fake = rig.fake
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.wishlisted.contains("a42"))
        #expect(!controller.isBandcampLiked(Self.secondTrack))

        await controller.toggleBandcamp(Self.secondTrack, position: nil)?.value
        #expect(fake.toggles == 1)
        #expect(controller.isBandcampLiked(Self.secondTrack))

        await controller.toggleBandcamp(Self.secondTrack, position: nil)?.value
        #expect(fake.wishlisted.contains("a42"))
        #expect(!controller.isBandcampLiked(Self.secondTrack))
        #expect(controller.isBandcampLiked(Self.track))
        #expect(store.finds.count(where: \.liked) == 1)

        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(!fake.wishlisted.contains("a42"))
        #expect(store.finds.allSatisfy { !$0.liked })
    }

    @Test("A release wishlisted elsewhere fills every track and one press removes it")
    func bandcampWishlistedElsewhere() async {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.wishlisted = ["a42"]
        let rig = self.make(fake)
        let controller = rig.controller
        _ = try? await controller.albums.album(at: Self.albumURL)
        #expect(controller.isBandcampLiked(Self.track))
        #expect(controller.isBandcampLiked(Self.secondTrack))
        await controller.toggleBandcamp(Self.secondTrack, position: nil)?.value
        #expect(fake.wishlisted.isEmpty)
        #expect(!controller.isBandcampLiked(Self.track))
    }

    @Test("A failed album load changes nothing and shows the reason with Retry")
    func bandcampAlbumFailure() async throws {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.failsAlbumLoads = true
        let rig = self.make(fake)
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        await controller.toggle(DigCaptureCandidateFactory.bandcampTrack(Self.track), isLiked: false, remote: nil)?.value
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(store.finds.first?.liked == true)
        let toast = try #require(toasts.current)
        #expect(toast.isError)
        #expect(toast.message.hasPrefix(String(localized: "Couldn't reach Bandcamp.")))
        #expect(toast.message.contains("500"))
        #expect(toast.actions.map(\.title) == [String(localized: "Retry")])
        #expect(fake.toggles == 0)
    }

    @Test("Unliking later in a mix clears the like made earlier in it")
    func mixUnlikeElsewhere() async {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let video = YouTubeVideo(videoId: "mix9", title: "Boiler Room Lisbon", channelName: "Boiler Room")
        let early = DigCaptureCandidateFactory.youtubeVideo(video, position: 100, duration: 3600)
        let later = DigCaptureCandidateFactory.youtubeVideo(video, position: 400, duration: 3600)
        await controller.toggle(early, isLiked: false, remote: nil)?.value
        #expect(controller.isLikedInMemory(later))
        controller.toggle(later, isLiked: controller.isLikedInMemory(later), remote: nil)
        #expect(store.finds.count == 1)
        #expect(store.finds.allSatisfy { !$0.liked })
    }

    @Test("A like right after a plain capture still records a like sighting")
    func likeAfterCapture() async throws {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let video = YouTubeVideo(videoId: "mix10", title: "Dekmantel", channelName: "Dekmantel")
        let moment = DigCaptureCandidateFactory.youtubeVideo(video, position: 900, duration: 3600)
        store.capture(moment, via: .playerBar)
        await controller.toggle(moment, isLiked: false, remote: nil)?.value
        let find = try #require(store.finds.first)
        #expect(find.sightings.contains { $0.via == .like })
        #expect(store.likedFindIDs(likedOnVideoId: "mix10") == [find.id])
    }

    @Test("An album-page tap while keys load never removes a release that is already wishlisted")
    func albumPageWhileKeysLoad() async {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.keysLoaded = false
        fake.keysLoadWhenReady = true
        fake.wishlistedWhenReady = ["a42"]
        let rig = self.make(fake)
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        await controller.toggleBandcampAlbum(Self.album())?.value
        #expect(fake.uncollects == 0)
        #expect(fake.collects == 0)
        #expect(fake.wishlisted.contains("a42"))
        #expect(store.finds.first?.liked == true)
        #expect(toasts.current?.isError == false)
        #expect(toasts.current?.message == String(localized: "Already in your Bandcamp wishlist. Saved to Finds as liked."))
    }

    @Test("The album page names the wanted state, so an add never becomes an uncollect")
    func albumPageNamesWantedState() async {
        let rig = self.make()
        let controller = rig.controller
        let fake = rig.fake
        await controller.toggleBandcampAlbum(Self.album())?.value
        #expect(fake.collects == 1)
        #expect(fake.uncollects == 0)
        await controller.toggleBandcampAlbum(Self.album())?.value
        #expect(fake.uncollects == 1)
        #expect(fake.wishlisted.isEmpty)
    }

    @Test("Unliking while the wishlist keys failed to load changes nothing and offers Retry")
    func unlikeWithoutKeys() async throws {
        let rig = self.make()
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        let fake = rig.fake
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.wishlisted.contains("a42"))
        fake.keysLoaded = false
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.uncollects == 0)
        #expect(fake.wishlisted.contains("a42"))
        #expect(store.finds.first?.liked == true)
        let toast = try #require(toasts.current)
        #expect(toast.isError)
        #expect(toast.message == String(localized: "Couldn't load your Bandcamp wishlist."))
        #expect(toast.actions.map(\.title) == [String(localized: "Retry")])
    }

    @Test("Liking while the wishlist keys failed to load sends nothing and saves nothing")
    func likeWithoutKeys() async throws {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.keysLoaded = false
        let rig = self.make(fake)
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.toggles == 0)
        #expect(fake.startedToggles == 0)
        #expect(store.finds.isEmpty)
        let toast = try #require(toasts.current)
        #expect(toast.isError)
        #expect(toast.message == String(localized: "Couldn't load your Bandcamp wishlist."))
        fake.keysLoaded = true
        let retry = try #require(toast.actions.first)
        toasts.perform(retry, in: toast.id)
        await self.waitUntil { fake.wishlisted.contains("a42") && !controller.isBandcampPending(Self.track) }
        #expect(fake.collects == 1)
        #expect(store.finds.first?.liked == true)
    }

    @Test("An unreachable Bandcamp shows the reason with Retry instead of a Finds-only like")
    func unreachableHeart() async throws {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.isSignedIn = false
        fake.unreachableReason = "synthetic HTTP 429"
        let rig = self.make(fake)
        let controller = rig.controller
        let store = rig.store
        let toasts = rig.toasts
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(store.finds.isEmpty)
        #expect(fake.albumLoads == 0)
        let toast = try #require(toasts.current)
        #expect(toast.isError)
        #expect(toast.message.hasPrefix(String(localized: "Couldn't reach Bandcamp.")))
        #expect(toast.message.contains("synthetic HTTP 429"))
        #expect(toast.actions.map(\.title) == [String(localized: "Retry")])
    }

    @Test("An unreachable Bandcamp keeps the reason for the album page")
    func unreachableAlbumPage() async {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.isSignedIn = false
        fake.unreachableReason = "synthetic HTTP 429"
        let rig = self.make(fake)
        let controller = rig.controller
        let store = rig.store
        await controller.toggleBandcampAlbum(Self.album())?.value
        #expect(controller.bandcampFailure(for: Self.albumURL)?.contains("synthetic HTTP 429") == true)
        #expect(store.finds.isEmpty)
        #expect(fake.toggles == 0)
        #expect(!controller.isBandcampAlbumPending(Self.album()))
    }
}
