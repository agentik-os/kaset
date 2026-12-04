import Foundation
@testable import Kaset

@MainActor
final class FakeBandcampWishlist: BandcampWishlistServicing {
    var isSignedIn = true
    var unreachableReason: String?
    var keysLoaded = true
    var keysLoadWhenReady = false
    var wishlistedWhenReady: Set<String>?
    var collects = 0
    var uncollects = 0
    var wishlisted: Set<String> = []
    var owned: Set<String> = []
    var toggles = 0
    var startedToggles = 0
    var albumLoads = 0
    var failsAlbumLoads = false
    var albumLoadError: (any Error)?
    var toggleError: (any Error)?
    var readyWaits = 0
    var becomesSignedInWhenReady = false
    var holdsToggles = false
    private var heldToggles: [CheckedContinuation<Void, Never>] = []
    let album: BandcampAlbum

    init(album: BandcampAlbum) {
        self.album = album
    }

    func album(at _: URL) async throws -> BandcampAlbum {
        self.albumLoads += 1
        if let albumLoadError {
            throw albumLoadError
        }
        if self.failsAlbumLoads {
            throw BandcampError.badResponse(500)
        }
        return self.album
    }

    func waitUntilReady() async {
        self.readyWaits += 1
        if self.becomesSignedInWhenReady {
            self.isSignedIn = true
        }
        if self.keysLoadWhenReady {
            self.keysLoaded = true
        }
        if let wishlistedWhenReady {
            self.wishlisted = wishlistedWhenReady
            self.wishlistedWhenReady = nil
        }
    }

    func releaseHeldToggles() {
        self.holdsToggles = false
        let held = self.heldToggles
        self.heldToggles = []
        held.forEach { $0.resume() }
    }

    func isWishlisted(_ album: BandcampAlbum) -> Bool {
        album.tralbumKey.map(self.wishlisted.contains) ?? false
    }

    func owns(_ album: BandcampAlbum) -> Bool {
        album.tralbumKey.map(self.owned.contains) ?? false
    }

    func setWishlisted(_ wanted: Bool, album: BandcampAlbum) async throws {
        guard let key = album.tralbumKey else { return }
        self.startedToggles += 1
        if self.holdsToggles {
            await withCheckedContinuation { self.heldToggles.append($0) }
        }
        if let toggleError {
            throw toggleError
        }
        self.toggles += 1
        if wanted {
            self.collects += 1
            self.wishlisted.insert(key)
        } else {
            self.uncollects += 1
            self.wishlisted.remove(key)
        }
    }
}
