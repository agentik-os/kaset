import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp release queue")
struct BandcampReleaseQueueTests {
    private static func album(_ title: String, daysAgo: Int?, vinyl: Bool = false, tracks: [String]) -> BandcampAlbum {
        let url = URL(string: "https://label.bandcamp.com/album/\(title.lowercased())") ?? URL(fileURLWithPath: "/")
        return BandcampAlbum(
            title: title,
            artist: "Artist",
            url: url,
            artURL: nil,
            releaseDate: daysAgo.map { Date(timeIntervalSince1970: 1_700_000_000 - Double($0) * 86400) },
            about: nil,
            tags: [],
            tracks: tracks.map { id in
                BandcampTrack(
                    id: id,
                    title: id,
                    artist: "Artist",
                    trackNumber: nil,
                    duration: 300,
                    streamURL: id.hasPrefix("x") ? nil : URL(string: "https://example.com/\(id).mp3"),
                    albumTitle: title,
                    albumURL: url,
                    artURL: nil
                )
            },
            packages: vinyl
                ? [BandcampPackage(id: "p", typeID: 2, typeName: "Vinyl LP", title: nil, price: 20, currency: "EUR", isSoldOut: false)]
                : [],
            bandURL: nil,
            digitalPriceText: nil
        )
    }

    private static let page: [(position: Int, album: BandcampAlbum)] = [
        (0, album("Bravo", daysAgo: 10, vinyl: true, tracks: ["b1", "b2"])),
        (1, album("alpha", daysAgo: 400, tracks: ["a1"])),
        (2, album("Charlie", daysAgo: nil, vinyl: true, tracks: ["c1", "x-hidden"])),
        (3, album("Delta", daysAgo: 30, tracks: ["d1"])),
    ]

    @Test("Newest first sorts by release date and keeps undated releases last")
    func newestFirst() {
        let titles = BandcampReleaseQueue.ordered(Self.page, by: .newest, vinylOnly: false).map(\.title)
        #expect(titles == ["Bravo", "Delta", "alpha", "Charlie"])
    }

    @Test("Oldest first reverses the dated releases")
    func oldestFirst() {
        let titles = BandcampReleaseQueue.ordered(Self.page, by: .oldest, vinylOnly: false).map(\.title)
        #expect(titles == ["alpha", "Delta", "Bravo", "Charlie"])
    }

    @Test("Titles sort case-insensitively in both directions")
    func titles() {
        #expect(BandcampReleaseQueue.ordered(Self.page, by: .titleAscending, vinylOnly: false).map(\.title)
            == ["alpha", "Bravo", "Charlie", "Delta"])
        #expect(BandcampReleaseQueue.ordered(Self.page, by: .titleDescending, vinylOnly: false).map(\.title)
            == ["Delta", "Charlie", "Bravo", "alpha"])
    }

    @Test("Vinyl only keeps releases sold on vinyl")
    func vinylOnly() {
        let titles = BandcampReleaseQueue.ordered(Self.page, by: .newest, vinylOnly: true).map(\.title)
        #expect(titles == ["Bravo", "Charlie"])
    }

    @Test("The queue keeps streamable tracks only, without duplicates")
    func tracks() {
        let albums = BandcampReleaseQueue.ordered(Self.page, by: .titleAscending, vinylOnly: false)
        let ids = BandcampReleaseQueue.tracks(of: albums + albums).map(\.id)
        #expect(ids == ["a1", "b1", "b2", "c1", "d1"])
    }
}
