import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp For you store and listening log", .serialized)
struct BandcampForYouStoreTests {
    private static func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let suite = "BandcampForYouStoreTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return }
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    @Test("Options round-trip, and a missing store gives the defaults")
    func optionsRoundTrip() {
        Self.withDefaults { defaults in
            let store = BandcampForYouStore(defaults: defaults)
            #expect(store.options == BandcampForYouOptions())
            var options = BandcampForYouOptions()
            options.sources = [.wishlist, .followed]
            options.mode = .detour
            options.range = .wholeCollection
            options.vinylOnly = true
            options.hideHeard = true
            options.freshness = .last3Months
            options.shuffleSeed = 99
            options.record = BandcampForYouRecordSeed(
                url: URL(string: "https://kolter.bandcamp.com/album/hooked-ep") ?? URL(fileURLWithPath: "/"),
                title: "Hooked EP",
                artist: "Kolter",
                tralbumKey: "a3792060617"
            )
            store.save(options)
            #expect(store.options == options)
            #expect(!options.isDefault)
        }
    }

    @Test("Unknown option values fall back to the defaults instead of failing")
    func optionsForwardCompatible() throws {
        let json = #"{"mode":"telepathy","range":"forever","sources":["purchases","mixtapes"],"vinylOnly":true,"freshness":7}"#
        let options = try JSONDecoder().decode(BandcampForYouOptions.self, from: Data(json.utf8))
        #expect(options.mode == .mix)
        #expect(options.range == .latest)
        #expect(options.sources == [.purchases])
        #expect(options.vinylOnly)
        #expect(options.freshness == .any)
        #expect(options.hideOwned)
        #expect(options.activeFilterChips == [.vinylOnly])
    }

    @Test("Hidden releases and artists are capped first in, first out, and can be undone")
    func hiddenEntries() {
        Self.withDefaults { defaults in
            let store = BandcampForYouStore(defaults: defaults)
            store.hide(BandcampForYouHiddenEntry(scope: .release, value: "a1"))
            store.hide(BandcampForYouHiddenEntry(scope: .artist, value: "42"))
            #expect(store.hiddenReleaseKeys == ["a1"])
            #expect(store.hiddenArtistIDs == ["42"])
            store.unhide(BandcampForYouHiddenEntry(scope: .release, value: "a1"))
            #expect(store.hiddenReleaseKeys.isEmpty)
            for index in 0 ..< BandcampForYouStore.maxHiddenEntries + 5 {
                store.hide(BandcampForYouHiddenEntry(scope: .release, value: "a\(index)"))
            }
            #expect(store.hiddenEntries.count == BandcampForYouStore.maxHiddenEntries)
            #expect(!store.hiddenReleaseKeys.contains("a0"))
            #expect(store.hiddenReleaseKeys.contains("a\(BandcampForYouStore.maxHiddenEntries + 4)"))
        }
    }

    @Test("The listening log keys by host and path, ignores the query and keeps the newest entries")
    func listeningLog() throws {
        try Self.withDefaults { defaults in
            let log = BandcampListeningLog(defaults: defaults)
            let url = try #require(URL(string: "https://Kolter.bandcamp.com/album/hooked-ep/?from=discover"))
            log.markHeard(url)
            #expect(log.contains(try #require(URL(string: "https://kolter.bandcamp.com/album/hooked-ep"))))
            #expect(log.keys == ["kolter.bandcamp.com/album/hooked-ep"])
            for index in 0 ..< BandcampListeningLog.maxEntries + 3 {
                log.markHeard(try #require(URL(string: "https://x.bandcamp.com/album/\(index)")))
            }
            #expect(log.entries.count == BandcampListeningLog.maxEntries)
            #expect(!log.keys.contains("kolter.bandcamp.com/album/hooked-ep"))
            #expect(log.entries.last == "x.bandcamp.com/album/\(BandcampListeningLog.maxEntries + 2)")
        }
    }
}
