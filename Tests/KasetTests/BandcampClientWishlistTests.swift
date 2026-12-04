import Foundation
import Synchronization
import Testing
@testable import Kaset

final class BandcampRequestRecorder: Sendable {
    struct Recorded: Sendable {
        let url: URL?
        let method: String?
        let headers: [String: String]
        let form: [String: String]
    }

    private let requests = Mutex<[Recorded]>([])
    private let responses: Mutex<[(Int, String)]>

    init(_ responses: [(Int, String)]) {
        self.responses = Mutex(responses)
    }

    var recorded: [Recorded] {
        self.requests.withLock { $0 }
    }

    func handle(_ request: URLRequest) throws -> (HTTPURLResponse, Data) {
        let body = Self.body(of: request)
        let form = Dictionary(
            body.split(separator: "&").compactMap { pair -> (String, String)? in
                let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { return nil }
                return (parts[0], parts[1].removingPercentEncoding ?? parts[1])
            },
            uniquingKeysWith: { _, last in last }
        )
        self.requests.withLock {
            $0.append(Recorded(
                url: request.url,
                method: request.httpMethod,
                headers: request.allHTTPHeaderFields ?? [:],
                form: form
            ))
        }
        let (status, text) = self.responses.withLock { $0.isEmpty ? (200, #"{"ok":true}"#) : $0.removeFirst() }
        let url = request.url ?? URL(fileURLWithPath: "/")
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)
        return (response ?? HTTPURLResponse(), Data(text.utf8))
    }

    private static func body(of request: URLRequest) -> String {
        if let data = request.httpBody {
            return String(bytes: data, encoding: .utf8) ?? ""
        }
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}

@Suite("Bandcamp wishlist requests", .serialized)
struct BandcampClientWishlistTests {
    private static func client(_ recorder: BandcampRequestRecorder, signedIn: Bool = true) -> BandcampClient {
        let session = MockURLProtocol.makeMockSession { try recorder.handle($0) }
        let client = BandcampClient(session: session, limiter: BandcampRequestLimiter(sleep: { _ in }))
        client.setCookieHeader(signedIn ? "identity=test-cookie" : nil)
        return client
    }

    private static func syntheticAlbum(
        url: String = "https://synthetic-artist.bandcamp.com/album/synthetic-release?from=discover",
        crumbs: [String: String] = ["collect_item_cb": "synthetic-collect-crumb", "uncollect_item_cb": "synthetic-uncollect-crumb"]
    ) -> BandcampAlbum {
        var album = BandcampAlbum(
            title: "Synthetic Release", artist: "Synthetic Artist",
            url: URL(string: url) ?? URL(fileURLWithPath: "/"), artURL: nil, releaseDate: nil, about: nil,
            tags: [], tracks: [], packages: [], bandURL: nil, digitalPriceText: nil
        )
        album.itemID = 1001
        album.itemType = "a"
        album.bandID = 2002
        album.crumbs = crumbs
        return album
    }

    @Test("The first collect post carries the page crumb, the album origin and browser headers")
    func requestShape() async throws {
        let recorder = BandcampRequestRecorder([(200, #"{"ok":true}"#)])
        try await Self.client(recorder).setWishlisted(true, album: Self.syntheticAlbum(), fanID: 3003)
        let request = try #require(recorder.recorded.first)
        #expect(recorder.recorded.count == 1)
        #expect(request.method == "POST")
        #expect(request.url?.absoluteString == "https://synthetic-artist.bandcamp.com/collect_item_cb")
        #expect(request.headers["Referer"] == "https://synthetic-artist.bandcamp.com/album/synthetic-release")
        #expect(request.headers["Origin"] == "https://synthetic-artist.bandcamp.com")
        #expect(request.headers["X-Requested-With"] == "XMLHttpRequest")
        #expect(request.headers["Cookie"] == "identity=test-cookie")
        #expect(request.form["crumb"] == "synthetic-collect-crumb")
        #expect(request.form["fan_id"] == "3003")
        #expect(request.form["item_id"] == "1001")
        #expect(request.form["item_type"] == "a")
        #expect(request.form["band_id"] == "2002")
    }

    @Test("Removing posts to uncollect with its own crumb")
    func uncollect() async throws {
        let recorder = BandcampRequestRecorder([(200, #"{"ok":true}"#)])
        try await Self.client(recorder).setWishlisted(false, album: Self.syntheticAlbum(), fanID: 3003)
        let request = try #require(recorder.recorded.first)
        #expect(request.url?.lastPathComponent == "uncollect_item_cb")
        #expect(request.form["crumb"] == "synthetic-uncollect-crumb")
    }

    @Test("An invalid crumb answer is retried once with the fresh crumb")
    func crumbRetry() async throws {
        let recorder = BandcampRequestRecorder([
            (200, #"{"error":"invalid_crumb","crumb":"synthetic-fresh-crumb"}"#),
            (200, #"{"ok":true}"#),
        ])
        try await Self.client(recorder).setWishlisted(true, album: Self.syntheticAlbum(crumbs: [:]), fanID: 3003)
        #expect(recorder.recorded.count == 2)
        #expect(recorder.recorded.first?.form["crumb"] == nil)
        #expect(recorder.recorded.last?.form["crumb"] == "synthetic-fresh-crumb")
    }

    @Test("A custom-domain album never sends the session cookie to its own host")
    func customDomain() async throws {
        let recorder = BandcampRequestRecorder([(200, #"{"ok":true}"#)])
        let album = Self.syntheticAlbum(url: "https://music.synthetic-label.example/album/synthetic-release")
        try await Self.client(recorder).setWishlisted(true, album: album, fanID: 3003)
        #expect(recorder.recorded.count == 1)
        #expect(recorder.recorded.allSatisfy { $0.url?.host == "bandcamp.com" })
        #expect(!recorder.recorded.contains { $0.url?.host == "music.synthetic-label.example" && $0.headers["Cookie"] != nil })
        let request = try #require(recorder.recorded.first)
        #expect(request.url?.absoluteString == "https://bandcamp.com/collect_item_cb")
        #expect(request.headers["Origin"] == "https://bandcamp.com")
        #expect(request.headers["Referer"]?.contains("synthetic-label") == false)
    }

    @Test("A lookalike host is treated as a third party")
    func lookalikeHost() async throws {
        let recorder = BandcampRequestRecorder([(200, #"{"ok":true}"#)])
        let album = Self.syntheticAlbum(url: "https://syntheticbandcamp.com/album/synthetic-release")
        try await Self.client(recorder).setWishlisted(true, album: album, fanID: 3003)
        #expect(recorder.recorded.first?.url?.absoluteString == "https://bandcamp.com/collect_item_cb")
    }

    @Test("Following a custom-domain band never sends the session cookie to its host")
    func customDomainFollow() async throws {
        let recorder = BandcampRequestRecorder([(200, #"{"ok":true}"#)])
        let bandURL = try #require(URL(string: "https://music.synthetic-label.example/"))
        try await Self.client(recorder).setFollowing(true, bandID: 2002, bandURL: bandURL, fanID: 3003)
        #expect(recorder.recorded.count == 1)
        #expect(!recorder.recorded.contains { $0.url?.host == "music.synthetic-label.example" && $0.headers["Cookie"] != nil })
        let request = try #require(recorder.recorded.first)
        #expect(request.url?.absoluteString == "https://bandcamp.com/fan_follow_band_cb")
        #expect(request.headers["Origin"] == "https://bandcamp.com")
    }

    @Test("Following a Bandcamp band posts to the band origin with the cookie")
    func bandcampFollow() async throws {
        let recorder = BandcampRequestRecorder([(200, #"{"ok":true}"#)])
        let bandURL = try #require(URL(string: "https://synthetic-artist.bandcamp.com/music"))
        try await Self.client(recorder).setFollowing(false, bandID: 2002, bandURL: bandURL, fanID: 3003)
        let request = try #require(recorder.recorded.first)
        #expect(request.url?.absoluteString == "https://synthetic-artist.bandcamp.com/fan_follow_band_cb")
        #expect(request.headers["Cookie"] == "identity=test-cookie")
        #expect(request.form["action"] == "unfollow")
    }

    @Test("A 429 is reported at once with a slow-down reason")
    func throttled() async throws {
        let recorder = BandcampRequestRecorder([(429, "Too Many Requests")])
        await #expect {
            try await Self.client(recorder).setWishlisted(true, album: Self.syntheticAlbum(), fanID: 3003)
        } throws: { error in
            guard case BandcampError.badResponse(429) = error else { return false }
            return error.localizedDescription.contains("429")
        }
        #expect(recorder.recorded.count == 1)
    }

    @Test("An HTML page answered with 200 asks to sign in again")
    func htmlAnswer() async throws {
        let recorder = BandcampRequestRecorder([(200, "<!DOCTYPE html><html><body>synthetic login page</body></html>")])
        await #expect(throws: BandcampError.self) {
            try await Self.client(recorder).setWishlisted(true, album: Self.syntheticAlbum(), fanID: 3003)
        }
        let recorder2 = BandcampRequestRecorder([(200, "<html></html>")])
        do {
            try await Self.client(recorder2).setWishlisted(true, album: Self.syntheticAlbum(), fanID: 3003)
            Issue.record("Expected an error")
        } catch BandcampError.signInAgain {
        } catch {
            Issue.record("Unexpected error \(error)")
        }
    }

    @Test("A refusal surfaces Bandcamp's own message")
    func refusal() async throws {
        let recorder = BandcampRequestRecorder([(200, #"{"error":true,"error_message":"synthetic refusal"}"#)])
        do {
            try await Self.client(recorder).setWishlisted(true, album: Self.syntheticAlbum(), fanID: 3003)
            Issue.record("Expected an error")
        } catch {
            #expect(error.localizedDescription == "synthetic refusal")
        }
    }

    @Test("Without a session no request is sent")
    func signedOut() async throws {
        let recorder = BandcampRequestRecorder([])
        await #expect(throws: BandcampError.self) {
            try await Self.client(recorder, signedIn: false).setWishlisted(true, album: Self.syntheticAlbum(), fanID: 3003)
        }
        #expect(recorder.recorded.isEmpty)
    }

    @Test("The wishlist post runs in the interactive lane")
    func interactiveLane() async throws {
        let recorder = BandcampRequestRecorder([(200, #"{"ok":true}"#)])
        let limiter = BandcampRequestLimiter(sleep: { _ in })
        let session = MockURLProtocol.makeMockSession { try recorder.handle($0) }
        let client = BandcampClient(session: session, limiter: limiter)
        client.setCookieHeader("identity=test-cookie")
        try await client.setWishlisted(true, album: Self.syntheticAlbum(), fanID: 3003)
        #expect(await limiter.interactiveDemand == 0)
        #expect(await limiter.peakActive == 1)
    }
}
