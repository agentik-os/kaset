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
    let apply: @MainActor () async throws -> Void
    let revert: @MainActor () async throws -> Void
    let failureMessage: String
}

enum DigLikeRemoteError: Error {
    case notApplied
}

@MainActor
@Observable
final class DiggingLikeController {
    static let shared = DiggingLikeController()

    let store: DiggingMemoryStore
    let toasts: UndoToastCenter
    let bandcamp: any BandcampWishlistServicing

    private(set) var albumCache: [URL: BandcampAlbum] = [:]
    private(set) var pendingAlbumURLs: Set<URL> = []

    @ObservationIgnored var onEdit: (@MainActor (UUID) -> Void)?

    init(
        store: DiggingMemoryStore = .shared,
        toasts: UndoToastCenter = .shared,
        bandcamp: any BandcampWishlistServicing = LiveBandcampWishlist()
    ) {
        self.store = store
        self.toasts = toasts
        self.bandcamp = bandcamp
    }

    func isLikedInMemory(_ candidate: DigCaptureCandidate?) -> Bool {
        guard let candidate else { return false }
        return self.store.find(matching: candidate)?.liked == true
    }

    @discardableResult
    func toggle(
        _ candidate: DigCaptureCandidate,
        isLiked: Bool,
        remote: DigLikeRemote?,
        likedMessage: String? = nil,
        unlikedMessage: String? = nil
    ) -> Task<Void, Never>? {
        let snapshot = self.store.find(matching: candidate)
        let findID: UUID
        if isLiked {
            guard let existing = snapshot else {
                self.showUnliked(message: unlikedMessage, findID: nil, snapshot: nil, remote: remote)
                return self.run(remote?.apply, failureMessage: remote?.failureMessage)
            }
            findID = existing.id
            self.store.update(findID) { $0.liked = false }
            self.showUnliked(message: unlikedMessage, findID: findID, snapshot: snapshot, remote: remote)
        } else {
            guard let result = self.store.capture(candidate, via: .like) else {
                self.toasts.showError(DiggingMemoryStore.StoreError.readOnly.localizedDescription)
                return nil
            }
            findID = result.findID
            self.store.update(findID) { $0.liked = true }
            let message = likedMessage ?? (remote == nil ? String(localized: "Saved to Finds as liked") : String(localized: "Liked and saved to Finds"))
            self.toasts.show(
                message,
                systemImage: "heart.fill",
                actions: [self.editAction(findID)],
                undo: { [weak self] in
                    self?.store.restore(findID, to: snapshot)
                    self?.run(remote?.revert, failureMessage: remote?.failureMessage)
                }
            )
        }
        HapticService.toggle()
        return self.run(remote?.apply, failureMessage: remote?.failureMessage)
    }

    func isBandcampLiked(_ track: BandcampTrack?) -> Bool {
        guard let track else { return false }
        if let albumURL = track.albumURL, self.bandcamp.isSignedIn, let album = self.albumCache[albumURL], self.bandcamp.isWishlisted(album) {
            return true
        }
        return self.isLikedInMemory(DigCaptureCandidateFactory.bandcampTrack(track))
    }

    func isBandcampPending(_ track: BandcampTrack?) -> Bool {
        guard let albumURL = track?.albumURL else { return false }
        return self.pendingAlbumURLs.contains(albumURL)
    }

    @discardableResult
    func toggleBandcamp(_ track: BandcampTrack, position: Double?) -> Task<Void, Never>? {
        let displayedLiked = self.isBandcampLiked(track)
        var candidate = DigCaptureCandidateFactory.bandcampTrack(track, position: position)
        guard let albumURL = track.albumURL, self.bandcamp.isSignedIn else {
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
            if let cached = self.albumCache[albumURL] {
                album = cached
            } else {
                do {
                    album = try await self.bandcamp.album(at: albumURL)
                    self.albumCache[albumURL] = album
                    if self.albumCache.count > 64, let stale = self.albumCache.keys.first(where: { $0 != albumURL }) {
                        self.albumCache.removeValue(forKey: stale)
                    }
                } catch {
                    self.toggle(candidate, isLiked: displayedLiked, remote: nil)
                    self.toasts.showError(String(localized: "Couldn't reach Bandcamp. The like was saved to Finds only."))
                    return
                }
            }
            candidate.subject.ids.bandcampTralbumKey = album.tralbumKey
            let wishlisted = self.bandcamp.isWishlisted(album)
            if self.bandcamp.owns(album) {
                await self.toggle(
                    candidate,
                    isLiked: displayedLiked,
                    remote: nil,
                    likedMessage: String(localized: "In your Bandcamp collection. Saved to Finds as liked.")
                )?.value
                return
            }
            let remote = self.wishlistRemote(album: album, add: !displayedLiked)
            switch (displayedLiked, wishlisted) {
            case (false, true):
                await self.toggle(
                    candidate,
                    isLiked: false,
                    remote: nil,
                    likedMessage: String(localized: "Already in your Bandcamp wishlist. Saved to Finds as liked.")
                )?.value
            case (false, false):
                await self.toggle(
                    candidate,
                    isLiked: false,
                    remote: remote,
                    likedMessage: String(localized: "Added to your Bandcamp wishlist and saved to Finds")
                )?.value
            case (true, true):
                await self.toggle(
                    candidate,
                    isLiked: true,
                    remote: remote,
                    unlikedMessage: String(localized: "Removed from your Bandcamp wishlist")
                )?.value
            case (true, false):
                await self.toggle(candidate, isLiked: true, remote: nil)?.value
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

    private func showUnliked(message: String?, findID: UUID?, snapshot: DigFind?, remote: DigLikeRemote?) {
        self.toasts.show(
            message ?? String(localized: "Like removed"),
            systemImage: "heart.slash",
            undo: { [weak self] in
                if let findID {
                    self?.store.restore(findID, to: snapshot)
                }
                self?.run(remote?.revert, failureMessage: remote?.failureMessage)
            }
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

    @discardableResult
    private func run(_ operation: (@MainActor () async throws -> Void)?, failureMessage: String?) -> Task<Void, Never>? {
        guard let operation else { return nil }
        let toasts = self.toasts
        return Task { @MainActor in
            do {
                try await operation()
            } catch {
                toasts.showError(failureMessage ?? String(localized: "Something went wrong."))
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
        let rate: @MainActor (LikeStatus) async throws -> Void = { status in
            let final: LikeStatus
            if playerService.currentTrack?.videoId == song.videoId, let task = playerService.rateCurrentTrack(status) {
                final = await task.value
            } else {
                final = await likeStatusManager.enqueueRating(song, status: status).value
            }
            guard final == status else { throw DigLikeRemoteError.notApplied }
        }
        return DigLikeRemote(
            apply: { try await rate(target) },
            revert: { try await rate(previous) },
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
