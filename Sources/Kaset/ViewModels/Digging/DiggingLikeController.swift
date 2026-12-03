import Foundation
import Observation

@MainActor
protocol BandcampWishlistServicing: AnyObject {
    var isSignedIn: Bool { get }
    func album(at url: URL) async throws -> BandcampAlbum
    func isWishlisted(_ album: BandcampAlbum) -> Bool
    func owns(_ album: BandcampAlbum) -> Bool
    func toggleWishlist(_ album: BandcampAlbum) async throws
}

@MainActor
final class LiveBandcampWishlist: BandcampWishlistServicing {
    var isSignedIn: Bool {
        BandcampAccount.shared.isSignedIn
    }

    func album(at url: URL) async throws -> BandcampAlbum {
        try await BandcampClient.shared.album(at: url)
    }

    func isWishlisted(_ album: BandcampAlbum) -> Bool {
        BandcampAccount.shared.isWishlisted(album)
    }

    func owns(_ album: BandcampAlbum) -> Bool {
        BandcampAccount.shared.owns(album)
    }

    func toggleWishlist(_ album: BandcampAlbum) async throws {
        try await BandcampAccount.shared.toggleWishlist(album)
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

@MainActor
@Observable
final class DiggingLikeController {
    static let shared = DiggingLikeController(albums: .shared)

    let store: DiggingMemoryStore
    let toasts: UndoToastCenter
    let bandcamp: any BandcampWishlistServicing
    let albums: DigBandcampAlbumCache

    private(set) var pendingAlbumURLs: Set<URL> = []

    @ObservationIgnored var onEdit: (@MainActor (UUID) -> Void)?
    @ObservationIgnored private(set) var revertTask: Task<Void, Never>?

    init(
        store: DiggingMemoryStore = .shared,
        toasts: UndoToastCenter = .shared,
        bandcamp: any BandcampWishlistServicing = LiveBandcampWishlist(),
        albums: DigBandcampAlbumCache? = nil
    ) {
        self.store = store
        self.toasts = toasts
        self.bandcamp = bandcamp
        self.albums = albums ?? DigBandcampAlbumCache { url in
            try await bandcamp.album(at: url)
        }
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
        return self.pendingAlbumURLs.contains(albumURL)
    }

    @discardableResult
    func toggleBandcamp(_ track: BandcampTrack, position: Double?) -> Task<Void, Never>? {
        self.toggleBandcampRelease(
            albumURL: track.albumURL,
            candidate: DigCaptureCandidateFactory.bandcampTrack(track, position: position),
            displayedLiked: self.isBandcampLiked(track)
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
        self.pendingAlbumURLs.contains(item.url)
    }

    @discardableResult
    func toggleBandcampRelease(_ item: BandcampItem) -> Task<Void, Never>? {
        guard item.kind.isRelease else { return nil }
        return self.toggleBandcampRelease(
            albumURL: item.url,
            candidate: DigCaptureCandidateFactory.bandcampItem(item),
            displayedLiked: self.isBandcampReleaseLiked(item)
        )
    }

    private func toggleBandcampRelease(
        albumURL: URL?,
        candidate initialCandidate: DigCaptureCandidate,
        displayedLiked: Bool
    ) -> Task<Void, Never>? {
        var candidate = initialCandidate
        guard let albumURL, self.bandcamp.isSignedIn else {
            return self.toggle(
                candidate,
                isLiked: displayedLiked,
                remote: nil,
                likedMessage: String(localized: "Saved to Finds as liked. Sign in to Bandcamp to fill your wishlist.")
            )
        }
        guard !self.pendingAlbumURLs.contains(albumURL) else { return nil }
        self.pendingAlbumURLs.insert(albumURL)
        return Task { [weak self] in
            guard let self else { return }
            defer { self.pendingAlbumURLs.remove(albumURL) }
            let album: BandcampAlbum
            do {
                album = try await self.albums.album(at: albumURL)
            } catch {
                await self.toggle(
                    candidate,
                    isLiked: displayedLiked,
                    remote: nil,
                    likedMessage: String(localized: "Couldn't reach Bandcamp. The like was saved to Finds only."),
                    unlikedMessage: String(localized: "Couldn't reach Bandcamp. The like was removed from Finds only.")
                )?.value
                return
            }
            candidate.subject.ids.bandcampTralbumKey = album.tralbumKey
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
                        message: String(localized: "Added to your Bandcamp wishlist and saved to Finds")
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
                message: wishlisted ? String(localized: "Removed from your Bandcamp wishlist") : nil
            )?.value
        }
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
    private func like(_ candidate: DigCaptureCandidate, remote: DigLikeRemote?, message: String?) -> Task<Void, Never>? {
        let snapshot = self.store.find(matching: candidate)
        guard let result = self.store.capture(candidate, via: .like) else {
            self.toasts.showError(DiggingMemoryStore.StoreError.readOnly.localizedDescription)
            return nil
        }
        let findID = result.findID
        let previous = snapshot?.id == findID ? snapshot : nil
        self.store.update(findID) { $0.liked = true }
        HapticService.toggle()
        let applyTask = self.start(remote)
        self.toasts.show(
            message ?? (remote == nil ? String(localized: "Saved to Finds as liked") : String(localized: "Liked and saved to Finds")),
            systemImage: "heart.fill",
            actions: [self.editAction(findID)],
            undo: { [weak self] in
                self?.store.restore(findID, to: previous)
                self?.revert(remote, after: applyTask)
            }
        )
        return applyTask
    }

    @discardableResult
    private func unlike(_ findIDs: [UUID], remote: DigLikeRemote?, message: String?) -> Task<Void, Never>? {
        let snapshots = findIDs.compactMap(self.store.find(id:))
        for id in findIDs {
            self.store.update(id) { $0.liked = false }
        }
        HapticService.toggle()
        let applyTask = self.start(remote)
        self.toasts.show(
            message ?? String(localized: "Like removed"),
            systemImage: "heart.slash",
            undo: { [weak self] in
                for snapshot in snapshots {
                    self?.store.restore(snapshot.id, to: snapshot)
                }
                self?.revert(remote, after: applyTask)
            }
        )
        return applyTask
    }

    private func revert(_ remote: DigLikeRemote?, after applyTask: Task<Void, Never>?) {
        guard let remote else { return }
        let toasts = self.toasts
        self.revertTask = Task { @MainActor in
            await applyTask?.value
            do {
                try await remote.revert()
            } catch {
                toasts.showError(remote.failureMessage)
            }
        }
    }

    private func wishlistRemote(album: BandcampAlbum, add: Bool) -> DigLikeRemote {
        let bandcamp = self.bandcamp
        let setWishlisted: @MainActor (Bool) async throws -> Void = { wanted in
            guard bandcamp.isWishlisted(album) != wanted else { return }
            try await bandcamp.toggleWishlist(album)
        }
        return DigLikeRemote(
            apply: { try await setWishlisted(add) },
            revert: { try await setWishlisted(!add) },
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

    private func start(_ remote: DigLikeRemote?) -> Task<Void, Never>? {
        guard let remote else { return nil }
        let toasts = self.toasts
        let operation = remote.start()
        return Task { @MainActor in
            do {
                try await operation.value
            } catch {
                toasts.showError(remote.failureMessage)
            }
        }
    }
}

extension DigLikeRemote {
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
