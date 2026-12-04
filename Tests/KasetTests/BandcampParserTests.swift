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
        let json = try String(decoding: JSONSerialization.data(withJSONObject: tralbum), as: UTF8.self)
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
        #expect(album.tagLinks.map(\.slug) == ["minimal", "deep-house"])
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

    @Test("The signed-in fan comes from the homepage identity")
    func homepageFan() throws {
        let blob = #"{"appData":{},"pageContext":{"identity":{"fanId":42,"fanUsername":"digger","fanImageId":7,"isLoggedIn":true}}}"#
            .replacingOccurrences(of: "\"", with: "&quot;")
        let html = #"<div id="HomepageApp" data-blob=""# + blob + #""></div>"#
        let fan = try #require(BandcampParser.fan(fromHomepageHTML: html))
        #expect(fan.id == 42)
        #expect(fan.profileURL?.absoluteString == "https://bandcamp.com/digger")

        let signedOut = #"<div id="HomepageApp" data-blob="{&quot;pageContext&quot;:{&quot;identity&quot;:{&quot;fanId&quot;:null}}}"></div>"#
        #expect(BandcampParser.fan(fromHomepageHTML: signedOut) == nil)
    }

    @Test("Collection and wishlist items keep their tralbum key, date and price")
    func libraryItems() throws {
        let json: [String: Any] = [
            "more_available": true,
            "last_token": "1743462262:218574077:a::",
            "items": [[
                "tralbum_id": 1_228_047_017, "tralbum_type": "a", "item_title": "TOMA TODO [TBX204]",
                "item_url": "https://thebasementdiscos.bandcamp.com/album/toma-todo-tbx204",
                "item_art_id": 2_239_959_405, "band_name": "Cabin Luv Affair",
                "added": "04 Apr 2025 13:40:32 GMT", "price": 4.0, "currency": "EUR",
            ]],
        ]
        let page = BandcampParser.libraryPage(json, kind: .wishlist)
        let item = try #require(page.items.first)
        #expect(page.nextToken == "1743462262:218574077:a::")
        #expect(item.tralbumKey == "a1228047017")
        #expect(item.kind == .album)
        #expect(item.artURL?.absoluteString == "https://f4.bcbits.com/img/a2239959405_5.jpg")
        #expect(item.subtitle?.contains("2025") == true)
        #expect(item.subtitle?.contains("4") == true)

        let last = BandcampParser.libraryPage(["more_available": false, "last_token": "x", "items": json["items"] ?? []], kind: .collection)
        #expect(last.nextToken == nil)
    }

    @Test("Followed artists build their Bandcamp URL and band key")
    func followedBands() throws {
        let page = BandcampParser.libraryPage([
            "more_available": false,
            "followeers": [[
                "band_id": 1_273_258_240, "image_id": 9_657_846, "name": "Pablo Bolivar",
                "url_hints": ["subdomain": "pablobolivar", "custom_domain": NSNull()], "location": "CB, Spain",
            ]],
        ], kind: .following)
        let band = try #require(page.items.first)
        #expect(band.url.absoluteString == "https://pablobolivar.bandcamp.com")
        #expect(band.tralbumKey == "b1273258240")
        #expect(band.kind == .band)
        #expect(band.artURL?.absoluteString == "https://f4.bcbits.com/img/0009657846_5.jpg")
    }

    @Test("Album pages expose the ids the wishlist needs")
    func albumIdentifiers() throws {
        let tralbum: [String: Any] = [
            "artist": "A", "id": 99, "item_type": "album", "is_purchased": true,
            "current": ["title": "T", "id": 99, "type": "album", "band_id": 5],
            "trackinfo": [],
        ]
        let json = try String(decoding: JSONSerialization.data(withJSONObject: tralbum), as: UTF8.self)
            .replacingOccurrences(of: "\"", with: "&quot;")
        let url = try #require(URL(string: "https://a.bandcamp.com/album/t"))
        let album = try #require(BandcampParser.album(fromHTML: #"<div data-tralbum=""# + json + #""></div>"#, url: url))
        #expect(album.tralbumKey == "a99")
        #expect(album.bandID == 5)
        #expect(album.isPurchased)

        let bandHTML = #"<meta property="og:site_name" content="A"><div data-band="{&quot;id&quot;:1273258240,&quot;name&quot;:&quot;A&quot;}"></div>"#
        let root = try #require(URL(string: "https://a.bandcamp.com"))
        #expect(BandcampParser.band(fromHTML: bandHTML, root: root)?.bandID == 1_273_258_240)
    }

    @Test("Album pages give the action crumbs from js-crumbs-data, either attribute order")
    func crumbs() throws {
        let crumbs = #"{&quot;collect_item_cb&quot;:&quot;|collect_item_cb|1|synthetic-a&quot;,&quot;uncollect_item_cb&quot;:&quot;|uncollect_item_cb|1|synthetic-b&quot;,&quot;count&quot;:3}"#
        let idFirst = #"<meta id="js-crumbs-data" data-crumbs=""# + crumbs + #"">"#
        #expect(BandcampParser.crumbs(fromHTML: idFirst) == [
            "collect_item_cb": "|collect_item_cb|1|synthetic-a",
            "uncollect_item_cb": "|uncollect_item_cb|1|synthetic-b",
        ])
        let dataFirst = #"<meta data-crumbs=""# + crumbs + #"" id="js-crumbs-data">"#
        #expect(BandcampParser.crumbs(fromHTML: dataFirst)["collect_item_cb"] == "|collect_item_cb|1|synthetic-a")
        #expect(BandcampParser.crumbs(fromHTML: "<html></html>").isEmpty)
        #expect(BandcampParser.crumbs(fromHTML: #"<meta id="js-crumbs-data" data-crumbs="not json">"#).isEmpty)

        let tralbum = #"{&quot;id&quot;:7,&quot;item_type&quot;:&quot;album&quot;,&quot;current&quot;:{&quot;title&quot;:&quot;S&quot;,&quot;id&quot;:7,&quot;type&quot;:&quot;album&quot;},&quot;trackinfo&quot;:[]}"#
        let page = idFirst + #"<div data-tralbum=""# + tralbum + #""></div>"#
        let url = try #require(URL(string: "https://synthetic-artist.bandcamp.com/album/s"))
        let album = try #require(BandcampParser.album(fromHTML: page, url: url))
        #expect(album.crumbs["collect_item_cb"] == "|collect_item_cb|1|synthetic-a")
    }

    @Test("Action forms are percent-encoded")
    func formEncoding() {
        #expect(BandcampClient.formEncode(["b": "x y", "a": "1&2"]) == "a=1%262&b=x%20y")
    }

    @Test("Fan pages give the fan id, name and shelf counts")
    func fanProfile() throws {
        let blob: [String: Any] = [
            "fan_data": [
                "trackpipe_url": "https://bandcamp.com/ramangill", "username": "ramangill", "name": "Arkatekt",
                "fan_id": 5_255_147, "location": NSNull(), "bio": "", "fav_genre": "Electronic",
                "photo": ["image_id": 31_979_538, "width": 913, "height": 913], "following_bands_count": 12,
            ],
            "collection_data": ["item_count": 52],
            "wishlist_data": ["item_count": 7],
        ]
        let json = try String(decoding: JSONSerialization.data(withJSONObject: blob), as: UTF8.self)
            .replacingOccurrences(of: "\"", with: "&quot;")
        let url = try #require(URL(string: "https://bandcamp.com/ramangill"))
        let profile = try #require(BandcampParser.fanProfile(fromHTML: #"<div id="pagedata" data-blob=""# + json + #""></div>"#, url: url))
        #expect(profile.fan.id == 5_255_147)
        #expect(profile.name == "Arkatekt")
        #expect(profile.bio == nil)
        #expect(profile.location == nil)
        #expect(profile.collectionCount == 52)
        #expect(profile.wishlistCount == 7)
        #expect(profile.imageURL?.absoluteString == "https://f4.bcbits.com/img/0031979538_42.jpg")
    }

    @Test("Followed fans and fan search results open fan pages")
    func fans() throws {
        let page = BandcampParser.libraryPage([
            "more_available": false,
            "followeers": [[
                "fan_id": 5_255_147, "image_id": 31_979_538, "trackpipe_url": "https://bandcamp.com/ramangill",
                "name": "Arkatekt", "location": NSNull(),
            ]],
        ], kind: .followingFans)
        let fan = try #require(page.items.first)
        #expect(fan.kind == .fan)
        #expect(fan.route == .fan(fan.url))
        #expect(fan.tralbumKey == "f5255147")

        let found = try #require(BandcampParser.searchItem([
            "type": "f", "id": 10_865_001, "name": "techno_ian_techno",
            "item_url_root": "https://bandcamp.com/techno_ian_techno", "img": "https://f4.bcbits.com/img/0036442938_3.jpg",
        ]))
        #expect(found.kind == .fan)
        #expect(found.route == .fan(found.url))
    }
}
