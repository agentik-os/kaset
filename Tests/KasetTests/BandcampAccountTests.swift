import Foundation
import Synchronization
import Testing
@testable import Kaset

private final class SyntheticBandcampServer: Sendable {
    struct Behaviour: Sendable {
        var homepageStatus = 200
        var wishlistStatus = 200
        var wishlistKeys: [Int] = [11]
        var collectStatus = 200
    }

    let behaviour = Mutex(Behaviour())
    let paths = Mutex<[String]>([])

    func handle(_ request: URLRequest) throws -> (HTTPURLResponse, Data) {
        let url = request.url ?? URL(fileURLWithPath: "/")
        let path = url.path
        self.paths.withLock { $0.append(path) }
        let state = self.behaviour.withLock { $0 }
        let (status, body): (Int, String) = switch path {
        case "", "/":
            (state.homepageStatus, Self.homepage)
        case "/api/fancollection/1/wishlist_items":
            (state.wishlistStatus, Self.library(state.wishlistKeys))
        case "/api/fancollection/1/collection_items":
            (200, Self.library([]))
        case "/api/fancollection/1/following_bands":
            (200, #"{"followeers":[],"more_available":false}"#)
        case "/collect_item_cb", "/uncollect_item_cb":
            (state.collectStatus, state.collectStatus == 200 ? #"{"ok":true}"# : "")
        default:
            (404, "")
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)
        return (response ?? HTTPURLResponse(), Data(body.utf8))
    }

    private static let homepage: String = {
        let blob = #"{"pageContext":{"identity":{"fanId":4242,"fanUsername":"synthetic-fan","isLoggedIn":true}}}"#
            .replacingOccurrences(of: "\"", with: "&quot;")
        return #"<div id="HomepageApp" data-blob=""# + blob + #""></div>"#
    }()

    private static func library(_ ids: [Int]) -> String {
        let items = ids.map {
            #"{"tralbum_id":\#($0),"tralbum_type":"a","item_title":"Synthetic \#($0)","item_url":"https://synthetic-artist.bandcamp.com/album/s\#($0)"}"#
        }
        return #"{"items":[\#(items.joined(separator: ","))],"more_available":false}"#
    }
}

@Suite("Bandcamp account readiness", .serialized)
@MainActor
struct BandcampAccountTests {
    private static func sessionCookie() -> HTTPCookie? {
        HTTPCookie(properties: [
            .domain: ".bandcamp.com", .path: "/", .name: "identity", .value: "test-cookie",
        ])
    }

    private func make(signedIn: Bool = true) -> (BandcampAccount, SyntheticBandcampServer) {
        let server = SyntheticBandcampServer()
        let session = MockURLProtocol.makeMockSession { try server.handle($0) }
        let client = BandcampClient(session: session, limiter: BandcampRequestLimiter(sleep: { _ in }))
        let cookies = signedIn ? [Self.sessionCookie()].compactMap(\.self) : []
        let account = BandcampAccount(client: client, cookieSource: { cookies })
        return (account, server)
    }

    private static func album(_ id: Int64) -> BandcampAlbum {
        var album = BandcampAlbum(
            title: "Synthetic", artist: "Synthetic Artist",
            url: URL(string: "https://synthetic-artist.bandcamp.com/album/s\(id)") ?? URL(fileURLWithPath: "/"),
            artURL: nil, releaseDate: nil, about: nil, tags: [], tracks: [], packages: [], bandURL: nil, digitalPriceText: nil
        )
        album.itemID = id
        album.itemType = "a"
        album.bandID = 1
        return album
    }

    @Test("Waiting for readiness restores the session and loads the wishlist keys")
    func readiness() async {
        let (account, _) = self.make()
        #expect(account.state == .unknown)
        await account.waitUntilReady()
        #expect(account.fan?.id == 4242)
        #expect(account.keysLoaded)
        #expect(account.wishlistKeys == ["a11"])
    }

    @Test("No session cookie means signed out without a request")
    func signedOut() async {
        let (account, server) = self.make(signedIn: false)
        await account.waitUntilReady()
        #expect(account.state == .signedOut)
        #expect(server.paths.withLock { $0.isEmpty })
    }

    @Test("A 429 while reading the fan is an error state, not signed out")
    func throttledRefresh() async {
        let (account, server) = self.make()
        server.behaviour.withLock { $0.homepageStatus = 429 }
        await account.refresh()
        guard case let .unreachable(reason) = account.state else {
            Issue.record("Expected unreachable, got \(account.state)")
            return
        }
        #expect(reason.contains("429"))
        #expect(!account.isSignedIn)
    }

    @Test("A failed key reload keeps the previous wishlist")
    func reloadKeepsKeys() async {
        let (account, server) = self.make()
        await account.refresh()
        #expect(account.wishlistKeys == ["a11"])
        server.behaviour.withLock { $0.wishlistStatus = 503 }
        await account.refresh()
        #expect(account.wishlistKeys == ["a11"])
        #expect(account.keysLoaded)
    }

    @Test("Toggling before readiness waits, then collects and records the key")
    func toggleWaitsForKeys() async throws {
        let (account, server) = self.make()
        try await account.toggleWishlist(Self.album(22))
        #expect(account.wishlistKeys == ["a11", "a22"])
        let paths = server.paths.withLock { $0 }
        #expect(paths.last == "/collect_item_cb")
        #expect(paths.contains("/api/fancollection/1/wishlist_items"))
    }

    @Test("A release already on the wishlist is uncollected, never collected twice")
    func toggleRemovesKnownKey() async throws {
        let (account, server) = self.make()
        try await account.toggleWishlist(Self.album(11))
        #expect(account.wishlistKeys.isEmpty)
        #expect(server.paths.withLock { $0.last } == "/uncollect_item_cb")
    }

    @Test("A refused toggle leaves the keys alone")
    func toggleFailureKeepsKeys() async {
        let (account, server) = self.make()
        await account.waitUntilReady()
        server.behaviour.withLock { $0.collectStatus = 500 }
        await #expect(throws: (any Error).self) {
            try await account.toggleWishlist(Self.album(22))
        }
        #expect(account.wishlistKeys == ["a11"])
    }
    @Test("A failed first key load is retried by the next readiness wait")
    func readinessRetriesKeys() async {
        let (account, server) = self.make()
        server.behaviour.withLock { $0.wishlistStatus = 429 }
        await account.waitUntilReady()
        #expect(account.isSignedIn)
        #expect(!account.keysLoaded)
        server.behaviour.withLock { $0.wishlistStatus = 200 }
        await account.waitUntilReady()
        #expect(account.keysLoaded)
        #expect(account.wishlistKeys == ["a11"])
    }

    @Test("Without loaded keys a toggle refuses instead of guessing")
    func toggleRefusesWithoutKeys() async {
        let (account, server) = self.make()
        server.behaviour.withLock { $0.wishlistStatus = 429 }
        await #expect(throws: BandcampError.self) {
            try await account.toggleWishlist(Self.album(11))
        }
        #expect(!server.paths.withLock { $0 }.contains("/uncollect_item_cb"))
        #expect(!server.paths.withLock { $0 }.contains("/collect_item_cb"))
    }

    @Test("setWishlisted posts the wanted state even when the keys say otherwise")
    func setWishlistedIsIdempotent() async throws {
        let (account, server) = self.make()
        try await account.setWishlisted(true, album: Self.album(11))
        #expect(server.paths.withLock { $0.last } == "/collect_item_cb")
        #expect(account.wishlistKeys == ["a11"])
        try await account.setWishlisted(false, album: Self.album(22))
        #expect(server.paths.withLock { $0.last } == "/uncollect_item_cb")
        #expect(account.wishlistKeys == ["a11"])
    }

    @Test("A readiness wait after an unreachable refresh tries again")
    func readinessRetriesUnreachable() async {
        let (account, server) = self.make()
        server.behaviour.withLock { $0.homepageStatus = 429 }
        await account.waitUntilReady()
        #expect(account.unreachableReason?.contains("429") == true)
        server.behaviour.withLock { $0.homepageStatus = 200 }
        await account.waitUntilReady()
        #expect(account.unreachableReason == nil)
        #expect(account.fan?.id == 4242)
        #expect(account.keysLoaded)
    }
}
