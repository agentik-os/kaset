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
        case unreachable(String)
    }

    private(set) var state: State = .unknown
    private(set) var wishlistKeys: Set<String> = []
    private(set) var collectionKeys: Set<String> = []
    private(set) var followingKeys: Set<String> = []
    private(set) var libraryRevision = 0
    private(set) var keysLoaded = false

    var fan: BandcampFan? {
        if case let .signedIn(fan) = self.state {
            return fan
        }
        return nil
    }

    var isSignedIn: Bool {
        self.fan != nil
    }

    var unreachableReason: String? {
        if case let .unreachable(reason) = self.state {
            return reason
        }
        return nil
    }

    var dataStore: WKWebsiteDataStore {
        if let storedDataStore {
            return storedDataStore
        }
        let store = WKWebsiteDataStore(forIdentifier: Self.storeIdentifier)
        self.storedDataStore = store
        return store
    }

    @ObservationIgnored private var storedDataStore: WKWebsiteDataStore?
    @ObservationIgnored private let client: BandcampClient
    @ObservationIgnored private let cookieSource: (@MainActor () async -> [HTTPCookie])?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var keysTask: Task<Void, Never>?
    @ObservationIgnored private var wishlistEditsDuringReload: [String: Bool] = [:]
    @ObservationIgnored private var followingEditsDuringReload: [String: Bool] = [:]
    @ObservationIgnored private let logger = DiagnosticsLogger.api

    private static let storeIdentifier = UUID(uuidString: "7B1C2D3E-4F50-4A61-8B72-C3D4E5F6A7B8") ?? UUID()
    static let sessionCookieNames: Set<String> = ["identity", "js_logged_in"]

    init(client: BandcampClient = .shared, cookieSource: (@MainActor () async -> [HTTPCookie])? = nil) {
        self.client = client
        self.cookieSource = cookieSource
    }

    func restore() {
        guard self.refreshTask == nil else { return }
        self.refreshTask = Task {
            await self.refresh()
            self.refreshTask = nil
        }
    }

    func waitUntilReady() async {
        if self.state == .unknown || self.unreachableReason != nil {
            self.restore()
        }
        if let refreshTask {
            await refreshTask.value
        }
        if let keysTask {
            await keysTask.value
        }
        if let fan, !self.keysLoaded {
            await self.reloadKeys(for: fan)
        }
    }

    func refresh() async {
        let cookies = await self.bandcampCookies()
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
            if !self.isSignedIn {
                self.state = .unreachable(error.localizedDescription)
            }
        }
    }

    func signOut() async {
        let records = await self.dataStore.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        await self.dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: records)
        self.client.setCookieHeader(nil)
        self.state = .signedOut
        self.clearLibrary()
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
        await self.waitUntilReady()
        guard self.fan != nil, album.tralbumKey != nil else { throw BandcampError.notSignedIn }
        guard self.keysLoaded else { throw BandcampError.wishlistUnavailable }
        try await self.setWishlisted(!self.isWishlisted(album), album: album)
    }

    func setWishlisted(_ wanted: Bool, album: BandcampAlbum) async throws {
        await self.waitUntilReady()
        guard let fan, let key = album.tralbumKey else { throw BandcampError.notSignedIn }
        await self.syncCookies()
        do {
            try await self.client.setWishlisted(wanted, album: album, fanID: fan.id)
        } catch BandcampError.signInAgain {
            self.restore()
            throw BandcampError.signInAgain
        }
        if wanted {
            self.wishlistKeys.insert(key)
        } else {
            self.wishlistKeys.remove(key)
        }
        if self.keysTask != nil {
            self.wishlistEditsDuringReload[key] = wanted
        }
        self.libraryRevision += 1
    }

    func toggleFollow(bandID: Int64, bandURL: URL) async throws {
        await self.waitUntilReady()
        guard let fan else { throw BandcampError.notSignedIn }
        let key = "b\(bandID)"
        let follow = !self.followingKeys.contains(key)
        await self.syncCookies()
        do {
            try await self.client.setFollowing(follow, bandID: bandID, bandURL: bandURL, fanID: fan.id)
        } catch BandcampError.signInAgain {
            self.restore()
            throw BandcampError.signInAgain
        }
        if follow {
            self.followingKeys.insert(key)
        } else {
            self.followingKeys.remove(key)
        }
        if self.keysTask != nil {
            self.followingEditsDuringReload[key] = follow
        }
        self.libraryRevision += 1
    }

    private func bandcampCookies() async -> [HTTPCookie] {
        let cookies: [HTTPCookie] = if let cookieSource {
            await cookieSource()
        } else {
            await self.dataStore.httpCookieStore.allCookies()
        }
        return cookies.filter { $0.domain.hasSuffix("bandcamp.com") }
    }

    private func syncCookies() async {
        let cookies = await self.bandcampCookies()
        guard cookies.contains(where: { Self.sessionCookieNames.contains($0.name) }) else { return }
        self.client.setCookieHeader(HTTPCookie.requestHeaderFields(with: cookies)["Cookie"])
    }

    private func reloadKeys(for fan: BandcampFan) async {
        if let keysTask {
            await keysTask.value
            return
        }
        self.wishlistEditsDuringReload = [:]
        self.followingEditsDuringReload = [:]
        let client = self.client
        let task = Task { @MainActor in
            async let wishlist = try? client.allKeys(.wishlist, fanID: fan.id, limit: nil)
            async let collection = try? client.allKeys(.collection, fanID: fan.id)
            async let following = try? client.allKeys(.following, fanID: fan.id)
            let (wishlistKeys, collectionKeys, followingKeys) = await (wishlist, collection, following)
            guard self.fan?.id == fan.id else { return }
            if var wishlistKeys {
                for (key, added) in self.wishlistEditsDuringReload {
                    if added {
                        wishlistKeys.insert(key)
                    } else {
                        wishlistKeys.remove(key)
                    }
                }
                self.wishlistKeys = wishlistKeys
            } else {
                self.logger.error("Bandcamp: could not reload the wishlist, keeping the previous one")
            }
            if let collectionKeys {
                self.collectionKeys = collectionKeys
            }
            if let followingKeys {
                var keys = followingKeys.filter { $0.hasPrefix("b") }
                for (key, followed) in self.followingEditsDuringReload {
                    if followed {
                        keys.insert(key)
                    } else {
                        keys.remove(key)
                    }
                }
                self.followingKeys = keys
            }
            if wishlistKeys != nil {
                self.keysLoaded = true
            }
            self.libraryRevision += 1
        }
        self.keysTask = task
        await task.value
        self.keysTask = nil
        self.wishlistEditsDuringReload = [:]
        self.followingEditsDuringReload = [:]
    }

    private func clearLibrary() {
        self.wishlistKeys = []
        self.collectionKeys = []
        self.followingKeys = []
        self.keysLoaded = false
        self.libraryRevision += 1
        BandcampForYouModel.shared.reset()
    }
}
