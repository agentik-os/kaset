import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp For you parser", .tags(.parser))
struct BandcampForYouParserTests {
    @Test("Supporters count reads every locale and skips the quoted title")
    func supportersCount() {
        #expect(BandcampForYouParser.supportersCount(from: "supported by 690 fans who also own “Hooked EP”") == 690)
        #expect(BandcampForYouParser.supportersCount(from: "appuyé par 1\u{00A0}234 fans qui ont aussi acheté « EP 2 »") == 1234)
        #expect(BandcampForYouParser.supportersCount(from: "appuyé par 1\u{202F}234 fans qui ont aussi acheté « EP 2 »") == 1234)
        #expect(BandcampForYouParser.supportersCount(from: "“Hooked EP 2” のサポーター: 690人") == 690)
        #expect(BandcampForYouParser.supportersCount(from: "supported by 12,345 fans who also own “1999”") == 12345)
        #expect(BandcampForYouParser.supportersCount(from: "unterstützt von 2.500 Fans, die auch „Album 3“ besitzen") == 2500)
        #expect(BandcampForYouParser.supportersCount(from: nil) == nil)
        #expect(BandcampForYouParser.supportersCount(from: "") == nil)
        #expect(BandcampForYouParser.supportersCount(from: "supported by fans") == nil)
    }

    @Test("Vinyl package titles are recognised", arguments: [
        ("2 x 12\" Vinyl - SNFLP005 (Limited Colored Vinyl Edition)", true),
        ("12\" Black", true),
        ("LP + download", true),
        ("2x12 gatefold", true),
        ("7” single", true),
        ("Dubplate", true),
        ("Cassette", false),
        ("Compact Disc (CD)", false),
        ("T-Shirt / Apparel", false),
        ("Help me", false),
    ])
    func vinylTitles(title: String, expected: Bool) {
        #expect(BandcampForYouParser.isVinylPackageTitle(title) == expected)
    }

    static var tralbumJSON: [String: Any] {
        [
            "id": NSNumber(value: 2_597_268_717),
            "type": "a",
            "title": "5 Years Of Shall Not Fade LP",
            "release_date": NSNumber(value: 1_605_830_400),
            "is_preorder": false,
            "art_id": NSNumber(value: 1_994_136_387),
            "band": ["band_id": NSNumber(value: 2_363_429_234), "name": "Shall Not Fade", "location": "UK"],
            "tralbum_artist": "Various Artists",
            "label": NSNull(),
            "bandcamp_url": "https://shallnotfade.co.uk/album/5-years-of-shall-not-fade-lp",
            "featured_track_id": NSNumber(value: 2_920_956_591),
            "merch_sold_out": true,
            "package_details_lite": [
                "2306211219": ["title": "2 x 12\" Vinyl - SNFLP005 (Limited Colored Vinyl Edition)", "image_ids": [21_709_608]],
                "1": ["title": "Tote bag", "image_ids": []],
            ],
            "tags": [
                ["name": "Deep House", "norm_name": "deep-house", "isloc": false],
                ["name": "United Kingdom", "norm_name": "united-kingdom", "isloc": true],
            ],
            "tracks": [
                [
                    "track_id": NSNumber(value: 1),
                    "title": "Intro",
                    "duration": NSNumber(value: 10.0),
                    "band_name": "Shall Not Fade",
                    "streaming_url": NSNull(),
                ],
                [
                    "track_id": NSNumber(value: 2_920_956_591),
                    "title": "I'm Not Afraid (Baltra Remix)",
                    "duration": NSNumber(value: 348.33),
                    "band_name": "Baltra",
                    "streaming_url": ["mp3-128": "https://bandcamp.com/stream_redirect?enc=mp3-128&track_id=2920956591&ts=1&t=REDACTED"],
                    "track_url": "https://shallnotfade.co.uk/track/im-not-afraid",
                ],
            ],
        ]
    }

    @Test("tralbum_details gives date, tags, vinyl packages, featured stream and the custom domain URL")
    func tralbumDetails() throws {
        let details = try #require(BandcampForYouParser.tralbumDetails(Self.tralbumJSON))
        #expect(details.key == "a2597268717")
        #expect(details.bandID == 2_363_429_234)
        #expect(details.sellerName == "Shall Not Fade")
        #expect(details.artist == "Various Artists")
        #expect(details.label == nil)
        #expect(details.releaseDate == Date(timeIntervalSince1970: 1_605_830_400))
        #expect(details.url.absoluteString == "https://shallnotfade.co.uk/album/5-years-of-shall-not-fade-lp")
        #expect(details.tags.map(\.slug) == ["deep-house", "united-kingdom"])
        #expect(details.tags.last?.isLocation == true)
        #expect(details.isVinyl)
        #expect(details.vinylTitles.count == 1)
        #expect(details.merchSoldOut)
        #expect(details.featured?.id == "2920956591")
        #expect(details.featured?.artist == "Baltra")
        #expect(details.featured?.streamURL?.absoluteString.contains("track_id=2920956591") == true)
        #expect(details.featured?.albumURL == details.url)
    }

    @Test("tralbum_details with an error flag gives nothing")
    func tralbumError() {
        #expect(BandcampForYouParser.tralbumDetails(["error": true, "error_message": "No such tralbum"]) == nil)
    }

    static var discoverJSON: [String: Any] {
        [
            "itemId": NSNumber(value: 1_684_408_535),
            "itemType": "a",
            "title": "Oslo #2",
            "bandName": "Deep Cuts",
            "bandId": NSNumber(value: 672_629_990),
            "albumArtist": "[Uncredited TTJ] - Various Artist",
            "itemUrl": "https://deepcutsvinyl.bandcamp.com/album/oslo-2?from=discover_page",
            "releaseDate": "2025-05-22 00:00:00 UTC",
            "packageInfo": [["format": "vinyl", "typeId": NSNumber(value: 2), "title": "Vinyl 12\""]],
            "primaryImage": ["imageId": NSNumber(value: 2_530_231_156), "isArt": true],
            "isOwned": NSNull(),
            "isWishlisted": NSNull(),
            "playerData": [
                "id": NSNumber(value: 3_462_166_505),
                "title": "Under My Dub",
                "duration": NSNumber(value: 75.14),
                "isStreamingDisabled": false,
                "streamUrl": "https://t4.bcbits.com/stream/REDACTED/mp3-128/3462166505?p=0&ts=1&t=REDACTED&token=REDACTED",
            ],
        ]
    }

    @Test("discover_web results become picks with key, vinyl flag, date and preview")
    func discoverPick() throws {
        let tag = BandcampForYouTag(name: "deep house", slug: "deep-house", isLocation: false)
        let pick = try #require(BandcampForYouParser.discoverPick(Self.discoverJSON, tag: tag, slice: "rand"))
        #expect(pick.id == "a1684408535")
        #expect(pick.item.tralbumKey == "a1684408535")
        #expect(pick.item.url.absoluteString == "https://deepcutsvinyl.bandcamp.com/album/oslo-2")
        #expect(pick.isVinyl)
        #expect(pick.artistID == "672629990")
        #expect(pick.preview?.id == "3462166505")
        #expect(pick.preview?.albumURL == pick.item.url)
        let components = Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "UTC") ?? .gmt, from: try #require(pick.releaseDate))
        #expect(components.year == 2025)
        #expect(components.month == 5)
        #expect(components.day == 22)
        #expect(pick.source == .discover(tag: tag, slice: "rand"))

        var disabled = Self.discoverJSON
        var player = try #require(disabled["playerData"] as? [String: Any])
        player["isStreamingDisabled"] = true
        disabled["playerData"] = player
        #expect(BandcampForYouParser.discoverPick(disabled, tag: tag, slice: "top")?.preview == nil)
    }

    @Test("Seed tags drop locations, the seller name and generic tags")
    func seedTags() {
        let tags = [
            BandcampTag(name: "tech house", slug: "tech-house"),
            BandcampTag(name: "Cologne", slug: "cologne"),
            BandcampTag(name: "kolter", slug: "kolter"),
            BandcampTag(name: "electronic", slug: "electronic"),
            BandcampTag(name: "shall not fade", slug: "shall-not-fade"),
            BandcampTag(name: "deep house", slug: "deep-house"),
            BandcampTag(name: "deep house", slug: "deep-house"),
        ]
        let profile = BandcampForYouParser.seedTags(tags, sellerName: "Kolter", host: "shallnotfade.bandcamp.com")
        #expect(profile.map(\.slug) == ["tech-house", "deep-house"])
    }

    @Test("Recommendation blocks keep the parsed supporters count and the fan quote")
    func recommendationPicks() throws {
        let block = """
        <li class="recommended-album footer-cc" data-trackid="955467746" data-audiourl="{&quot;mp3-128&quot;:&quot;https://bandcamp.com/stream_redirect?enc=mp3-128&amp;track_id=955467746&quot;}" data-albumtitle="Hooked EP" data-albumid="3792060617" data-artist="Kolter" data-artistid="1392192937">
            <img class="album-art" src="https://f4.bcbits.com/img/a772174284_1x1_120.jpg">
            <a class="album-link" href="https://kolter.bandcamp.com/album/hooked-ep?from=footer-cc-a1">x</a>
            <p class="supporters-text">appuyé par 1&#160;234 fans qui ont aussi acheté « TOMA TODO »</p>
            <p class="comment"><span class="comment-contents">only big tunes </span><span class="comment-author">bloe</span></p>
        </li>
        """
        let recommendations = BandcampRecommendationsParser.recommendations(fromAlbumHTML: block)
        let pick = try #require(BandcampForYouParser.recommendationPicks(recommendations).first?.pick)
        #expect(pick.id == "a3792060617")
        #expect(pick.supportersCount == 1234)
        #expect(pick.quote == .fanQuote(text: "only big tunes", author: "bloe"))
        #expect(pick.preview != nil)
    }
}
