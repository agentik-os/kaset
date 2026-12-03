import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp follow feed", .tags(.parser))
struct BandcampFollowParserTests {
    private static var basementRow: [String: Any] {
        [
            "item_id": 2_797_638_442, "item_type": "album", "artist_name": "Aaron Swales",
            "band_name": "theBasement Discos", "title": "Mr Postman [CBR042]", "art_id": 3_636_714_356,
            "release_date": "27 Nov 2026 11:57:09 GMT", "is_purchasable": true, "band_id": 2_123_840_348,
        ]
    }

    private static var ghostlyRow: [String: Any] {
        [
            "item_id": 268_108_103, "item_type": "track", "artist_name": "Matthew Dear", "band_name": "Matthew Dear",
            "title": "Dizzy", "art_id": 906_766_185, "release_date": "11 Nov 2026 00:00:00 GMT", "band_id": 1_023_610_003,
        ]
    }

    private static var summaryJSON: [String: Any] {
        [
            "id": 2_797_638_442, "type": "a", "title": "Mr Postman [CBR042]", "tralbum_artist": "Aaron Swales",
            "art_id": 3_636_714_356, "release_date": 1_795_780_629, "is_preorder": false,
            "bandcamp_url": "https://thebasementdiscos.bandcamp.com/album/mr-postman-cbr042", "label": NSNull(),
        ]
    }

    private static func date(_ string: String) throws -> Date {
        try #require(BandcampParser.pageDate(string))
    }

    private static func entry(_ id: Int64, date: Date?, artist: String = "Artist") -> BandcampDiscographyEntry {
        BandcampDiscographyEntry(
            itemID: id, isTrack: false, title: "Release \(id)", artist: artist,
            bandID: 1, artID: nil, releaseDate: date
        )
    }

    private static func release(_ key: String, date: Date?) -> BandcampFollowRelease {
        let item = BandcampItem(
            id: "follow-\(key)", kind: .album, title: key,
            url: URL(string: "https://example.bandcamp.com/album/\(key)") ?? URL(fileURLWithPath: "/"),
            tralbumKey: key
        )
        return BandcampFollowRelease(item: item, releaseDate: date, isPreorder: false, sourceName: "Source")
    }

    @Test("band_details discography rows map to entries")
    func discography() throws {
        let fallbackRow: [String: Any] = [
            "item_id": 1, "item_type": "album", "artist_name": NSNull(), "band_name": "theBasement Discos",
            "title": "Label comp", "art_id": 2, "release_date": "01 Oct 2026 00:00:00 GMT", "band_id": 2_123_840_348,
        ]
        let missingID: [String: Any] = ["item_type": "album", "title": "No id", "band_id": 1]
        let entries = BandcampFollowParser.discography([
            "discography": [Self.basementRow, Self.ghostlyRow, fallbackRow, missingID],
        ])
        #expect(entries.count == 3)

        let album = try #require(entries.first)
        #expect(album.key == "a2797638442")
        #expect(album.artist == "Aaron Swales")
        #expect(album.bandID == 2_123_840_348)
        #expect(album.artID == 3_636_714_356)
        #expect(album.releaseDate == Date(timeIntervalSince1970: 1_795_780_629))

        let track = entries[1]
        #expect(track.isTrack)
        #expect(track.key == "t268108103")
        #expect(track.tralbumType == "t")
        #expect(try track.releaseDate == Self.date("11 Nov 2026 00:00:00 GMT"))

        #expect(entries[2].artist == "theBasement Discos")
    }

    @Test("newest picks the most recent entries, nil dates last, stable order")
    func newest() throws {
        let oldest = try Self.date("01 Jan 2020 00:00:00 GMT")
        let middle = try Self.date("01 Jun 2025 00:00:00 GMT")
        let newest = try Self.date("27 Nov 2026 11:57:09 GMT")
        let shuffled = [
            Self.entry(1, date: oldest), Self.entry(2, date: nil), Self.entry(3, date: newest),
            Self.entry(4, date: middle), Self.entry(5, date: nil), Self.entry(6, date: middle),
        ]
        #expect(BandcampFollowParser.newest(shuffled, limit: 3).map(\.itemID) == [3, 4, 6])
        #expect(BandcampFollowParser.newest(shuffled, limit: 10).map(\.itemID) == [3, 4, 6, 1, 2, 5])
        #expect(BandcampFollowParser.newest(shuffled, limit: 0).isEmpty)
    }

    @Test("tralbum_details gives the release URL, or nil on an error")
    func tralbumSummary() throws {
        let summary = try #require(BandcampFollowParser.tralbumSummary(Self.summaryJSON))
        #expect(summary.url.absoluteString == "https://thebasementdiscos.bandcamp.com/album/mr-postman-cbr042")
        #expect(summary.releaseDate == Date(timeIntervalSince1970: 1_795_780_629))
        #expect(summary.isPreorder == false)
        #expect(summary.title == "Mr Postman [CBR042]")

        #expect(BandcampFollowParser.tralbumSummary([
            "error": true, "error_message": "No such tralbum for band 1: 1",
        ]) == nil)
        #expect(BandcampFollowParser.tralbumSummary(["title": "No URL"]) == nil)
    }

    @Test("A follow release uses the summary URL and flags pre-orders and label follows")
    func release() throws {
        let entries = BandcampFollowParser.discography(["discography": [Self.basementRow]])
        let entry = try #require(entries.first)
        let summary = try #require(BandcampFollowParser.tralbumSummary(Self.summaryJSON))
        let now = try Self.date("01 Dec 2026 00:00:00 GMT")

        let fromLabel = BandcampFollowParser.release(
            entry: entry, summary: summary, sourceName: "theBasement Discos", now: now
        )
        #expect(fromLabel.item.url.absoluteString == "https://thebasementdiscos.bandcamp.com/album/mr-postman-cbr042")
        #expect(fromLabel.item.artURL?.absoluteString == "https://f4.bcbits.com/img/a3636714356_5.jpg")
        #expect(fromLabel.item.tralbumKey == "a2797638442")
        #expect(fromLabel.item.kind == .album)
        #expect(fromLabel.item.artist == "Aaron Swales")
        #expect(fromLabel.id == "a2797638442")
        #expect(fromLabel.isPreorder == false)
        #expect(fromLabel.item.subtitle?.contains("theBasement Discos") == true)
        #expect(fromLabel.item.subtitle?.contains("Pre-order") == false)

        let earlier = try Self.date("01 Nov 2026 00:00:00 GMT")
        let fromArtist = BandcampFollowParser.release(
            entry: entry, summary: summary, sourceName: "Aaron Swales", now: earlier
        )
        #expect(fromArtist.isPreorder)
        #expect(fromArtist.item.subtitle?.contains("Pre-order") == true)
        #expect(fromArtist.item.subtitle?.contains("theBasement Discos") == false)

        let flagged = BandcampTralbumSummary(url: summary.url, title: nil, releaseDate: nil, isPreorder: true)
        let preorder = BandcampFollowParser.release(entry: entry, summary: flagged, sourceName: "Aaron Swales", now: now)
        #expect(preorder.isPreorder)
        #expect(preorder.item.title == "Mr Postman [CBR042]")
        #expect(preorder.item.subtitle?.hasPrefix("Pre-order") == true)
    }

    @Test("Release days are shown as the GMT day Bandcamp gives, whatever the local time zone")
    func dayText() throws {
        let midnight = try Self.date("11 Dec 2026 00:00:00 GMT")
        let lateSameDay = try Self.date("11 Dec 2026 23:59:00 GMT")
        let dayBefore = try Self.date("10 Dec 2026 23:59:00 GMT")
        #expect(BandcampParser.dayText(midnight) == BandcampParser.dayText(lateSameDay))
        #expect(BandcampParser.dayText(midnight) != BandcampParser.dayText(dayBefore))
        #expect(BandcampParser.dayText(midnight).contains("11"))
    }

    @Test("merge dedupes by tralbum key and sorts newest first")
    func merge() throws {
        let old = try Self.date("01 Jan 2025 00:00:00 GMT")
        let new = try Self.date("27 Nov 2026 11:57:09 GMT")
        let mid = try Self.date("01 Jun 2026 00:00:00 GMT")
        let merged = BandcampFollowParser.merge([
            [Self.release("a1", date: old), Self.release("a2", date: new)],
            [Self.release("a2", date: new), Self.release("t3", date: nil), Self.release("a4", date: mid)],
        ])
        #expect(merged.map(\.id) == ["a2", "a4", "a1", "t3"])
    }
}
