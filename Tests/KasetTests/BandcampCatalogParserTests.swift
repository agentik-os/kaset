import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp catalog parser", .tags(.parser))
struct BandcampCatalogParserTests {
    private static var deepJungleBand: [String: Any] {
        [
            "id": 163_754_169, "name": "Deep Jungle Records", "bandcamp_url": "https://deepjungle.bandcamp.com",
            "bio_image_id": 16_112_664, "location": "England, UK",
            "artists": [
                ["id": 674_574_295, "name": "Harmony", "image_id": 28_041_912, "featured_date": 0, "location": "London, UK"],
            ],
            "discography": [
                [
                    "item_id": 3_075_711_471, "item_type": "album", "artist_name": "Artificial Red",
                    "band_name": "Deep Jungle Records", "title": "DAT132 Artificial Red - All Dancers",
                    "art_id": 3_005_641_106, "release_date": "06 Nov 2026 10:00:37 GMT", "band_id": 163_754_169,
                ],
            ],
            "merch": [
                ["id": 1, "type_id": 1, "type_name": "Compact Disc (CD)", "download_type": "a", "download_id": 42, "in_stock": true],
                ["id": 2, "type_id": 19, "type_name": "T-Shirt/Shirt", "download_type": NSNull(), "download_id": 0],
                ["id": 3, "type_id": 20, "type_name": "Sweater/Hoodie", "download_type": "a", "download_id": 43],
            ],
        ]
    }

    private static func artistRow(_ id: Int, artist: String?, band: String = "Noisia") -> [String: Any] {
        [
            "item_id": id, "item_type": "album", "artist_name": artist ?? NSNull(), "band_name": band,
            "title": "Release \(id)", "release_date": "01 Oct 2026 00:00:00 GMT", "band_id": 9,
        ]
    }

    private static var noisiaBand: [String: Any] {
        [
            "id": 9, "name": "Noisia", "bandcamp_url": "https://noisia.bandcamp.com/", "artists": [],
            "discography": [
                Self.artistRow(1, artist: "Noisia"), Self.artistRow(2, artist: nil),
                Self.artistRow(3, artist: "Noisia"), Self.artistRow(4, artist: "Guest"),
            ],
            "merch": [
                ["id": 3_044_670_874, "type_id": 2, "type_name": "Vinyl LP", "download_type": "a", "download_id": 1_510_428_467],
            ],
        ]
    }

    private static var dat132: [String: Any] {
        [
            "id": 3_075_711_471, "type": "a", "title": "DAT132 Artificial Red - All Dancers",
            "tralbum_artist": "Artificial Red", "release_date": 1_793_959_237, "is_preorder": false,
            "art_id": 3_005_641_106, "label": NSNull(), "label_id": NSNull(),
            "bandcamp_url": "https://deepjungle.bandcamp.com/album/dat132?from=test",
            "band": ["band_id": 163_754_169, "name": "Deep Jungle Records"],
            "package_details_lite": [
                "1842790106": ["title": "Artificial Red - All Dancers (12\" Black Vinyl)", "image_ids": [1]],
                "590672565": ["title": "Artificial Red - Yellow (12\" Special)", "image_ids": [2]],
            ],
            "tags": [
                ["name": "Jungle DnB", "norm_name": "jungle-dnb", "isloc": false],
                ["name": "United Kingdom", "norm_name": "united-kingdom", "isloc": true],
            ],
            "tracks": [
                [
                    "track_id": 11, "title": "All Dancers", "track_num": 1, "duration": 370.172, "band_name": "Deep Jungle Records",
                    "is_streamable": true,
                    "streaming_url": ["mp3-128": "https://bandcamp.com/stream_redirect?enc=mp3-128&track_id=11&ts=1&t=REDACTED"],
                ],
                ["track_id": 12, "title": "Shimmer", "is_streamable": false, "streaming_url": NSNull()],
            ],
        ]
    }

    private static var resonance: [String: Any] {
        [
            "id": 77, "type": "a", "title": "The Resonance VIII", "tralbum_artist": "Noisia", "release_date": 1_700_000_000,
            "label": "VISION", "label_id": 4_289_352_950, "bandcamp_url": "https://noisia.bandcamp.com/album/the-resonance-viii",
            "band": ["band_id": 9, "name": "Noisia"], "package_details_lite": [:], "tags": [],
        ]
    }

    @Test("A label's band_details gives a roster, the label flag and merch formats")
    func labelBandDetails() throws {
        let band = try #require(BandcampCatalogParser.bandDetails(Self.deepJungleBand))
        #expect(band.bandID == 163_754_169)
        #expect(band.url.absoluteString == "https://deepjungle.bandcamp.com")
        #expect(band.roster.map(\.bandID) == [674_574_295])
        #expect(band.roster.first?.name == "Harmony")
        #expect(band.isLabel)
        #expect(band.entries.map(\.key) == ["a3075711471"])
        #expect(band.merchFormats[42] == [.cd])
        #expect(band.merchFormats[43] == nil)
    }

    @Test("An artist's band_details is not a label and maps vinyl merch")
    func artistBandDetails() throws {
        let band = try #require(BandcampCatalogParser.bandDetails(Self.noisiaBand))
        #expect(!band.isLabel)
        #expect(band.merchFormats[1_510_428_467] == [.vinyl])
        #expect(band.url.absoluteString == "https://noisia.bandcamp.com")
    }

    @Test("Mostly other artists on a page makes it a label, with at least four rows")
    func labelHeuristic() {
        let others = (1 ... 4).map { Self.artistRow($0, artist: "Other \($0)", band: "Label") }
        #expect(BandcampCatalogParser.isLabel(roster: [], rows: others))
        #expect(!BandcampCatalogParser.isLabel(roster: [], rows: Array(others.prefix(3))))
    }

    @Test("An error answer gives no band")
    func bandError() {
        #expect(BandcampCatalogParser.bandDetails(["error": true]) == nil)
    }

    @Test("DAT132 gives vinyl, genre tags only and no label")
    func vinylRelease() throws {
        let details = try #require(BandcampCatalogParser.releaseDetails(Self.dat132))
        #expect(details.key == "a3075711471")
        #expect(details.formats == [.vinyl])
        #expect(details.tagSlugs == ["jungle-dnb"])
        #expect(details.locationTags.map(\.slug) == ["united-kingdom"])
        #expect(details.labelName == nil)
        #expect(details.labelID == nil)
        #expect(details.url.absoluteString == "https://deepjungle.bandcamp.com/album/dat132")
        #expect(details.sellerName == "Deep Jungle Records")
        #expect(details.bandID == 163_754_169)
        #expect(details.releaseDate == Date(timeIntervalSince1970: 1_793_959_237))
        #expect(details.badgeText == BandcampFormat.vinyl.label)
    }

    @Test("A digital-only release keeps its label")
    func digitalRelease() throws {
        let details = try #require(BandcampCatalogParser.releaseDetails(Self.resonance))
        #expect(details.formats.isEmpty)
        #expect(details.isDigitalOnly)
        #expect(details.labelName == "VISION")
        #expect(details.labelID == 4_289_352_950)
    }

    @Test("Merch formats join the package formats")
    func merchJoinsPackages() throws {
        let details = try #require(BandcampCatalogParser.releaseDetails(Self.resonance, merchFormats: [.cassette]))
        #expect(details.formats == [.cassette])
    }

    @Test("A track gives a t key")
    func trackRelease() throws {
        var json = Self.resonance
        json["type"] = "t"
        json["bandcamp_url"] = "https://noisia.bandcamp.com/track/one"
        let details = try #require(BandcampCatalogParser.releaseDetails(json))
        #expect(details.key == "t77")
        #expect(details.isTrack)
    }

    @Test("An error answer gives no release")
    func releaseError() {
        #expect(BandcampCatalogParser.releaseDetails(["error": true]) == nil)
    }

    @Test("Only streamable tracks become previews")
    func streamableTracks() {
        let tracks = BandcampCatalogParser.streamableTracks(Self.dat132)
        #expect(tracks.map(\.id) == ["11"])
        #expect(tracks.first?.artist == "Artificial Red")
        #expect(tracks.first?.albumURL?.absoluteString == "https://deepjungle.bandcamp.com/album/dat132")
    }

    @Test("Package titles map to formats with whole-word rules", arguments: [
        ("12\" Black Vinyl", [BandcampPhysicalFormat.vinyl]),
        ("2xLP gatefold", [.vinyl]),
        ("2 x 12 bundle", [.vinyl]),
        ("Dubplate special", [.vinyl]),
        ("Limited Cassette", [.cassette]),
        ("Tape edition", [.cassette]),
        ("Compact Disc", [.cd]),
        ("CD", [.cd]),
        ("CDr in a sleeve", [.cd]),
        ("CDJ edits USB", [.other]),
        ("Mixtape zine", [.other]),
        ("Poster", [.other]),
    ])
    func packageFormats(title: String, expected: [BandcampPhysicalFormat]) {
        #expect(BandcampCatalogParser.formats(fromPackageTitles: [title]) == Set(expected))
    }

    @Test("Merch type names map to music formats only")
    func merchTypeNames() {
        #expect(BandcampCatalogParser.format(ofMerchTypeName: "2 x Vinyl LP") == .vinyl)
        #expect(BandcampCatalogParser.format(ofMerchTypeName: "Vinyl Box Set") == .vinyl)
        #expect(BandcampCatalogParser.format(ofMerchTypeName: "USB Flash Drive") == .other)
        #expect(BandcampCatalogParser.format(ofMerchTypeName: "T-Shirt/Shirt") == nil)
        #expect(BandcampCatalogParser.isVinylPackageTitle("10\" Picture disc"))
        #expect(!BandcampCatalogParser.isVinylPackageTitle("Digital album"))
    }

    @Test("Supporter counts are read in every language")
    func supporterCounts() {
        #expect(BandcampCatalogParser.supportersCount("supported by 87 fans who also own “DAT132 Artificial Red”") == 87)
        #expect(BandcampCatalogParser.supportersCount("supported by 1,204 fans who also own “X 2”") == 1204)
        #expect(BandcampCatalogParser.supportersCount("appuyé par 1\u{00A0}234 fans qui ont aussi acheté « EP 2 »") == 1234)
        #expect(BandcampCatalogParser.supportersCount("“Hooked EP 2” のサポーター: 690人") == 690)
        #expect(BandcampCatalogParser.supportersCount(nil) == nil)
        #expect(BandcampCatalogParser.supportersCount("no number here") == nil)
    }

    @Test("Release details round-trip through JSON without any stream URL")
    func codableRoundTrip() throws {
        let details = try #require(BandcampCatalogParser.releaseDetails(Self.dat132))
        let data = try JSONEncoder().encode(details)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("stream_redirect"))
        #expect(try JSONDecoder().decode(BandcampReleaseDetails.self, from: data) == details)
        let band = try #require(BandcampCatalogParser.bandDetails(Self.deepJungleBand))
        #expect(try JSONDecoder().decode(BandcampBandDetails.self, from: JSONEncoder().encode(band)) == band)
    }
}
