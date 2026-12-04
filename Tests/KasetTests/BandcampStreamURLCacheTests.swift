import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite("Bandcamp stream URL cache")
struct BandcampStreamURLCacheTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func syntheticStreamURL(trackID: String = "3462166505", ts: String?) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "t4.bcbits.com"
        components.path = "/stream/REDACTED/mp3-128/\(trackID)"
        components.queryItems = [URLQueryItem(name: "p", value: "0")]
            + (ts.map { [URLQueryItem(name: "ts", value: $0)] } ?? [])
            + [URLQueryItem(name: "t", value: "REDACTED"), URLQueryItem(name: "token", value: "REDACTED")]
        return components.url ?? URL(fileURLWithPath: "/")
    }

    static func syntheticTrack(id: String = "synthetic-1", url: URL?) -> BandcampTrack {
        BandcampTrack(
            id: id, title: "Synthetic Track", artist: "Synthetic Artist", trackNumber: 1, duration: 200,
            streamURL: url, albumTitle: "Synthetic Release",
            albumURL: URL(string: "https://synthetic-artist.bandcamp.com/album/synthetic-release"), artURL: nil
        )
    }

    @Test("The ts parameter of a bcbits stream URL is its expiry in Unix seconds")
    func parsesTimestamp() {
        let expiry = Self.now.addingTimeInterval(86400)
        let url = Self.syntheticStreamURL(ts: String(Int(expiry.timeIntervalSince1970)))
        #expect(BandcampStreamURLCache.expiry(of: url, fetchedAt: Self.now) == expiry)
    }

    @Test("Without a usable ts the URL lives one hour from the fetch")
    func fallsBackToOneHour() throws {
        let fallback = Self.now.addingTimeInterval(BandcampStreamURLCache.fallbackLifetime)
        #expect(BandcampStreamURLCache.expiry(of: Self.syntheticStreamURL(ts: nil), fetchedAt: Self.now) == fallback)
        #expect(BandcampStreamURLCache.expiry(of: Self.syntheticStreamURL(ts: "1"), fetchedAt: Self.now) == fallback)
        #expect(BandcampStreamURLCache.expiry(of: Self.syntheticStreamURL(ts: "soon"), fetchedAt: Self.now) == fallback)
        let otherHost = try #require(URL(string: "https://bandcamp.com/stream_redirect?ts=1900000000"))
        #expect(BandcampStreamURLCache.expiry(of: otherHost, fetchedAt: Self.now) == fallback)
    }

    @Test("A URL close to its expiry is no longer usable, but stays unexpired until the deadline")
    func refreshMargin() {
        let clock = Mutex(Self.now)
        let cache = BandcampStreamURLCache(now: { clock.withLock { $0 } })
        let expiry = Self.now.addingTimeInterval(BandcampStreamURLCache.refreshMargin + 60)
        let url = Self.syntheticStreamURL(ts: String(Int(expiry.timeIntervalSince1970)))
        let track = Self.syntheticTrack(url: url)
        #expect(cache.usableURL(for: track) == url)
        clock.withLock { $0 = $0.addingTimeInterval(120) }
        #expect(cache.usableURL(for: track) == nil)
        #expect(cache.unexpiredURL(for: track) == url)
        clock.withLock { $0 = expiry }
        #expect(cache.unexpiredURL(for: track) == nil)
    }

    @Test("A newer URL for the same track replaces the older one, a stale copy does not")
    func keepsNewestURL() {
        let cache = BandcampStreamURLCache(now: { Self.now })
        let old = Self.syntheticStreamURL(ts: String(Int(Self.now.timeIntervalSince1970) + 3600 * 2))
        let fresh = Self.syntheticStreamURL(ts: String(Int(Self.now.timeIntervalSince1970) + 86400))
        cache.remember([Self.syntheticTrack(url: old)])
        cache.remember([Self.syntheticTrack(url: fresh)])
        #expect(cache.entry(for: "synthetic-1")?.url == fresh)
        cache.remember([Self.syntheticTrack(url: old)])
        #expect(cache.entry(for: "synthetic-1")?.url == fresh)
        #expect(cache.usableURL(for: Self.syntheticTrack(url: old)) == fresh)
    }

    @Test("Invalidating a track forces a refetch for the same URL")
    func invalidate() {
        let cache = BandcampStreamURLCache(now: { Self.now })
        let url = Self.syntheticStreamURL(ts: String(Int(Self.now.timeIntervalSince1970) + 86400))
        let track = Self.syntheticTrack(url: url)
        #expect(cache.usableURL(for: track) == url)
        cache.invalidate(track.id)
        #expect(cache.usableURL(for: track) == nil)
        #expect(cache.unexpiredURL(for: track) == nil)
    }
}
