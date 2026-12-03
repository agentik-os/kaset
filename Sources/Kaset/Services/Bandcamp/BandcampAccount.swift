import Foundation
import Observation
import WebKit

@MainActor
@Observable
final class BandcampAccount {
    static let shared = BandcampAccount()

    enum State: Equatable {
        case unknown
        case signedOut
        case signedIn(BandcampFan)
    }

    private(set) var state: State = .unknown
    private(set) var wishlistKeys: Set<String> = []
    private(set) var collectionKeys: Set<String> = []
    private(set) var followingKeys: Set<String> = []
    private(set) var libraryRevision = 0

    var fan: BandcampFan? {
        if case let .signedIn(fan) = self.state {
            return fan
        }
        return nil
    }

    var isSignedIn: Bool {
        self.fan != nil
    }

    @ObservationIgnored let dataStore: WKWebsiteDataStore
    @ObservationIgnored private let client: BandcampClient
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    private let logger = DiagnosticsLogger.api

    private static let storeIdentifier = UUID(uuidString: "7B1C2D3E-4F50-4A61-8B72-C3D4E5F6A7B8") ?? UUID()
    static let sessionCookieNames: Set<String> = ["identity", "js_logged_in"]

    init(client: BandcampClient = .shared) {
        self.client = client
        self.dataStore = WKWebsiteDataStore(forIdentifier: Self.storeIdentifier)
    }

    func restore() {
        guard self.refreshTask == nil else { return }
        self.refreshTask = Task {
            await self.refresh()
            self.refreshTask = nil
        }
    }

    func refresh() async {
        let cookies = await self.dataStore.httpCookieStore.allCookies()
            .filter { $0.domain.hasSuffix("bandcamp.com") }
        guard cookies.contains(where: { Self.sessionCookieNames.contains($0.name) }) else {
            self.client.setCookieHeader(nil)
            self.state = .signedOut
            self.clearLibrary()
            return
        }
        self.client.setCookieHeader(HTTPCookie.requestHeaderFields(with: cookies)["Cookie"])
        do {
            guard let fan = try await self.client.currentFan() else {
                self.client.setCookieHeader(nil)
                self.state = .signedOut
                self.clearLibrary()
                return
            }
            self.state = .signedIn(fan)
            await self.reloadKeys(for: fan)
        } catch {
            self.logger.error("Bandcamp: could not read the signed-in fan: \(error.localizedDescription)")
            if self.state == .unknown {
                self.state = .signedOut
            }
        }
    }

    func signOut() async {
        let records = await self.dataStore.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        await self.dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: records)
        self.client.setCookieHeader(nil)
        self.state = .signedOut
        self.clearLibrary()
        BandcampForYouModel.shared.reset()
    }

    func isWishlisted(_ album: BandcampAlbum) -> Bool {
        album.tralbumKey.map(self.wishlistKeys.contains) ?? false
    }

    func owns(_ album: BandcampAlbum) -> Bool {
        album.isPurchased || (album.tralbumKey.map(self.collectionKeys.contains) ?? false)
    }

    func isFollowing(bandID: Int64?) -> Bool {
        bandID.map { self.followingKeys.contains("b\($0)") } ?? false
    }

    func toggleWishlist(_ album: BandcampAlbum) async throws {
        guard let fan, let key = album.tralbumKey else { throw BandcampError.notSignedIn }
        let add = !self.wishlistKeys.contains(key)
        try await self.client.setWishlisted(add, album: album, fanID: fan.id)
        if add {
            self.wishlistKeys.insert(key)
        } else {
            self.wishlistKeys.remove(key)
        }
        self.libraryRevision += 1
    }

    func toggleFollow(bandID: Int64, bandURL: URL) async throws {
        guard let fan else { throw BandcampError.notSignedIn }
        let key = "b\(bandID)"
        let follow = !self.followingKeys.contains(key)
        try await self.client.setFollowing(follow, bandID: bandID, bandURL: bandURL, fanID: fan.id)
        if follow {
            self.followingKeys.insert(key)
        } else {
            self.followingKeys.remove(key)
        }
        self.libraryRevision += 1
    }

    private func reloadKeys(for fan: BandcampFan) async {
        async let wishlist = try? self.client.allKeys(.wishlist, fanID: fan.id)
        async let collection = try? self.client.allKeys(.collection, fanID: fan.id)
        async let following = try? self.client.allKeys(.following, fanID: fan.id)
        let (wishlistKeys, collectionKeys, followingKeys) = await (wishlist, collection, following)
        self.wishlistKeys = wishlistKeys ?? []
        self.collectionKeys = collectionKeys ?? []
        self.followingKeys = (followingKeys ?? []).filter { $0.hasPrefix("b") }
        self.libraryRevision += 1
    }

    private func clearLibrary() {
        self.wishlistKeys = []
        self.collectionKeys = []
        self.followingKeys = []
        self.libraryRevision += 1
    }
}
