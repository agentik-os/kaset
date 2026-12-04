import Foundation
import Observation

@MainActor
protocol BandcampWishlistServicing: AnyObject {
    var isSignedIn: Bool { get }
    var unreachableReason: String? { get }
    var keysLoaded: Bool { get }
    func album(at url: URL) async throws -> BandcampAlbum
    func isWishlisted(_ album: BandcampAlbum) -> Bool
    func owns(_ album: BandcampAlbum) -> Bool
    func setWishlisted(_ wanted: Bool, album: BandcampAlbum) async throws
    func waitUntilReady() async
}

@MainActor
final class LiveBandcampWishlist: BandcampWishlistServicing {
    var isSignedIn: Bool {
        BandcampAccount.shared.isSignedIn
    }

    var unreachableReason: String? {
        BandcampAccount.shared.unreachableReason
    }

    var keysLoaded: Bool {
        BandcampAccount.shared.keysLoaded
    }

    func album(at url: URL) async throws -> BandcampAlbum {
        try await BandcampClient.shared.album(at: url, interactive: true)
    }

    func waitUntilReady() async {
        await BandcampAccount.shared.waitUntilReady()
    }

    func isWishlisted(_ album: BandcampAlbum) -> Bool {
        BandcampAccount.shared.isWishlisted(album)
    }

    func owns(_ album: BandcampAlbum) -> Bool {
        BandcampAccount.shared.owns(album)
    }

    func setWishlisted(_ wanted: Bool, album: BandcampAlbum) async throws {
        try await BandcampAccount.shared.setWishlisted(wanted, album: album)
    }
}

struct DigLikeRemote {
    let start: @MainActor () -> Task<Void, any Error>
    let revert: @MainActor () async throws -> Void
    let failureMessage: String

    init(
        start: @escaping @MainActor () -> Task<Void, any Error>,
        revert: @escaping @MainActor () async throws -> Void,
        failureMessage: String
    ) {
        self.start = start
        self.revert = revert
        self.failureMessage = failureMessage
    }

    init(
        apply: @escaping @MainActor () async throws -> Void,
        revert: @escaping @MainActor () async throws -> Void,
        failureMessage: String
    ) {
        self.init(start: { Task { @MainActor in try await apply() } }, revert: revert, failureMessage: failureMessage)
    }
}

enum DigLikeRemoteError: Error {
    case notApplied
}

struct DigLikeToasts {
    let pending: String
    let success: String
    let successImage: String
    var actions: [UndoToastCenter.Action] = []
    var failureKey: URL?
}

struct DigNowPlayingState {
    var activeSource: AppSource?
    var hasBandcampTrack = false
    var hasVideo = false
    var videoRoutes = false
    var musicEnabled = true
    var hasMusicTrack = false
}

@MainActor
final class DigLikeAttempt {
    var isUndone = false
    var applied = false
    var task: Task<Void, Never>?
}

@MainActor
@Observable
final class DiggingLikeController {
    static let shared = DiggingLikeController(albums: .shared)

    let store: DiggingMemoryStore
    let toasts: UndoToastCenter
    let bandcamp: any BandcampWishlistServicing
    let albums: DigBandcampAlbumCache
    let likeStatusManager: SongLikeStatusManager

    private(set) var pendingAlbumURLs: Set<URL> = []
    private(set) var pendingTralbumKeys: Set<String> = []
    private(set) var bandcampFailures: [URL: String] = [:]

    @ObservationIgnored private let logger = DiagnosticsLogger.api
    @ObservationIgnored private weak var nowPlayingMusic: PlayerService?
    @ObservationIgnored private weak var nowPlayingVideo: YouTubePlayerService?
    @ObservationIgnored private weak var nowPlayingArbiter: PlaybackArbiter?
    @ObservationIgnored var bandcampNowPlaying: @MainActor () -> (track: BandcampTrack, position: Double)? = {
        BandcampPlayerService.shared.currentTrack.map { ($0, BandcampPlayerService.shared.progress) }
    }

    @ObservationIgnored var isMusicEnabled: @MainActor () -> Bool = { SettingsManager.shared.appExperience.includesMusic }
    @ObservationIgnored var onEdit: (@MainActor (UUID) -> Void)?
    @ObservationIgnored private(set) var revertTask: Task<Void, Never>?

    init(
        store: DiggingMemoryStore = .shared,
        toasts: UndoToastCenter = .shared,
        bandcamp: any BandcampWishlistServicing = LiveBandcampWishlist(),
        albums: DigBandcampAlbumCache? = nil,
        likeStatusManager: SongLikeStatusManager = .shared
    ) {
        self.likeStatusManager = likeStatusManager
        self.store = store
        self.toasts = toasts
        self.bandcamp = bandcamp
        self.albums = albums ?? DigBandcampAlbumCache { url in
            try await bandcamp.album(at: url)
        }
    }

    static func likeHelp(service: AppSource?) -> String {
        switch service {
        case .music: String(localized: "Like on YouTube Music and save to Finds")
        case .video: String(localized: "Like on YouTube and save to Finds")
        case .bandcamp: String(localized: "Like: adds the release to your Bandcamp wishlist and saves it to Finds")
        case nil: String(localized: "Like: saves to Finds with where you heard it")
        }
    }

    func configureNowPlaying(playerService: PlayerService, youtubePlayer: YouTubePlayerService, arbiter: PlaybackArbiter) {
        self.nowPlayingMusic = playerService
        self.nowPlayingVideo = youtubePlayer
        self.nowPlayingArbiter = arbiter
    }

    static func likeSource(_ state: DigNowPlayingState) -> AppSource? {
        if state.activeSource == .bandcamp, state.hasBandcampTrack {
            return .bandcamp
        }
        if state.hasVideo, state.videoRoutes || !state.musicEnabled {
            return .video
        }
        if state.hasMusicTrack {
            return .music
        }
        if state.hasVideo {
            return .video
        }
        return state.hasBandcampTrack ? .bandcamp : nil
    }

    var nowPlayingSource: AppSource? {
        Self.likeSource(DigNowPlayingState(
            activeSource: self.nowPlayingArbiter?.activeSource,
            hasBandcampTrack: self.bandcampNowPlaying() != nil,
            hasVideo: self.nowPlayingVideo?.currentVideo != nil,
            videoRoutes: self.nowPlayingArbiter?.routesMediaKeysToVideo == true,
            musicEnabled: self.isMusicEnabled(),
            hasMusicTrack: self.nowPlayingMusic?.currentTrack != nil
        ))
    }

    private var hasPersonalYouTubeAccount: Bool {
        self.nowPlayingMusic?.canPerformAccountMutation ?? false
    }

    func isNowPlayingLiked(_ source: AppSource? = nil) -> Bool {
        switch source ?? self.nowPlayingSource {
        case .bandcamp:
            return self.isBandcampLiked(self.bandcampNowPlaying()?.track)
        case .video:
            guard let video = self.nowPlayingVideo else { return false }
            return self.isYouTubeLiked(youtubePlayer: video, hasPersonalAccount: self.hasPersonalYouTubeAccount)
        case .music:
            guard let music = self.nowPlayingMusic else { return false }
            return self.isMusicLiked(playerService: music)
        case nil:
            return false
        }
    }

    @discardableResult
    func toggleNowPlaying(_ source: AppSource? = nil) -> Task<Void, Never>? {
        switch source ?? self.nowPlayingSource {
        case .bandcamp:
            guard let playing = self.bandcampNowPlaying() else { return nil }
            return self.toggleBandcamp(playing.track, position: playing.position)
        case .video:
            guard let video = self.nowPlayingVideo else { return nil }
            return self.toggleYouTubeLike(youtubePlayer: video, hasPersonalAccount: self.hasPersonalYouTubeAccount)
        case .music:
            guard let music = self.nowPlayingMusic else { return nil }
            return self.toggleMusicLike(playerService: music)
        case nil:
            return nil
        }
    }

    @discardableResult
    func toggleActiveSource(fallback playerService: PlayerService?) -> Task<Void, Never>? {
        if self.nowPlayingSource != nil {
            return self.toggleNowPlaying()
        }
        guard let playerService else { return nil }
        return self.toggleMusicLike(playerService: playerService)
    }

    func isLikedInMemory(_ candidate: DigCaptureCandidate?) -> Bool {
        guard let candidate else { return false }
        return !self.likedFindIDs(for: candidate).isEmpty
    }

    func likedFindIDs(for candidate: DigCaptureCandidate) -> [UUID] {
        var ids: [UUID] = []
        if let find = self.store.find(matching: candidate), find.liked {
            ids.append(find.id)
        }
        if let videoId = candidate.container?.videoId {
            for id in self.store.likedFindIDs(likedOnVideoId: videoId) where !ids.contains(id) {
                ids.append(id)
            }
        }
        return ids
    }

    @discardableResult
    func toggle(
        _ candidate: DigCaptureCandidate,
        isLiked: Bool,
        remote: DigLikeRemote?,
        likedMessage: String? = nil,
        unlikedMessage: String? = nil
    ) -> Task<Void, Never>? {
        if isLiked {
            return self.unlike(self.likedFindIDs(for: candidate), remote: remote, message: unlikedMessage)
        }
        return self.like(candidate, remote: remote, message: likedMessage)
    }

    func isMusicLiked(playerService: PlayerService, tracklistProvider: NowPlayingTracklistProvider? = nil) -> Bool {
        if playerService.canPerformAccountMutation {
            return playerService.currentTrackLikeStatus == .like
        }
        return self.isLikedInMemory(DiggingNowPlaying.musicCandidate(playerService: playerService, tracklistProvider: tracklistProvider))
    }

    @discardableResult
    func toggleMusicLike(playerService: PlayerService, tracklistProvider: NowPlayingTracklistProvider? = nil) -> Task<Void, Never>? {
        guard let song = playerService.currentTrack,
              let candidate = DiggingNowPlaying.musicCandidate(playerService: playerService, tracklistProvider: tracklistProvider)
        else { return nil }
        let remote: DigLikeRemote? = playerService.canPerformAccountMutation
            ? .youtubeMusic(song: song, playerService: playerService)
            : nil
        return self.toggle(candidate, isLiked: self.isMusicLiked(playerService: playerService, tracklistProvider: tracklistProvider), remote: remote)
    }

    func isYouTubeLiked(youtubePlayer: YouTubePlayerService, hasPersonalAccount: Bool) -> Bool {
        if hasPersonalAccount {
            return youtubePlayer.currentRating == .like
        }
        return self.isLikedInMemory(DiggingNowPlaying.youtubeCandidate(youtubePlayer: youtubePlayer))
    }

    @discardableResult
    func toggleYouTubeLike(youtubePlayer: YouTubePlayerService, hasPersonalAccount: Bool) -> Task<Void, Never>? {
        guard let video = youtubePlayer.currentVideo,
              let candidate = DiggingNowPlaying.youtubeCandidate(youtubePlayer: youtubePlayer)
        else { return nil }
        let remote: DigLikeRemote? = hasPersonalAccount ? .youtube(videoId: video.videoId, youtubePlayer: youtubePlayer) : nil
        return self.toggle(candidate, isLiked: self.isYouTubeLiked(youtubePlayer: youtubePlayer, hasPersonalAccount: hasPersonalAccount), remote: remote)
    }

    func isMusicItemLiked(_ item: HomeSectionItem, hasPersonalAccount: Bool) -> Bool {
        switch item {
        case let .song(song):
            if hasPersonalAccount {
                return self.likeStatusManager.isLiked(song)
            }
            return self.isLikedInMemory(DigCaptureCandidateFactory.song(song))
        case let .album(album):
            return self.isLikedInMemory(DigCaptureCandidateFactory.album(album))
        case let .playlist(playlist):
            return self.isLikedInMemory(DigCaptureCandidateFactory.musicPlaylist(playlist))
        case .artist:
            return false
        }
    }

    @discardableResult
    func toggleMusicItem(_ item: HomeSectionItem, hasPersonalAccount: Bool) -> Task<Void, Never>? {
        let isLiked = self.isMusicItemLiked(item, hasPersonalAccount: hasPersonalAccount)
        switch item {
        case let .song(song):
            let remote: DigLikeRemote? = hasPersonalAccount
                ? .youtubeMusicSong(song, isLiked: isLiked, likeStatusManager: self.likeStatusManager)
                : nil
            return self.toggle(DigCaptureCandidateFactory.song(song), isLiked: isLiked, remote: remote)
        case let .album(album):
            return self.toggle(DigCaptureCandidateFactory.album(album), isLiked: isLiked, remote: nil)
        case let .playlist(playlist):
            return self.toggle(DigCaptureCandidateFactory.musicPlaylist(playlist), isLiked: isLiked, remote: nil)
        case .artist:
            return nil
        }
    }

    func isYouTubeVideoLiked(_ video: YouTubeVideo, hasPersonalAccount: Bool) -> Bool {
        if hasPersonalAccount, let player = self.nowPlayingVideo, player.currentVideo?.videoId == video.videoId {
            return player.currentRating == .like
        }
        return self.isLikedInMemory(DigCaptureCandidateFactory.youtubeVideo(video))
    }

    @discardableResult
    func toggleYouTubeVideo(_ video: YouTubeVideo, hasPersonalAccount: Bool) -> Task<Void, Never>? {
        let isLiked = self.isYouTubeVideoLiked(video, hasPersonalAccount: hasPersonalAccount)
        let remote: DigLikeRemote? = if hasPersonalAccount, let player = self.nowPlayingVideo {
            .youtube(videoId: video.videoId, youtubePlayer: player, isLiked: isLiked)
        } else {
            nil
        }
        return self.toggle(DigCaptureCandidateFactory.youtubeVideo(video), isLiked: isLiked, remote: remote)
    }

    func isYouTubePlaylistLiked(_ playlist: YouTubePlaylist) -> Bool {
        self.isLikedInMemory(DigCaptureCandidateFactory.youtubePlaylist(playlist))
    }

    @discardableResult
    func toggleYouTubePlaylist(_ playlist: YouTubePlaylist) -> Task<Void, Never>? {
        self.toggle(
            DigCaptureCandidateFactory.youtubePlaylist(playlist),
            isLiked: self.isYouTubePlaylistLiked(playlist),
            remote: nil
        )
    }

    func isBandcampLiked(_ track: BandcampTrack?) -> Bool {
        guard let track else { return false }
        if self.isLikedInMemory(DigCaptureCandidateFactory.bandcampTrack(track)) {
            return true
        }
        guard let albumURL = track.albumURL, self.bandcamp.isSignedIn,
              let album = self.albums.cachedAlbum(for: albumURL), self.bandcamp.isWishlisted(album)
        else { return false }
        return self.likedTrackFinds(inRelease: albumURL, excluding: []).isEmpty
    }

    func isBandcampPending(_ track: BandcampTrack?) -> Bool {
        guard let albumURL = track?.albumURL else { return false }
        return self.pendingAlbumURLs.contains(DigBandcampAlbumCache.key(for: albumURL))
    }

    @discardableResult
    func toggleBandcamp(_ track: BandcampTrack, position: Double?) -> Task<Void, Never>? {
        self.toggleBandcampRelease(
            albumURL: track.albumURL,
            candidate: DigCaptureCandidateFactory.bandcampTrack(track, position: position),
            displayedLiked: self.isBandcampLiked(track),
            retry: { [weak self] in self?.toggleBandcamp(track, position: position) }
        )
    }

    func isBandcampReleaseLiked(_ item: BandcampItem) -> Bool {
        guard item.kind.isRelease else { return false }
        if !self.store.likedFinds(inBandcampRelease: item.url).isEmpty {
            return true
        }
        guard self.bandcamp.isSignedIn, let album = self.albums.cachedAlbum(for: item.url) else { return false }
        return self.bandcamp.isWishlisted(album)
    }

    func isBandcampReleasePending(_ item: BandcampItem) -> Bool {
        self.pendingAlbumURLs.contains(DigBandcampAlbumCache.key(for: item.url))
    }

    @discardableResult
    func toggleBandcampRelease(_ item: BandcampItem) -> Task<Void, Never>? {
        guard item.kind.isRelease else { return nil }
        return self.toggleBandcampRelease(
            albumURL: item.url,
            candidate: DigCaptureCandidateFactory.bandcampItem(item),
            displayedLiked: self.isBandcampReleaseLiked(item),
            retry: { [weak self] in self?.toggleBandcampRelease(item) }
        )
    }

    func isBandcampAlbumPending(_ album: BandcampAlbum) -> Bool {
        if self.pendingAlbumURLs.contains(DigBandcampAlbumCache.key(for: album.url)) {
            return true
        }
        return album.tralbumKey.map(self.pendingTralbumKeys.contains) ?? false
    }

    func bandcampFailure(for url: URL) -> String? {
        self.bandcampFailures[DigBandcampAlbumCache.key(for: url)]
    }

    @discardableResult
    func toggleBandcampAlbum(_ album: BandcampAlbum) -> Task<Void, Never>? {
        let urlKey = DigBandcampAlbumCache.key(for: album.url)
        guard let tralbumKey = album.tralbumKey, !self.isBandcampAlbumPending(album) else { return nil }
        self.albums.remember(album)
        self.pendingAlbumURLs.insert(urlKey)
        self.pendingTralbumKeys.insert(tralbumKey)
        self.bandcampFailures[urlKey] = nil
        let retry: @MainActor () -> Void = { [weak self] in self?.toggleBandcampAlbum(album) }
        let add = !self.bandcamp.isWishlisted(album)
        return Task { [weak self] in
            guard let self else { return }
            defer {
                self.pendingAlbumURLs.remove(urlKey)
                self.pendingTralbumKeys.remove(tralbumKey)
            }
            await self.bandcamp.waitUntilReady()
            guard self.bandcampAccountIsUsable(key: urlKey, retry: retry, requiresSignIn: true) else { return }
            guard self.bandcamp.isWishlisted(album) != add else {
                self.rememberBandcampWishlist(album, wishlisted: add)
                self.toasts.show(
                    add
                        ? String(localized: "Already in your Bandcamp wishlist. Saved to Finds as liked.")
                        : String(localized: "Removed from your Bandcamp wishlist"),
                    systemImage: add ? "heart.fill" : "heart.slash"
                )
                return
            }
            await self.apply(
                self.wishlistRemote(album: album, add: add),
                toasts: DigLikeToasts(
                    pending: add ? String(localized: "Adding…") : String(localized: "Removing…"),
                    success: add
                        ? String(localized: "Added to your Bandcamp wishlist and saved to Finds")
                        : String(localized: "Removed from your Bandcamp wishlist"),
                    successImage: add ? "heart.fill" : "heart.slash",
                    failureKey: urlKey
                ),
                onApplied: { [weak self] in self?.rememberBandcampWishlist(album, wishlisted: add) },
                rollback: { [weak self] applied in
                    if applied {
                        self?.rememberBandcampWishlist(album, wishlisted: !add)
                    }
                },
                retry: retry
            ).value
        }
    }

    private func bandcampAccountIsUsable(key: URL, retry: @escaping @MainActor () -> Void, requiresSignIn: Bool) -> Bool {
        if let reason = self.bandcamp.unreachableReason {
            self.fail(String(localized: "Couldn't reach Bandcamp."), error: BandcampError.rejected(reason), key: key, retry: retry)
            return false
        }
        guard self.bandcamp.isSignedIn else {
            if requiresSignIn {
                self.fail(String(localized: "Couldn't update your Bandcamp wishlist."), error: BandcampError.notSignedIn, key: key, retry: retry)
            }
            return !requiresSignIn
        }
        guard self.bandcamp.keysLoaded else {
            self.fail(String(localized: "Couldn't load your Bandcamp wishlist."), error: DigLikeRemoteError.notApplied, key: key, retry: retry)
            return false
        }
        return true
    }

    private func toggleBandcampRelease(
        albumURL: URL?,
        candidate initialCandidate: DigCaptureCandidate,
        displayedLiked: Bool,
        retry: @escaping @MainActor () -> Void
    ) -> Task<Void, Never>? {
        var candidate = initialCandidate
        guard let albumURL else {
            return self.toggle(candidate, isLiked: displayedLiked, remote: nil)
        }
        let urlKey = DigBandcampAlbumCache.key(for: albumURL)
        guard !self.pendingAlbumURLs.contains(urlKey) else { return nil }
        self.pendingAlbumURLs.insert(urlKey)
        return Task { [weak self] in
            guard let self else { return }
            defer { self.pendingAlbumURLs.remove(urlKey) }
            await self.bandcamp.waitUntilReady()
            guard self.bandcampAccountIsUsable(key: urlKey, retry: retry, requiresSignIn: false) else { return }
            guard self.bandcamp.isSignedIn else {
                await self.toggle(
                    candidate,
                    isLiked: displayedLiked,
                    remote: nil,
                    likedMessage: String(localized: "Saved to Finds as liked. Sign in to Bandcamp to fill your wishlist.")
                )?.value
                return
            }
            self.bandcampFailures[urlKey] = nil
            let album: BandcampAlbum
            do {
                album = try await BandcampRequestLimiter.$isInteractive.withValue(true) {
                    try await self.albums.album(at: urlKey, bypassingCooldown: true)
                }
            } catch {
                self.fail(String(localized: "Couldn't reach Bandcamp."), error: error, key: urlKey, retry: retry)
                return
            }
            guard let tralbumKey = album.tralbumKey else {
                self.fail(String(localized: "Couldn't reach Bandcamp."), error: BandcampError.parse(String(localized: "album page")), key: urlKey, retry: retry)
                return
            }
            guard !self.pendingTralbumKeys.contains(tralbumKey) else { return }
            self.pendingTralbumKeys.insert(tralbumKey)
            defer { self.pendingTralbumKeys.remove(tralbumKey) }
            candidate.subject.ids.bandcampTralbumKey = tralbumKey
            if self.bandcamp.owns(album) {
                await self.toggle(
                    candidate,
                    isLiked: displayedLiked,
                    remote: nil,
                    likedMessage: String(localized: "In your Bandcamp collection. Saved to Finds as liked.")
                )?.value
                return
            }
            let wishlisted = self.bandcamp.isWishlisted(album)
            guard displayedLiked else {
                if wishlisted {
                    await self.like(
                        candidate,
                        remote: nil,
                        message: String(localized: "Already in your Bandcamp wishlist. Saved to Finds as liked.")
                    )?.value
                } else {
                    await self.like(
                        candidate,
                        remote: self.wishlistRemote(album: album, add: true),
                        message: String(localized: "Added to your Bandcamp wishlist and saved to Finds"),
                        failureKey: urlKey,
                        retry: retry
                    )?.value
                }
                return
            }
            let trackLikes = self.likedFindIDs(for: candidate)
            if wishlisted, !self.likedTrackFinds(inRelease: albumURL, excluding: Set(trackLikes)).isEmpty {
                await self.unlike(
                    trackLikes,
                    remote: nil,
                    message: String(localized: "Like removed. The release stays in your Bandcamp wishlist for your other liked tracks.")
                )?.value
                return
            }
            let releaseLikes = self.store.likedFinds(inBandcampRelease: albumURL)
                .filter { $0.subject.kind == .release && !trackLikes.contains($0.id) }
                .map(\.id)
            await self.unlike(
                trackLikes + releaseLikes,
                remote: wishlisted ? self.wishlistRemote(album: album, add: false) : nil,
                message: wishlisted ? String(localized: "Removed from your Bandcamp wishlist") : nil,
                failureKey: urlKey,
                retry: retry
            )?.value
        }
    }

    private func fail(_ base: String, error: any Error, key: URL?, retry: @escaping @MainActor () -> Void) {
        self.logger.error("Digging like: \(base) \(error.localizedDescription)")
        let text = Self.failureText(base, error: error)
        if let key {
            self.bandcampFailures[key] = text
        }
        self.toasts.showError(text, actions: [Self.retryAction(retry)])
    }

    static func failureText(_ base: String, error: any Error) -> String {
        switch error {
        case is DigLikeRemoteError, is CancellationError:
            return base
        default:
            let reason = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            return reason.isEmpty ? base : "\(base) \(reason)"
        }
    }

    private static func retryAction(_ retry: @escaping @MainActor () -> Void) -> UndoToastCenter.Action {
        UndoToastCenter.Action(title: String(localized: "Retry"), perform: retry)
    }

    func rememberBandcampWishlist(_ album: BandcampAlbum, wishlisted: Bool) {
        if wishlisted {
            guard let result = self.store.capture(DigCaptureCandidateFactory.bandcampAlbum(album), via: .like) else { return }
            self.store.update(result.findID) { $0.liked = true }
        } else {
            for find in self.store.likedFinds(inBandcampRelease: album.url) where find.subject.kind == .release {
                self.store.update(find.id) { $0.liked = false }
            }
        }
    }

    private func likedTrackFinds(inRelease albumURL: URL, excluding excluded: Set<UUID>) -> [DigFind] {
        self.store.likedFinds(inBandcampRelease: albumURL).filter { $0.subject.kind != .release && !excluded.contains($0.id) }
    }

    @discardableResult
    private func like(
        _ candidate: DigCaptureCandidate,
        remote: DigLikeRemote?,
        message: String?,
        failureKey: URL? = nil,
        retry: (@MainActor () -> Void)? = nil
    ) -> Task<Void, Never>? {
        let snapshot = self.store.find(matching: candidate)
        guard let result = self.store.capture(candidate, via: .like) else {
            self.toasts.showError(DiggingMemoryStore.StoreError.readOnly.localizedDescription)
            return nil
        }
        let findID = result.findID
        let previous = snapshot?.id == findID ? snapshot : nil
        self.store.update(findID) { $0.liked = true }
        HapticService.toggle()
        let store = self.store
        guard let remote else {
            self.toasts.show(
                message ?? String(localized: "Saved to Finds as liked"),
                systemImage: "heart.fill",
                actions: [self.editAction(findID)],
                undo: { store.restore(findID, to: previous) }
            )
            return nil
        }
        return self.apply(
            remote,
            toasts: DigLikeToasts(
                pending: String(localized: "Adding…"),
                success: message ?? String(localized: "Liked and saved to Finds"),
                successImage: "heart.fill",
                actions: [self.editAction(findID)],
                failureKey: failureKey
            ),
            rollback: { _ in store.restore(findID, to: previous) },
            retry: retry ?? { [weak self] in
                self?.like(candidate, remote: remote, message: message, failureKey: failureKey)
            }
        )
    }

    @discardableResult
    private func unlike(
        _ findIDs: [UUID],
        remote: DigLikeRemote?,
        message: String?,
        failureKey: URL? = nil,
        retry: (@MainActor () -> Void)? = nil
    ) -> Task<Void, Never>? {
        let snapshots = findIDs.compactMap(self.store.find(id:))
        for id in findIDs {
            self.store.update(id) { $0.liked = false }
        }
        HapticService.toggle()
        let store = self.store
        let restore: @MainActor () -> Void = {
            for snapshot in snapshots {
                store.restore(snapshot.id, to: snapshot)
            }
        }
        guard let remote else {
            self.toasts.show(message ?? String(localized: "Like removed"), systemImage: "heart.slash", undo: restore)
            return nil
        }
        return self.apply(
            remote,
            toasts: DigLikeToasts(
                pending: String(localized: "Removing…"),
                success: message ?? String(localized: "Like removed"),
                successImage: "heart.slash",
                failureKey: failureKey
            ),
            rollback: { _ in restore() },
            retry: retry ?? { [weak self] in
                self?.unlike(findIDs, remote: remote, message: message, failureKey: failureKey)
            }
        )
    }

    private func apply(
        _ remote: DigLikeRemote,
        toasts plan: DigLikeToasts,
        onApplied: (@MainActor () -> Void)? = nil,
        rollback: @escaping @MainActor (_ applied: Bool) -> Void,
        retry: @escaping @MainActor () -> Void
    ) -> Task<Void, Never> {
        let attempt = DigLikeAttempt()
        let undo: @MainActor () -> Void = { [weak self] in
            attempt.isUndone = true
            rollback(attempt.applied)
            self?.revert(remote, after: attempt)
        }
        let operation = remote.start()
        let task = Task { @MainActor [weak self] in
            do {
                try await operation.value
                attempt.applied = true
                guard !attempt.isUndone, let self else { return }
                onApplied?()
                self.toasts.show(plan.success, systemImage: plan.successImage, actions: plan.actions, undo: undo)
            } catch {
                guard !attempt.isUndone, let self else { return }
                rollback(false)
                self.fail(remote.failureMessage, error: error, key: plan.failureKey, retry: retry)
            }
        }
        attempt.task = task
        self.toasts.showPending(plan.pending, undo: undo)
        return task
    }

    private func revert(_ remote: DigLikeRemote, after attempt: DigLikeAttempt) {
        let toasts = self.toasts
        self.revertTask = Task { @MainActor in
            await attempt.task?.value
            guard attempt.applied else { return }
            do {
                try await remote.revert()
            } catch {
                toasts.showError(Self.failureText(remote.failureMessage, error: error))
            }
        }
    }

    private func wishlistRemote(album: BandcampAlbum, add: Bool) -> DigLikeRemote {
        let bandcamp = self.bandcamp
        return DigLikeRemote(
            apply: { try await bandcamp.setWishlisted(add, album: album) },
            revert: { try await bandcamp.setWishlisted(!add, album: album) },
            failureMessage: String(localized: "Couldn't update your Bandcamp wishlist.")
        )
    }

    private func editAction(_ findID: UUID) -> UndoToastCenter.Action {
        UndoToastCenter.Action(title: String(localized: "Add why…")) { [weak self] in
            if let onEdit = self?.onEdit {
                onEdit(findID)
            } else {
                DiggingCaptureController.shared.openEditor(findID)
            }
        }
    }
}

extension DigLikeRemote {
    @MainActor
    static func youtubeMusicSong(_ song: Song, isLiked: Bool, likeStatusManager: SongLikeStatusManager = .shared) -> DigLikeRemote {
        let target: LikeStatus = isLiked ? .indifferent : .like
        let previous: LikeStatus = isLiked ? .like : .indifferent
        let rate: @MainActor (LikeStatus) -> Task<Void, any Error> = { status in
            let pending = likeStatusManager.enqueueRating(song, status: status)
            return Task { @MainActor in
                guard await pending.value == status else { throw DigLikeRemoteError.notApplied }
            }
        }
        return DigLikeRemote(
            start: { rate(target) },
            revert: { try await rate(previous).value },
            failureMessage: String(localized: "Couldn't update your like on YouTube Music.")
        )
    }

    @MainActor
    static func youtubeMusic(song: Song, playerService: PlayerService, likeStatusManager: SongLikeStatusManager = .shared) -> DigLikeRemote {
        let previous = playerService.currentTrack?.videoId == song.videoId
            ? playerService.currentTrackLikeStatus
            : likeStatusManager.status(for: song.videoId) ?? .indifferent
        let target: LikeStatus = previous == .like ? .indifferent : .like
        let rate: @MainActor (LikeStatus) -> Task<Void, any Error> = { status in
            let pending: Task<LikeStatus, Never> = if playerService.currentTrack?.videoId == song.videoId,
                                                      let task = playerService.rateCurrentTrack(status)
            {
                task
            } else {
                likeStatusManager.enqueueRating(song, status: status)
            }
            return Task { @MainActor in
                guard await pending.value == status else { throw DigLikeRemoteError.notApplied }
            }
        }
        return DigLikeRemote(
            start: { rate(target) },
            revert: { try await rate(previous).value },
            failureMessage: String(localized: "Couldn't update your like on YouTube Music.")
        )
    }

    @MainActor
    static func youtube(videoId: String, youtubePlayer: YouTubePlayerService, isLiked: Bool) -> DigLikeRemote {
        let previous: YouTubeRating = youtubePlayer.currentVideo?.videoId == videoId
            ? youtubePlayer.currentRating
            : (isLiked ? .like : .none)
        let target: YouTubeRating = isLiked ? .none : .like
        return DigLikeRemote(
            apply: { try await youtubePlayer.setRating(target, forVideoId: videoId) },
            revert: { try await youtubePlayer.setRating(previous, forVideoId: videoId) },
            failureMessage: String(localized: "Couldn't update your like on YouTube.")
        )
    }

    @MainActor
    static func youtube(videoId: String, youtubePlayer: YouTubePlayerService) -> DigLikeRemote {
        let previous = youtubePlayer.currentVideo?.videoId == videoId ? youtubePlayer.currentRating : YouTubeRating.none
        let target: YouTubeRating = previous == .like ? .none : .like
        return DigLikeRemote(
            apply: { try await youtubePlayer.setRating(target, forVideoId: videoId) },
            revert: { try await youtubePlayer.setRating(previous, forVideoId: videoId) },
            failureMessage: String(localized: "Couldn't update your like on YouTube.")
        )
    }
}
