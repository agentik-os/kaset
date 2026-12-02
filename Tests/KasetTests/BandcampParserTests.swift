import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp parser", .tags(.parser))
struct BandcampParserTests {
    @Test("Search results map kinds and use the art id for release covers")
    func searchItems() throws {
        let album = try #require(BandcampParser.searchItem([
            "type": "a", "id": 2_850_405_326, "art_id": 129_544_889, "name": "Siete Emociones",
            "band_name": "Trømmel", "item_url_path": "https://tr-mmellive.bandcamp.com/album/siete-emociones",
            "img": "https://f4.bcbits.com/img/0129544889_3.jpg",
        ]))
        #expect(album.kind == .album)
        #expect(album.artURL?.absoluteString == "https://f4.bcbits.com/img/a0129544889_5.jpg")

        let label = try #require(BandcampParser.searchItem([
            "type": "b", "id": 1, "img_id": 22_100_783, "name": "Label", "is_label": true,
            "item_url_root": "https://label.bandcamp.com", "location": "Paris, France",
        ]))
        #expect(label.kind == .label)
        #expect(label.subtitle == "Paris, France")
        #expect(label.artURL?.absoluteString == "https://f4.bcbits.com/img/0022100783_5.jpg")
    }

    @Test("Discover items carry format, price and a clean URL")
    func discoverItem() throws {
        let item = try #require(BandcampParser.discoverItem([
            "itemId": 1, "itemType": "a", "title": "Feel", "albumArtist": "Kora & Madota",
            "itemUrl": "https://saisonsmusique.bandcamp.com/album/feel?from=discover_page",
            "primaryImage": ["imageId": 2_436_824_473, "isArt": true],
            "packageInfo": [["format": "vinyl"]],
            "price": ["amount": 1400, "currency": "EUR"],
            "releaseDate": "2026-12-01 00:00:00 UTC",
        ]))
        #expect(item.url.absoluteString == "https://saisonsmusique.bandcamp.com/album/feel")
        #expect(item.physicalFormat == "vinyl")
        #expect(item.artURL?.absoluteString == "https://f4.bcbits.com/img/a2436824473_5.jpg")
        #expect(item.subtitle?.contains("14") == true)
    }

    @Test("Album pages give streams, vinyl packages and tags")
    func albumPage() throws {
        let tralbum: [String: Any] = [
            "artist": "Kora & Madota", "art_id": 2_436_824_473, "item_type": "album",
            "album_release_date": "04 Dec 2026 00:00:00 GMT",
            "current": ["title": "Feel", "about": "Liner notes"],
            "trackinfo": [
                ["title": "Feel", "track_num": 1, "duration": 373.3, "track_id": 11, "file": ["mp3-128": "https://t4.bcbits.com/stream/x"]],
                ["title": "Feel (Remix)", "track_num": 2, "duration": 400, "track_id": 12],
            ],
            "packages": [
                ["id": 9, "type_id": 2, "type_name": "Vinyl LP", "price": 30.0, "currency": "CAD", "quantity_available": 89],
                ["id": 10, "type_id": 3, "type_name": "Compact Disc (CD)", "price": 12.0, "currency": "CAD", "quantity_available": 0],
            ],
        ]
        let json = String(decoding: try JSONSerialization.data(withJSONObject: tralbum), as: UTF8.self)
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let html = """
        <div data-tralbum="\(json)"></div>
        <a class="tag" href="/tag/minimal">minimal</a><a class="tag" href="/tag/deep-house">deep house</a>
        """
        let url = try #require(URL(string: "https://saisonsmusique.bandcamp.com/album/feel"))
        let album = try #require(BandcampParser.album(fromHTML: html, url: url))

        #expect(album.artist == "Kora & Madota")
        #expect(album.tracks.count == 2)
        #expect(album.tracks.filter(\.isStreamable).count == 1)
        #expect(album.packages.first?.isVinyl == true)
        #expect(album.packages.last?.isSoldOut == true)
        #expect(album.tags == ["minimal", "deep house"])
        #expect(album.bandURL?.absoluteString == "https://saisonsmusique.bandcamp.com")
        #expect(album.releaseDate != nil)
    }

    @Test("Artist pages list the discography grid")
    func bandPage() throws {
        let html = """
        <p id="band-name-location">
            <span class="title">TR&#216;MMEL</span>
            <span class="location secondaryText">Madrid, Spain</span>
        </p>
        <li class="music-grid-item" data-item-id="album-1"><a href="/album/the-motor"><div class="art"><img src="https://f4.bcbits.com/img/a0270443347_2.jpg" alt="" /></div><p class="title">The motor<br><span class="artist-override">Trømmel</span></p></a></li>
        <li class="music-grid-item" data-item-id="track-2"><a href="/track/kleine"><div class="art"><img class="lazy" data-original="https://f4.bcbits.com/img/a2511713757_2.jpg" /></div><p class="title">Kleine</p></a></li>
        """
        let root = try #require(URL(string: "https://tr-mmellive.bandcamp.com"))
        let band = try #require(BandcampParser.band(fromHTML: html, root: root))

        #expect(band.name == "TRØMMEL")
        #expect(band.location == "Madrid, Spain")
        #expect(band.releases.map(\.kind) == [.album, .track])
        #expect(band.releases.last?.artURL?.absoluteString == "https://f4.bcbits.com/img/a2511713757_5.jpg")
        #expect(band.releases.first?.url.absoluteString == "https://tr-mmellive.bandcamp.com/album/the-motor")
    }
}
