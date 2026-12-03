import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite("Bandcamp Influence model", .serialized)
@MainActor
struct BandcampInfluenceModelTests {
    private final class Requests: Sendable {
        let paths = Mutex<[String]>([])

        func record(_ path: String) {
            self.paths.withLock { $0.append(path) }
        }

        func count(_ fragment: String) -> Int {
            self.paths.withLock { $0.count(where: { $0.contains(fragment) }) }
        }
    }

    private struct Fixture {
        let model: BandcampInfluenceModel
        let cache: BandcampCatalogCache
        let requests: Requests
        let directory: URL
    }

    private static let fan = BandcampFan(id: 1, username: "digger", imageID: nil)
    private static let otherFan = BandcampFan(id: 2, username: "other", imageID: nil)

    private static func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("kaset-influence-model-\(UUID().uuidString)", isDirectory: true)
    }

    private nonisolated static func pageDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.string(from: date)
    }

    private nonisolated static func json(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    private nonisolated static func body(of request: URLRequest) -> [String: Any] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                guard read > 0 else { break }
                data.append(buffer, count: read)
            }
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private nonisolated static func followee(_ bandID: Int64) -> [String: Any] {
        ["band_id": bandID, "name": "Band \(bandID)", "url_hints": ["subdomain": "band\(bandID)", "custom_domain": NSNull()]]
    }

    private nonisolated static func band(_ bandID: Int64) -> [String: Any] {
        [
            "id": bandID, "name": "Band \(bandID)", "bandcamp_url": "https://band\(bandID).bandcamp.com", "artists": [],
            "discography": [[
                "item_id": bandID * 100, "item_type": "album", "artist_name": "Band \(bandID)", "band_name": "Band \(bandID)",
                "title": "Release \(bandID)", "release_date": Self.pageDate(Date().addingTimeInterval(-5 * 86400)),
                "band_id": bandID,
            ]],
            "merch": [],
        ]
    }

    private nonisolated static func release(_ itemID: Int64, bandID: Int64) -> [String: Any] {
        [
            "id": itemID, "type": "a", "title": "Release \(bandID)", "tralbum_artist": "Band \(bandID)",
            "release_date": Int(Date().addingTimeInterval(-5 * 86400).timeIntervalSince1970),
            "bandcamp_url": "https://band\(bandID).bandcamp.com/album/release-\(bandID)",
            "band": ["band_id": bandID, "name": "Band \(bandID)"], "package_details_lite": [:], "tags": [],
        ]
    }

    private static func makeFixture(
        follows: [Int64],
        failingBands: Set<Int64> = [],
        directory: URL = Self.temporaryDirectory(),
        cacheFile: URL? = nil
    ) -> Fixture {
        let requests = Requests()
        let session = MockURLProtocol.makeMockSession { request in
            guard let url = request.url else { throw URLError(.badURL) }
            requests.record(url.path)
            let body = Self.body(of: request)
            var status = 200
            var payload: Any = [:]
            switch url.path {
            case "/api/fancollection/1/following_bands":
                payload = ["followeers": follows.map(Self.followee), "more_available": false]
            case "/api/fancollection/1/collection_items", "/api/fancollection/1/wishlist_items":
                payload = ["items": [], "more_available": false]
            case "/api/mobile/25/band_details":
                let bandID = (body["band_id"] as? NSNumber)?.int64Value ?? 0
                if failingBands.contains(bandID) {
                    status = 500
                } else {
                    payload = Self.band(bandID)
                }
            case "/api/mobile/25/tralbum_details":
                let bandID = (body["band_id"] as? NSNumber)?.int64Value ?? 0
                let itemID = (body["tralbum_id"] as? NSNumber)?.int64Value ?? 0
                payload = Self.release(itemID, bandID: bandID)
            default:
                status = 404
            }
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
                throw URLError(.badServerResponse)
            }
            return (response, Self.json(payload))
        }
        let limiter = BandcampRequestLimiter(sleep: { _ in })
        let client = BandcampClient(session: session, limiter: limiter)
        let cache = BandcampCatalogCache(fileURL: cacheFile, saveDelay: .milliseconds(10))
        let model = BandcampInfluenceModel(
            client: client,
            catalog: BandcampCatalog(client: client, cache: cache),
            limiter: limiter,
            account: BandcampAccount(client: client),
            log: BandcampListeningLog(fileURL: nil),
            storeDirectory: directory
        )
        return Fixture(model: model, cache: cache, requests: requests, directory: directory)
    }

    private static func candidate(_ bandID: Int64) -> BandcampInfluenceCandidate {
        BandcampInfluenceCandidate(
            bandID: bandID,
            name: "Candidate \(bandID)",
            url: URL(string: "https://candidate\(bandID).bandcamp.com"),
            evidence: [],
            score: 1,
            previewTrack: nil
        )
    }

    @Test("A followed page that fails falls back to its cached releases")
    func failedPageUsesCache() async throws {
        let fixture = Self.makeFixture(follows: [10, 11], failingBands: [11])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let cachedBand = try #require(BandcampCatalogParser.bandDetails(Self.band(11)))
        let cachedRelease = try #require(BandcampCatalogParser.releaseDetails(Self.release(1100, bandID: 11)))
        await fixture.cache.store(cachedBand)
        await fixture.cache.store(cachedRelease)

        await fixture.model.load(fan: Self.fan)

        guard case .loaded = fixture.model.phase else {
            Issue.record("Expected a loaded phase, got \(fixture.model.phase)")
            return
        }
        #expect(Set(fixture.model.releases.map(\.id)) == ["a1000", "a1100"])
        #expect(fixture.model.followed.map(\.bandID) == [10, 11])
        #expect(!fixture.model.throttled)
    }

    @Test("When every followed page fails without a cache, the page reports it")
    func allPagesFail() async {
        let fixture = Self.makeFixture(follows: [10, 11], failingBands: [10, 11])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        await fixture.model.load(fan: Self.fan)
        guard case .failed = fixture.model.phase else {
            Issue.record("Expected a failed phase, got \(fixture.model.phase)")
            return
        }
        #expect(fixture.model.releases.isEmpty)
    }

    @Test("Two loads at once share one scan, and a refresh during a load ends with one result")
    func singleFlightAndRefresh() async {
        let fixture = Self.makeFixture(follows: [10, 11])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let model = fixture.model
        async let first: Void = model.load(fan: Self.fan)
        async let second: Void = model.load(fan: Self.fan)
        _ = await (first, second)
        #expect(fixture.requests.count("following_bands") == 1)

        async let loading: Void = model.refresh(fan: Self.fan)
        async let refreshing: Void = model.refresh(fan: Self.fan)
        _ = await (loading, refreshing)
        guard case .loaded = model.phase else {
            Issue.record("Expected a loaded phase, got \(model.phase)")
            return
        }
        #expect(model.releases.map(\.id).sorted() == ["a1000", "a1100"])
        #expect(!model.isLoading)
    }

    @Test("Dismissed pages are saved per fan and come back after a fan switch")
    func dismissPersistsAcrossFans() async {
        let fixture = Self.makeFixture(follows: [10])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let model = fixture.model
        await model.load(fan: Self.fan)
        model.dismiss(Self.candidate(99))
        #expect(model.dismissed == [99])

        await model.load(fan: Self.otherFan)
        #expect(model.dismissed.isEmpty)

        await model.load(fan: Self.fan)
        #expect(model.dismissed == [99])
        model.undoDismiss(Self.candidate(99))
        #expect(model.dismissed.isEmpty)
    }

    @Test("A fresh snapshot is restored from disk without reading followed pages again")
    func restoreFromDisk() async {
        let directory = Self.temporaryDirectory()
        let cacheFile = directory.appendingPathComponent("catalog-cache.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = Self.makeFixture(follows: [10, 11], directory: directory, cacheFile: cacheFile)
        await first.model.load(fan: Self.fan)
        first.model.flush()
        await first.cache.flush()

        let second = Self.makeFixture(follows: [10, 11], directory: directory, cacheFile: cacheFile)
        await second.model.load(fan: Self.fan)
        #expect(second.model.releases.map(\.id).sorted() == ["a1000", "a1100"])
        #expect(second.requests.count("band_details") == 0)
        #expect(second.requests.count("following_bands") == 0)
    }

    @Test("Follow and its undo send nothing when they are not allowed")
    func followGuards() async {
        let fixture = Self.makeFixture(follows: [10])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let model = fixture.model
        await model.load(fan: Self.fan)
        let before = fixture.requests.paths.withLock { $0.count }

        #expect(await !model.follow(Self.candidate(42)))
        var followed = Self.candidate(10)
        followed.url = URL(string: "https://band10.bandcamp.com")
        #expect(model.isFollowing(followed))
        #expect(await !model.follow(followed))
        #expect(!model.canUndoFollow(Self.candidate(42)))
        #expect(await !model.undoFollow(Self.candidate(42)))

        #expect(fixture.requests.paths.withLock { $0.count } == before)
        #expect(model.newlyFollowed.isEmpty)
    }
}
