import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite("Resident Advisor queries and line-up markup")
struct SceneResidentAdvisorQueryTests {
    @Test("Every allowed document is a read-only query with at most ten aliases")
    func allowedDocuments() {
        for document in ResidentAdvisorQueries.allowedDocuments {
            #expect(ResidentAdvisorQueries.isReadOnly(document))
            let lowered = document.lowercased()
            #expect(!lowered.contains("mutation"))
            #expect(!lowered.contains("ticketing_"))
            #expect(!lowered.contains("guestlist"))
            #expect(ResidentAdvisorQueries.aliasCount(document) <= ResidentAdvisorQueries.maxBatch)
        }
        #expect(ResidentAdvisorQueries.aliasCount(ResidentAdvisorQueries.artistEvents(slugCount: 25, kind: .upcoming, limit: 20)) == 10)
    }

    @Test("Id and date arguments are validated literals")
    func literalArguments() {
        let listings = ResidentAdvisorQueries.eventListings(
            area: 44,
            from: SceneDay(year: 2026, month: 12, day: 3),
            to: SceneDay(year: 2026, month: 12, day: 6),
            page: 0
        )
        #expect(listings.contains("areas:{ eq:44 }"))
        #expect(listings.contains(#"listingDate:{ gte:"2026-12-03", lte:"2026-12-06" }"#))
        #expect(listings.contains("page:1,"))
        #expect(!listings.contains("$"))
        #expect(ResidentAdvisorQueries.eventDetail(id: 2_556_827).contains("event(id:2556827)"))
        #expect(!ResidentAdvisorQueries.promoter(id: 1697).contains("$"))
        #expect(!ResidentAdvisorQueries.venue(id: 5031).contains("$"))
    }

    @Test("GraphQL errors without data are reported, partial data is kept")
    func graphQLErrors() throws {
        let failed: [String: Any] = ["errors": [["message": "Variable of type DateTime! is not valid"]], "data": NSNull()]
        #expect(throws: SceneSourceError.parse) {
            try ResidentAdvisorClient.checkErrors(failed)
        }
        let partial: [String: Any] = ["errors": [["message": "a1 not found"]], "data": ["a0": ["id": "1"], "a1": NSNull()]]
        try ResidentAdvisorClient.checkErrors(partial)
        try ResidentAdvisorClient.checkErrors(["data": ["a0": NSNull()]])
    }

    @Test("Mutations and user fields are refused")
    func refusals() {
        #expect(!ResidentAdvisorQueries.isReadOnly("mutation { follow(id: 1) }"))
        #expect(!ResidentAdvisorQueries.isReadOnly("query { user(id: 1) { email } }"))
        #expect(!ResidentAdvisorQueries.isReadOnly("{ artist(slug: \"x\") { id } }"))
        #expect(ResidentAdvisorQueries.isValidSlug("ben-ufo_2"))
        #expect(!ResidentAdvisorQueries.isValidSlug("x\"){ user"))
    }

    @Test("Line-up markup: live, B2B, untagged names, stage headers and NBSP")
    func lineup() {
        let markup = """
        Room 1:
        <artist id="13075">Antal</artist> &amp; <artist id="4561">Hunee</artist> pres. Welcome To Our World
        <artist id="1020">Cobblestone Jazz</artist> Live
        Room 2:
        DāM-FunK & <artist id="8896">Egyptian Lover</artist>
        <artist id="76638">Spekki\u{00A0}Webu</artist> (live), <artist id="73659">Sybil</artist>
        """
        let slots = ResidentAdvisorLineupParser.slots(markup)
        #expect(slots.map(\.displayName) == ["Antal", "Hunee", "Cobblestone Jazz", "DāM-FunK", "Egyptian Lover", "Spekki Webu", "Sybil"])
        #expect(slots[0].stage == "Room 1")
        #expect(slots[3].stage == "Room 2")
        #expect(slots[0].b2bGroup != nil)
        #expect(slots[0].b2bGroup == slots[1].b2bGroup)
        #expect(slots[2].b2bGroup == nil)
        #expect(slots[2].isLive)
        #expect(slots[3].artist == nil)
        #expect(slots[3].unlinkedName == "DāM-FunK")
        #expect(slots[3].b2bGroup == slots[4].b2bGroup)
        #expect(slots[5].isLive)
        #expect(!slots[6].isLive)
        #expect(slots[5].b2bGroup == nil)
        #expect(slots[1].artist?.raID == "4561")
    }
}

@Suite("Scene store", .serialized)
struct SceneStoreTests {
    private static func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("scene-store-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("scenes.json")
    }

    private static func event(_ id: String, day: SceneDay, fetchedAt: Date) -> SceneEvent {
        SceneEvent(
            id: id,
            title: id,
            day: day,
            datePrecision: .localDay,
            lineup: [SceneSlot(artist: SceneArtistRef(name: "Artist \(id)"), order: 0)],
            sources: [SceneSourceRecord(source: .musicBrainz, url: nil, fetchedAt: fetchedAt)]
        )
    }

    @Test("Writes atomically and reads back")
    func roundTrip() async {
        let url = Self.temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = SceneStore(fileURL: url, saveDelay: .milliseconds(1))
        await store.upsert([Self.event("mb:1", day: SceneDay(year: 2026, month: 1, day: 1), fetchedAt: .now)])
        var artist = SceneArtist(ref: SceneArtistRef(name: "Shed"), resolvedAt: .now)
        artist.raSlug = "shed"
        await store.upsert(artist)
        await store.flush()
        let reopened = SceneStore(fileURL: url)
        #expect(await reopened.event("mb:1")?.title == "mb:1")
        #expect(await reopened.artist("shed")?.raSlug == "shed")
    }

    @Test("Freshness follows the TTL")
    func ttl() async {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let store = SceneStore(fileURL: nil, now: { now })
        #expect(await store.isFresh(now.addingTimeInterval(-3600), ttl: SceneTTL.upcomingList))
        #expect(await !store.isFresh(now.addingTimeInterval(-13 * 3600), ttl: SceneTTL.upcomingList))
        #expect(await !store.isFresh(nil, ttl: SceneTTL.upcomingList))
    }

    @Test("Eviction drops old past events before upcoming ones")
    func eviction() async {
        let now = Date()
        let store = SceneStore(fileURL: nil, now: { now })
        let today = SceneDay(date: now, calendar: .current)
        var events: [SceneEvent] = []
        for index in 0 ..< SceneStore.maxEvents {
            events.append(Self.event("mb:past\(index)", day: SceneDay(year: 2020, month: 1, day: 1), fetchedAt: now.addingTimeInterval(Double(index))))
        }
        await store.upsert(events)
        await store.upsert([Self.event("mb:future", day: SceneDay(year: today.year + 1, month: 1, day: 1), fetchedAt: now.addingTimeInterval(-99999))])
        #expect(await store.eventCount == SceneStore.maxEvents)
        #expect(await store.event("mb:future") != nil)
        #expect(await store.event("mb:past0") == nil)
    }

    @Test("Clearing keeps pinned identities when asked")
    func clearKeepsPins() async {
        let store = SceneStore(fileURL: nil)
        await store.pin("shed", source: .residentAdvisor, externalID: "shed")
        await store.reject("shed", source: .musicBrainz, externalID: "x")
        await store.upsert([Self.event("mb:1", day: SceneDay(year: 2026, month: 1, day: 1), fetchedAt: .now)])
        await store.clear(keepingPins: true)
        #expect(await store.event("mb:1") == nil)
        #expect(await store.pinnedID("shed", source: .residentAdvisor) == "shed")
        #expect(await store.isRejected("shed", source: .musicBrainz, externalID: "x"))
        await store.clear(keepingPins: false)
        #expect(await store.pinnedID("shed", source: .residentAdvisor) == nil)
    }

    @Test("Pins override resolved identifiers")
    func pinsApply() async {
        let store = SceneStore(fileURL: nil)
        await store.pin("shed", source: .musicBrainz, externalID: "mbid-1")
        var artist = SceneArtist(ref: SceneArtistRef(name: "Shed"), resolvedAt: .now)
        artist.mbid = "other"
        await store.upsert(artist)
        let stored = await store.artist("shed")
        #expect(stored?.mbid == "mbid-1")
        #expect(stored?.confidence == .pinned)
    }
}

@Suite("Scene HTTP client", .serialized)
struct SceneHTTPClientTests {
    @Test("Requests to one host are spaced by its interval")
    func throttle() async throws {
        let waits = Mutex<[Duration]>([])
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, Data("{}".utf8))
        }
        let client = SceneHTTPClient(
            session: session,
            policies: ["musicbrainz.org": .init(interval: .seconds(1))],
            sleep: { duration in waits.withLock { $0.append(duration) } }
        )
        let url = try #require(URL(string: "https://musicbrainz.org/ws/2/artist/x"))
        _ = try await client.getJSON(url)
        _ = try await client.getJSON(url)
        _ = try await client.getJSON(url)
        let recorded = waits.withLock { $0 }
        #expect(recorded.count == 2)
        #expect(recorded.allSatisfy { $0 > .milliseconds(900) && $0 <= .seconds(2) })
    }

    @Test("A 503 backs off and retries")
    func backoff() async throws {
        let calls = Mutex(0)
        let waits = Mutex<[Duration]>([])
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let count = calls.withLock { value in
                value += 1
                return value
            }
            let status = count == 1 ? 503 : 200
            let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            return (response, Data("{}".utf8))
        }
        let client = SceneHTTPClient(
            session: session,
            policies: ["musicbrainz.org": .init(interval: .milliseconds(1))],
            retryDelays: [.seconds(2)],
            sleep: { duration in waits.withLock { $0.append(duration) } }
        )
        let url = try #require(URL(string: "https://musicbrainz.org/ws/2/artist/x"))
        _ = try await client.getJSON(url)
        #expect(calls.withLock { $0 } == 2)
        #expect(waits.withLock { $0 }.contains { $0 > .seconds(1) })
    }

    @Test("A cancelled wait gives its slot back")
    func cancelledWaitRefunds() async throws {
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, Data("{}".utf8))
        }
        let cancelNext = Mutex(false)
        let client = SceneHTTPClient(
            session: session,
            policies: ["ra.co": .init(interval: .seconds(2), windowLimit: 30)],
            sleep: { _ in
                if cancelNext.withLock({ $0 }) {
                    throw CancellationError()
                }
            }
        )
        let url = try #require(URL(string: "https://ra.co/graphql"))
        _ = try await client.postGraphQL(url, query: ResidentAdvisorQueries.areas, variables: ["t": .string("Paris")])
        #expect(await client.reservedStampCount(for: "ra.co") == 1)
        cancelNext.withLock { $0 = true }
        await #expect(throws: CancellationError.self) {
            _ = try await client.postGraphQL(url, query: ResidentAdvisorQueries.areas, variables: ["t": .string("Paris")])
        }
        #expect(await client.reservedStampCount(for: "ra.co") == 1)
        #expect(await client.requestCount == 1)
    }

    @Test("A wait longer than the host allows is reported instead of slept")
    func longWaitIsRefused() async throws {
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, Data("{}".utf8))
        }
        let client = SceneHTTPClient(
            session: session,
            policies: ["ra.co": .init(interval: .milliseconds(1), windowLimit: 1, maxWait: .seconds(5))],
            sleep: { _ in }
        )
        let url = try #require(URL(string: "https://ra.co/graphql"))
        _ = try await client.postGraphQL(url, query: ResidentAdvisorQueries.areas, variables: ["t": .string("Paris")])
        await #expect(throws: SceneSourceError.rateLimited) {
            _ = try await client.postGraphQL(url, query: ResidentAdvisorQueries.areas, variables: ["t": .string("Paris")])
        }
        #expect(await client.requestCount == 1)
    }

    @Test("Refusals and non-query documents raise errors")
    func refusals() async throws {
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil))
            return (response, Data())
        }
        let client = SceneHTTPClient(session: session, policies: ["ra.co": .init(interval: .milliseconds(1))], sleep: { _ in })
        let url = try #require(URL(string: "https://ra.co/graphql"))
        await #expect(throws: SceneSourceError.notReadOnly) {
            _ = try await client.postGraphQL(url, query: "mutation { x }")
        }
        await #expect(throws: SceneSourceError.refused) {
            _ = try await client.postGraphQL(url, query: ResidentAdvisorQueries.areas, variables: ["t": .string("Paris")])
        }
        let ra = ResidentAdvisorClient(http: client, isEnabled: { true })
        _ = try? await ra.areas(matching: "Paris")
        #expect(ra.wasRefused)
        #expect(!ra.isAvailable)
        let disabled = ResidentAdvisorClient(http: client, isEnabled: { false })
        await #expect(throws: SceneSourceError.disabled) {
            _ = try await disabled.areas(matching: "Paris")
        }
    }
}
