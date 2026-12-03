import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp Influence store", .serialized)
@MainActor
struct BandcampInfluenceStoreTests {
    private static func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("kaset-influence-\(UUID().uuidString)", isDirectory: true)
    }

    private static let page = BandcampFollowedPage(
        bandID: 163_754_169,
        name: "Deep Jungle Records",
        url: URL(string: "https://deepjungle.bandcamp.com") ?? URL(fileURLWithPath: "/"),
        isLabel: true
    )

    private static var candidate: BandcampInfluenceCandidate {
        let seed = BandcampInfluenceSeed(
            key: "a1",
            title: "Seed",
            url: URL(string: "https://seed.bandcamp.com/album/seed") ?? URL(fileURLWithPath: "/"),
            kind: .purchase
        )
        let preview = BandcampTrack(
            id: "9", title: "Preview", artist: "Harmony", trackNumber: nil, duration: 0,
            streamURL: URL(string: "https://bandcamp.com/stream_redirect?track_id=9&t=REDACTED"),
            albumTitle: nil, albumURL: nil, artURL: nil
        )
        return BandcampInfluenceCandidate(
            bandID: 674_574_295,
            name: "Harmony",
            url: URL(string: "https://harmony.bandcamp.com"),
            evidence: [.recommendedOn(seed: seed, supporterCount: 87), .onRoster(labelName: "Deep Jungle", labelURL: Self.page.url)],
            score: 5,
            previewTrack: preview
        )
    }

    @Test("A snapshot round-trips without the expiring preview stream")
    func roundTrip() throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BandcampInfluenceStore(fanID: 1, directory: directory, debounce: .seconds(30))
        let loadedAt = Date(timeIntervalSince1970: 1_800_000_000)
        store.update { snapshot in
            snapshot.followed = [Self.page]
            snapshot.dismissed = [5, 6]
            snapshot.candidates = [Self.candidate]
            snapshot.loadedAt = loadedAt
        }
        store.flush()
        let text = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(!text.contains("stream_redirect"))
        let reopened = BandcampInfluenceStore(fanID: 1, directory: directory)
        #expect(reopened.snapshot.followed == [Self.page])
        #expect(reopened.snapshot.dismissed == [5, 6])
        #expect(reopened.snapshot.loadedAt == loadedAt)
        #expect(reopened.snapshot.candidates.first?.evidence == Self.candidate.evidence)
        #expect(reopened.snapshot.candidates.first?.previewTrack == nil)
    }

    @Test("Writes are debounced into one")
    func debounce() async throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BandcampInfluenceStore(fanID: 1, directory: directory, debounce: .milliseconds(50))
        for id in 0 ..< 5 {
            store.update { $0.dismissed.append(Int64(id)) }
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(store.writeCount == 1)
        #expect(BandcampInfluenceStore(fanID: 1, directory: directory).snapshot.dismissed == [0, 1, 2, 3, 4])
    }

    @Test("Each fan has its own file")
    func isolation() {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = BandcampInfluenceStore(fanID: 1, directory: directory)
        first.update { $0.dismissed = [1] }
        first.flush()
        let second = BandcampInfluenceStore(fanID: 2, directory: directory)
        #expect(second.snapshot.dismissed.isEmpty)
        #expect(second.fileURL != first.fileURL)
    }

    @Test("A corrupt file is moved aside and the store starts empty")
    func corruptFile() throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("3.json")
        try Data("not json".utf8).write(to: file)
        let store = BandcampInfluenceStore(fanID: 3, directory: directory)
        #expect(store.snapshot == BandcampInfluenceSnapshot())
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("3.corrupt.json").path))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test("A snapshot with missing or unknown fields keeps the dismissed pages")
    func tolerantDecoding() throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("4.json")
        try Data(#"{"dismissed":[7,9],"followed":[{"broken":true}],"loadedAt":0,"futureField":1}"#.utf8).write(to: file)
        let store = BandcampInfluenceStore(fanID: 4, directory: directory)
        #expect(store.snapshot.dismissed == [7, 9])
        #expect(store.snapshot.followed.isEmpty)
        #expect(store.snapshot.loadedAt == nil)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }
}

