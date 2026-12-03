import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite("Bandcamp catalog cache", .serialized)
struct BandcampCatalogCacheTests {
    private final class TestClock: Sendable {
        let date = Mutex(Date(timeIntervalSince1970: 1_800_000_000))

        var now: Date {
            self.date.withLock { $0 }
        }

        func advance(_ seconds: TimeInterval) {
            self.date.withLock { $0 = $0.addingTimeInterval(seconds) }
        }
    }

    private static func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("kaset-catalog-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("catalog-cache.json")
    }

    private static func release(_ key: String, fetchedAt: Date) -> BandcampReleaseDetails {
        BandcampReleaseDetails(
            key: key, itemID: Int64(key.dropFirst()) ?? 0, isTrack: false,
            url: URL(string: "https://example.bandcamp.com/album/\(key)") ?? URL(fileURLWithPath: "/"),
            title: "Release \(key)", artist: "Artist", sellerName: "Seller", bandID: 1, artID: nil,
            releaseDate: nil, isPreorder: false, formats: [.vinyl], packageTitles: ["12\" Vinyl"],
            tags: [BandcampTag(name: "techno", slug: "techno")], locationTags: [], labelName: nil, labelID: nil,
            merchSoldOut: false, featuredTrackID: nil, fetchedAt: fetchedAt
        )
    }

    private static func band(_ id: Int64, fetchedAt: Date) -> BandcampBandDetails {
        BandcampBandDetails(
            bandID: id, name: "Band \(id)",
            url: URL(string: "https://band\(id).bandcamp.com") ?? URL(fileURLWithPath: "/"),
            imageID: nil, location: nil, isLabel: false, roster: [],
            entries: [BandcampDiscographyEntry(itemID: 5, isTrack: false, title: "T", artist: "A", bandID: id, artID: nil, releaseDate: fetchedAt)],
            merchFormats: [5: [.vinyl]], fetchedAt: fetchedAt
        )
    }

    @Test("Entries expire after their maximum age")
    func ttl() async {
        let clock = TestClock()
        let cache = BandcampCatalogCache(fileURL: nil, now: { clock.now })
        await cache.store(Self.release("a1", fetchedAt: clock.now))
        #expect(await cache.release("a1", maxAge: BandcampCatalogCache.releaseTTL) != nil)
        clock.advance(BandcampCatalogCache.releaseTTL + 1)
        #expect(await cache.release("a1", maxAge: BandcampCatalogCache.releaseTTL) == nil)
        #expect(await cache.release("a1") != nil)
        await cache.store(Self.band(7, fetchedAt: clock.now))
        #expect(await cache.band(7, maxAge: 0) != nil)
        clock.advance(1)
        #expect(await cache.band(7, maxAge: 0) == nil)
    }

    @Test("The cache survives a relaunch")
    func persistence() async throws {
        let file = Self.temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let clock = TestClock()
        let first = BandcampCatalogCache(fileURL: file, saveDelay: .milliseconds(10), now: { clock.now })
        await first.store(Self.release("a1", fetchedAt: clock.now))
        await first.store(Self.band(7, fetchedAt: clock.now))
        await first.flush()
        let second = BandcampCatalogCache(fileURL: file, now: { clock.now })
        #expect(await second.release("a1")?.formats == [.vinyl])
        #expect(await second.bands([7, 8]).keys.sorted() == [7])
        #expect(await second.releases(["a1", "a2"]).count == 1)
        #expect(await second.band(7)?.merchFormats[5] == [.vinyl])
    }

    @Test("Saves are debounced")
    func debounce() async throws {
        let file = Self.temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let cache = BandcampCatalogCache(fileURL: file, saveDelay: .milliseconds(50))
        for index in 0 ..< 5 {
            await cache.store(Self.release("a\(index)", fetchedAt: Date()))
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(await cache.saveCount == 1)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test("An unreadable or outdated cache file is deleted, not kept aside")
    func discardUnreadable() async throws {
        let file = Self.temporaryFile()
        let directory = file.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        let broken = BandcampCatalogCache(fileURL: file)
        #expect(await broken.release("a1") == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)

        try Data(#"{"version":0,"bands":[],"releases":[]}"#.utf8).write(to: file)
        let outdated = BandcampCatalogCache(fileURL: file)
        #expect(await outdated.bands([1]).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
