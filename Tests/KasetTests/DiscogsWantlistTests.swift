import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite("Discogs wantlist", .serialized)
@MainActor
struct DiscogsWantlistTests {
    private final class FakeService: DiscogsWantlistServicing {
        let calls = Mutex<[String]>([])
        let wanted: Bool
        let fails: Bool

        init(wanted: Bool, fails: Bool = false) {
            self.wanted = wanted
            self.fails = fails
        }

        func isInWantlist(releaseID: Int, token _: String?) async throws -> Bool {
            self.calls.withLock { $0.append("check \(releaseID)") }
            return self.wanted
        }

        func addToWantlist(releaseID: Int, token _: String?) async throws {
            self.calls.withLock { $0.append("add \(releaseID)") }
            if self.fails {
                throw DiscogsError.rateLimited
            }
        }

        func removeFromWantlist(releaseID: Int, token _: String?) async throws {
            self.calls.withLock { $0.append("remove \(releaseID)") }
        }

        var all: [String] {
            self.calls.withLock { $0 }
        }
    }

    private static func store() -> DiggingMemoryStore {
        DiggingMemoryStore(
            fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("wantlist-\(UUID().uuidString).json"),
            persists: false
        )
    }

    private static let pin = DigPinnedRelease(
        releaseID: 2_771_028,
        masterID: 194_211,
        title: "Heike",
        artistsDisplay: "Ricardo Villalobos",
        label: "Lo-Fi Stereo",
        catno: "Lo-Fi Stereo-005",
        year: "1998",
        country: "Germany",
        confidence: .exact,
        pinnedAt: Date(timeIntervalSince1970: 1000)
    )

    private static func capture(in store: DiggingMemoryStore) throws -> UUID {
        let candidate = DigCaptureCandidate(subject: DigSubject(kind: .track, title: "Heike", artist: "Ricardo Villalobos"), source: .youtubeMusic)
        return try #require(store.capture(candidate, via: .playerBar)?.findID)
    }

    @Test("Adding shows what was added and Undo deletes the want")
    func addAndUndo() async throws {
        let store = Self.store()
        let toasts = UndoToastCenter()
        let service = FakeService(wanted: false)
        let controller = DiscogsWantlistController(service: service, tokenProvider: { "mock-token" }, store: store, toasts: toasts)
        let findID = try Self.capture(in: store)
        let snapshot = store.find(id: findID)
        store.update(findID) { $0.pin(Self.pin) }

        await controller.add(Self.pin, findID: findID, snapshot: snapshot)?.value

        #expect(service.all == ["check 2771028", "add 2771028"])
        #expect(store.find(id: findID)?.acquisition == .wanted)
        let toast = try #require(toasts.current)
        #expect(toast.message.contains("Lo-Fi Stereo-005"))
        #expect(toast.undo != nil)

        toasts.performUndo(toast.id)
        await controller.undoTask?.value
        #expect(service.all.last == "remove 2771028")
        #expect(store.find(id: findID)?.acquisition == DigAcquisition.none)
        #expect(store.find(id: findID)?.pinnedRelease == nil)
    }

    @Test("A release already in the wantlist is not added again and has no Undo")
    func alreadyWanted() async throws {
        let store = Self.store()
        let toasts = UndoToastCenter()
        let service = FakeService(wanted: true)
        let controller = DiscogsWantlistController(service: service, tokenProvider: { "mock-token" }, store: store, toasts: toasts)
        let findID = try Self.capture(in: store)

        await controller.add(Self.pin, findID: findID, snapshot: store.find(id: findID))?.value

        #expect(service.all == ["check 2771028"])
        #expect(toasts.current?.undo == nil)
        #expect(store.find(id: findID)?.acquisition == .wanted)
    }

    @Test("A failed add writes nothing to the find")
    func failedAddKeepsFind() async throws {
        let store = Self.store()
        let toasts = UndoToastCenter()
        let service = FakeService(wanted: false, fails: true)
        let controller = DiscogsWantlistController(service: service, tokenProvider: { "mock-token" }, store: store, toasts: toasts)
        let findID = try Self.capture(in: store)
        let before = store.find(id: findID)
        let attached = Mutex(false)

        await controller.add(Self.pin, findID: nil, snapshot: nil) {
            attached.withLock { $0 = true }
            return nil
        }?.value

        #expect(!attached.withLock { $0 })
        #expect(store.find(id: findID) == before)
        #expect(toasts.current?.isError == true)
    }

    @Test("Pinning while already wanted can be undone locally")
    func alreadyWantedPinUndo() async throws {
        let store = Self.store()
        let toasts = UndoToastCenter()
        let service = FakeService(wanted: true)
        let controller = DiscogsWantlistController(service: service, tokenProvider: { "mock-token" }, store: store, toasts: toasts)
        let findID = try Self.capture(in: store)
        let snapshot = store.find(id: findID)

        await controller.add(Self.pin, findID: nil, snapshot: nil) {
            store.update(findID) { $0.pin(Self.pin) }
            return (findID, snapshot)
        }?.value

        #expect(service.all == ["check 2771028"])
        #expect(store.find(id: findID)?.pinnedRelease == Self.pin)
        let toast = try #require(toasts.current)
        #expect(toast.undo != nil)
        toasts.performUndo(toast.id)
        #expect(store.find(id: findID)?.pinnedRelease == nil)
        #expect(service.all == ["check 2771028"])
    }

    @Test("A pin without a master keeps the master id already known")
    func pinKeepsMaster() {
        var find = DigFind(createdAt: Date(timeIntervalSince1970: 0), subject: DigSubject(kind: .track, title: "Heike"))
        find.subject.ids.discogsMasterId = 194_211
        var pin = Self.pin
        pin.masterID = nil
        find.pin(pin)
        #expect(find.subject.ids.discogsMasterId == 194_211)
    }

    @Test("Without a token nothing is sent")
    func missingToken() {
        let store = Self.store()
        let toasts = UndoToastCenter()
        let service = FakeService(wanted: false)
        let controller = DiscogsWantlistController(service: service, tokenProvider: { nil }, store: store, toasts: toasts)
        let candidate = DigCaptureCandidate(subject: DigSubject(kind: .track, title: "Heike", artist: "Ricardo Villalobos"), source: .youtubeMusic)
        #expect(controller.want(candidate) == nil)
        #expect(service.all.isEmpty)
        #expect(toasts.current?.isError == true)
    }

    private struct Sent: Sendable {
        let method: String
        let url: String
        let authorization: String?
    }

    @Test("Client requests: identity, read, PUT and DELETE on the user's want path")
    func clientRequests() async throws {
        let requests = Mutex<[Sent]>([])
        let session = MockURLProtocol.makeMockSession { request in
            let url = request.url?.absoluteString ?? ""
            requests.withLock { $0.append(Sent(method: request.httpMethod ?? "GET", url: url, authorization: request.value(forHTTPHeaderField: "Authorization"))) }
            let status = switch (request.httpMethod ?? "GET", request.url?.path() ?? "") {
            case ("GET", "/oauth/identity"): 200
            case ("GET", _): 404
            case ("PUT", _): 201
            default: 404
            }
            let body = request.url?.path() == "/oauth/identity" ? Data(#"{"id":1,"username":"example"}"#.utf8) : Data("{}".utf8)
            let response = HTTPURLResponse(url: request.url ?? URL(fileURLWithPath: "/"), statusCode: status, httpVersion: nil, headerFields: nil)
            return (response ?? HTTPURLResponse(), body)
        }
        let client = DiscogsClient(session: session)
        let token = "mock-token-\(UUID().uuidString)"

        #expect(try await client.isInWantlist(releaseID: 17569, token: token) == false)
        try await client.addToWantlist(releaseID: 17569, token: token)
        try await client.removeFromWantlist(releaseID: 17569, token: token)

        let recorded = requests.withLock { $0 }
        #expect(recorded.map(\.method) == ["GET", "GET", "PUT", "DELETE"])
        #expect(recorded.first?.url == "https://api.discogs.com/oauth/identity")
        #expect(recorded.dropFirst(2).first?.url == "https://api.discogs.com/users/example/wants/17569")
        #expect(recorded.allSatisfy { $0.authorization == "Discogs token=\(token)" })
    }

    @Test("Pins hold CC0 fields only and survive a round trip")
    func pinPersistence() throws {
        var find = DigFind(createdAt: Date(timeIntervalSince1970: 0), subject: DigSubject(kind: .track, title: "Heike"))
        find.pin(Self.pin)
        let data = try DiggingMemoryStore.encoder().encode(DiggingMemoryFile(finds: [find]))
        let json = (String(bytes: data, encoding: .utf8) ?? "").lowercased()
        #expect(!json.contains("price"))
        #expect(!json.contains("thumb"))
        #expect(!json.contains("image"))
        let decoded = try DiggingMemoryStore.decoder().decode(DiggingMemoryFile.self, from: data)
        #expect(decoded.finds.first?.pinnedRelease == Self.pin)
        #expect(decoded.finds.first?.subject.ids.discogsReleaseId == 2_771_028)
    }
}
