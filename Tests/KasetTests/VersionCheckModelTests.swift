import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite("Version check model", .serialized)
@MainActor
struct VersionCheckModelTests {
    private final class Recorder: Sendable {
        let urls = Mutex<[URL]>([])

        func record(_ url: URL?) {
            guard let url else { return }
            self.urls.withLock { $0.append(url) }
        }

        var all: [URL] {
            self.urls.withLock { $0 }
        }
    }

    private nonisolated static func response(_ url: URL?, status: Int = 200) -> HTTPURLResponse {
        HTTPURLResponse(url: url ?? URL(fileURLWithPath: "/"), statusCode: status, httpVersion: nil, headerFields: nil) ?? HTTPURLResponse()
    }

    private static func store() -> DiggingMemoryStore {
        DiggingMemoryStore(
            fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("version-check-\(UUID().uuidString).json"),
            persists: false
        )
    }

    private static func request(_ title: String = "Heike (Nelson Machado Mix)") -> VersionCheckRequest {
        VersionCheckRequest(artist: "Ricardo Villalobos", rawTitle: title, source: .youtubeMusic)
    }

    private nonisolated static func handler(
        recorder: Recorder,
        rateLimitAfter: Int? = nil,
        searchRateLimits: Int = 0,
        emptyVersions: Bool = false,
        searchOnly: Int? = nil
    ) -> MockURLProtocol.RequestHandler {
        let releaseCount = Mutex(0)
        let searchCount = Mutex(0)
        return { request in
            recorder.record(request.url)
            let path = request.url?.path() ?? ""
            if path == "/database/search" {
                let count = searchCount.withLock { value -> Int in
                    value += 1
                    return value
                }
                if count <= searchRateLimits {
                    return (Self.response(request.url, status: 429), Data())
                }
                let data = try DiscogsFixtures.data("discogs_search_heike_credit")
                guard let searchOnly else { return (Self.response(request.url), data) }
                var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
                let results = object["results"] as? [[String: Any]] ?? []
                object["results"] = results.filter { ($0["id"] as? Int) == searchOnly }
                return try (Self.response(request.url), JSONSerialization.data(withJSONObject: object))
            }
            if path == "/masters/194211" {
                return try (Self.response(request.url), DiscogsFixtures.data("discogs_master_194211"))
            }
            if path == "/masters/194211/versions" {
                if emptyVersions {
                    let body = #"{"pagination":{"items":0,"page":1,"pages":1,"per_page":100},"versions":[]}"#
                    return (Self.response(request.url), Data(body.utf8))
                }
                return try (Self.response(request.url), DiscogsFixtures.data("discogs_master_194211_versions"))
            }
            if path.hasPrefix("/releases/"), let id = Int(path.dropFirst("/releases/".count)) {
                let count = releaseCount.withLock { value -> Int in
                    value += 1
                    return value
                }
                if let limit = rateLimitAfter, count > limit {
                    return (Self.response(request.url, status: 429), Data())
                }
                let name = "discogs_release_\(id)"
                if Bundle.module.url(forResource: name, withExtension: "json") != nil {
                    return try (Self.response(request.url), DiscogsFixtures.data(name))
                }
                return (Self.response(request.url, status: 404), Data())
            }
            return (Self.response(request.url, status: 404), Data())
        }
    }

    @Test("Missing token sends no request")
    func missingToken() async {
        let recorder = Recorder()
        let session = MockURLProtocol.makeMockSession(handler: Self.handler(recorder: recorder))
        let model = VersionCheckModel(
            request: Self.request(),
            client: DiscogsClient(session: session),
            tokenProvider: { nil },
            cache: nil,
            store: Self.store()
        )
        await model.search()
        #expect(model.needsToken)
        #expect(recorder.all.isEmpty)
    }

    @Test("Searches by artist and by credit, then groups and matches releases")
    func searchFlow() async throws {
        let recorder = Recorder()
        let session = MockURLProtocol.makeMockSession(handler: Self.handler(recorder: recorder))
        let model = VersionCheckModel(
            request: Self.request(),
            client: DiscogsClient(session: session),
            tokenProvider: { "mock-token" },
            cache: nil,
            store: Self.store()
        )
        await model.search()

        let searches = recorder.all.filter { $0.path() == "/database/search" }
        #expect(searches.count == 2)
        let queries = searches.map { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems ?? [] }
        #expect(queries.contains { items in items.contains { $0.name == "credit" && $0.value == "Nelson Machado" } })
        #expect(queries.contains { items in items.contains { $0.name == "artist" } && !items.contains { $0.name == "credit" } })
        #expect(recorder.all.allSatisfy { url in
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return !items.contains { $0.name == "curr_abbr" } && !(url.path() == "/database/search" && items.contains { $0.name == "format" })
        })
        #expect(recorder.all.count(where: { $0.path().hasPrefix("/releases/") }) <= VersionCheckModel.releaseBudget)

        let group = try #require(model.groups.first { $0.masterID == 194_211 })
        #expect(group.totalVersions == 7)
        let exactIDs = Set(model.carryingMatches.filter { $0.verdict == .exact }.map(\.id))
        #expect(exactIDs == [105_494, 2_771_028])
        #expect(model.ambiguity.kind == .distinguishable)
        #expect(model.ambiguity.topDifference?.kind == .whiteLabel)
    }

    @Test("A 429 keeps partial results and reports what is left")
    func rateLimited() async {
        let recorder = Recorder()
        let session = MockURLProtocol.makeMockSession(handler: Self.handler(recorder: recorder, rateLimitAfter: 2))
        let model = VersionCheckModel(
            request: Self.request(),
            client: DiscogsClient(session: session),
            tokenProvider: { "mock-token" },
            cache: nil,
            store: Self.store()
        )
        await model.search()
        #expect(model.rateLimitedRemaining > 0)
        #expect(model.checkedMatches.count == 2)
        #expect(recorder.all.count(where: { $0.path().hasPrefix("/releases/") }) == 3)
    }

    private static func model(
        _ handler: @escaping MockURLProtocol.RequestHandler,
        title: String = "Heike (Nelson Machado Mix)",
        store: DiggingMemoryStore = VersionCheckModelTests.store()
    ) -> VersionCheckModel {
        VersionCheckModel(
            request: Self.request(title),
            client: DiscogsClient(session: MockURLProtocol.makeMockSession(handler: handler)),
            tokenProvider: { "mock-token" },
            cache: nil,
            store: store
        )
    }

    @Test("A 429 on the search is not reported as nothing found, and Try again searches again")
    func rateLimitedSearch() async {
        let recorder = Recorder()
        let model = Self.model(Self.handler(recorder: recorder, searchRateLimits: 2))
        await model.search()
        #expect(model.rateLimitedRemaining > 0)
        #expect(!model.hasNothingFound)
        #expect(model.headline == model.searchedVersion.displayTitle)

        await model.retry()
        #expect(model.rateLimitedRemaining == 0)
        #expect(model.groups.contains { $0.masterID == 194_211 })
    }

    @Test("Auto-add waits while records stay unchecked")
    func autoWantNeedsEverythingChecked() async {
        let recorder = Recorder()
        let model = Self.model(Self.handler(recorder: recorder), title: "Heike (Villalobos Mood Mix)")
        await model.search()
        #expect(model.relevantUncheckedCount > 0)
        #expect(model.autoWantChoice == nil)
        #expect(model.ambiguity.sentences.contains(String(localized: "Records not checked yet: \(model.relevantUncheckedCount). They may carry this version too.")))
    }

    @Test("Auto-add picks a single exact physical record once everything is checked")
    func autoWantSingleExact() async {
        let recorder = Recorder()
        let model = Self.model(Self.handler(recorder: recorder, emptyVersions: true, searchOnly: 105_494), title: "Heike (Villalobos Mood Mix)")
        await model.search()
        #expect(model.relevantUncheckedCount == 0)
        #expect(model.autoChoice?.id == 105_494)
        #expect(model.autoWantChoice?.id == 105_494)
    }

    @Test("Without a candidate, the find is matched with the capture parser")
    func fallbackMatchesCaptures() {
        let store = Self.store()
        let split = DigVersionParser.split("Song (feat. Someone)")
        let candidate = DigCaptureCandidate(
            subject: DigSubject(kind: .track, title: split.title, artist: "Artist", version: split.version),
            source: .youtubeMusic
        )
        let findID = store.capture(candidate, via: .playerBar)?.findID
        let model = VersionCheckModel(
            request: VersionCheckRequest(artist: "Artist", rawTitle: "Song (feat. Someone)", source: .youtubeMusic),
            client: DiscogsClient(session: MockURLProtocol.makeMockSession(handler: Self.handler(recorder: Recorder()))),
            tokenProvider: { nil },
            cache: nil,
            store: store
        )
        #expect(findID != nil)
        #expect(model.findID == findID)
    }

    @Test("Where to buy carries the player candidate only while the query is unedited")
    func vinylQueryCandidate() {
        let candidate = DigCaptureCandidate(subject: DigSubject(kind: .track, title: "Heike", artist: "Ricardo Villalobos"), source: .youtubeMusic)
        let query = VinylQuery(artist: "Ricardo Villalobos", title: "Heike", rawTitle: "Heike", versionSource: .youtubeMusic, candidate: candidate)
        #expect(VersionCheckRequest(vinylQuery: query, editedArtist: "Ricardo Villalobos", editedTitle: "Heike").candidate == candidate)
        #expect(VersionCheckRequest(vinylQuery: query, editedArtist: "Ricardo Villalobos", editedTitle: "Easy Lee").candidate == nil)
    }

    @Test("Pinning stores the release on the find")
    func pinOnFind() async throws {
        let recorder = Recorder()
        let session = MockURLProtocol.makeMockSession(handler: Self.handler(recorder: recorder))
        let store = Self.store()
        let model = VersionCheckModel(
            request: Self.request(),
            client: DiscogsClient(session: session),
            tokenProvider: { "mock-token" },
            cache: nil,
            store: store
        )
        await model.search()
        let match = try #require(model.allMatches.first { $0.id == 2_771_028 })
        let findID = try #require(model.pin(match))
        let find = try #require(store.find(id: findID))
        #expect(find.pinnedRelease?.releaseID == 2_771_028)
        #expect(find.pinnedRelease?.confidence == .exact)
        #expect(find.pinnedRelease?.alternativesRemaining == [105_494])
        #expect(find.subject.ids.discogsReleaseId == 2_771_028)
        #expect(find.subject.title == "Heike")
        #expect(find.subject.version == "Nelson Machado Mix")
        model.removePin()
        #expect(store.find(id: findID)?.pinnedRelease == nil)
        #expect(store.find(id: findID)?.subject.ids.discogsReleaseId == nil)
    }
}
