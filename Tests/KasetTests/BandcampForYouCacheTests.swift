import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite("Bandcamp For you cache and snapshot")
struct BandcampForYouCacheTests {
    private final class FakeClock: Sendable {
        private let current = Mutex(Date(timeIntervalSince1970: 1_800_000_000))

        var now: Date {
            self.current.withLock { $0 }
        }

        func advance(_ seconds: TimeInterval) {
            self.current.withLock { $0 = $0.addingTimeInterval(seconds) }
        }
    }

    private static func details(_ key: String, fetchedAt: Date) -> BandcampTralbumDetails {
        let url = URL(string: "https://label.bandcamp.com/album/\(key)") ?? URL(fileURLWithPath: "/")
        return BandcampTralbumDetails(
            key: key,
            url: url,
            title: key,
            artist: "Artist",
            sellerName: "Label",
            bandID: 1,
            label: nil,
            releaseDate: nil,
            isPreorder: false,
            tags: [],
            vinylTitles: [],
            merchSoldOut: false,
            featured: BandcampTrack(
                id: "1",
                title: "Track",
                artist: "Artist",
                trackNumber: nil,
                duration: 60,
                streamURL: URL(string: "https://bandcamp.com/stream_redirect?track_id=1"),
                albumTitle: key,
                albumURL: url,
                artURL: nil
            ),
            artURL: nil,
            fetchedAt: fetchedAt
        )
    }

    @Test("Entries expire after their time to live and the least recently used one is evicted first")
    func ttlAndLRU() {
        var cache = BandcampTTLCache<Int>(ttl: 60, maxEntries: 2)
        let start = Date(timeIntervalSince1970: 0)
        cache.set(1, for: "a", now: start)
        cache.set(2, for: "b", now: start)
        #expect(cache.value(for: "a", now: start.addingTimeInterval(1))?.value == 1)
        cache.set(3, for: "c", now: start.addingTimeInterval(2))
        #expect(cache.value(for: "b", now: start.addingTimeInterval(3)) == nil)
        #expect(cache.value(for: "a", now: start.addingTimeInterval(3))?.value == 1)
        #expect(cache.value(for: "c", now: start.addingTimeInterval(61)) != nil)
        #expect(cache.value(for: "a", now: start.addingTimeInterval(61)) == nil)
        #expect(cache.count == 1)
    }

    @Test("Cached details drop their preview after six hours and expire after a day")
    func stalePreview() async {
        let clock = FakeClock()
        let cache = BandcampForYouCache(clock: { clock.now })
        await cache.store(details: Self.details("a1", fetchedAt: clock.now))
        #expect(await cache.details("a1")?.featured != nil)
        clock.advance(6 * 3600 + 1)
        let stale = await cache.details("a1")
        #expect(stale != nil)
        #expect(stale?.featured == nil)
        clock.advance(18 * 3600)
        #expect(await cache.details("a1") == nil)
    }

    @Test("Library lists can be invalidated without touching albums")
    func invalidateLibraries() async {
        let clock = FakeClock()
        let cache = BandcampForYouCache(clock: { clock.now })
        let item = BandcampItem(id: "1", kind: .album, title: "A", url: URL(fileURLWithPath: "/a"))
        await cache.store(library: [item], for: "collection")
        #expect(await cache.library("collection")?.count == 1)
        clock.advance(15 * 60 + 1)
        #expect(await cache.library("collection") == nil)
        await cache.store(library: [item], for: "collection")
        await cache.invalidateLibraries()
        #expect(await cache.library("collection") == nil)
    }

    @Test("Snapshots round-trip and are removed on request")
    func snapshotRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ForYouSnapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BandcampForYouSnapshotStore(directory: directory)
        let item = BandcampItem(
            id: "rec-a1",
            kind: .album,
            title: "Hooked EP",
            artist: "Kolter",
            url: URL(string: "https://kolter.bandcamp.com/album/hooked-ep") ?? URL(fileURLWithPath: "/"),
            tralbumKey: "a1"
        )
        var pick = BandcampForYouPick(
            id: "a1",
            item: item,
            artistID: "42",
            preview: nil,
            supportersCount: 690,
            seedKeys: ["a9"],
            reasons: [.alsoBought(seedTitle: "Seed", fans: 690), .fanQuote(text: "Big tune", author: nil)],
            source: .alsoBought(seedTitle: "Seed", seedURL: item.url),
            previewFetchedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        pick.isVinyl = true
        pick.releaseDate = Date(timeIntervalSince1970: 1_700_000_000)
        pick.tags = [BandcampForYouTag(name: "deep house", slug: "deep-house", isLocation: false)]
        let seed = BandcampForYouSeed(item: item, origin: .wishlist)
        let snapshot = BandcampForYouSnapshot(
            fanID: 7,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            optionsKey: "purchases|latest|",
            seeds: [seed],
            pool: [pick],
            heroIDs: ["a1"],
            seedTags: [pick.tags]
        )
        try store.save(snapshot)
        let loaded = try #require(store.load(fanID: 7))
        #expect(loaded == snapshot)
        #expect(loaded.pool.first?.pick == pick)
        #expect(loaded.seeds.first?.seed == seed)
        #expect(store.load(fanID: 8) == nil)
        store.remove(fanID: 7)
        #expect(store.load(fanID: 7) == nil)
    }
}
