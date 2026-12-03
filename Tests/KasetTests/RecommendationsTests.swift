import Foundation
import Testing
@testable import Kaset

@Suite("Recommendations", .tags(.parser))
struct RecommendationsTests {
    private static let recommendationBlock = """
    <li class="recommended-album footer-cc"
        id="id-3792060617"
        data-trackid="955467746"
        data-audiourl="{&quot;mp3-128&quot;:&quot;https://bandcamp.com/stream_redirect?enc=mp3-128&amp;track_id=955467746&quot;}"
        data-albumtitle="Hooked EP"
        data-albumid="3792060617"
        data-artist="Kolter"
        data-artistid="1392192937"
        data-from="footer-cc-a1228047017">
        <div class="album-art-container"><picture>
            <img class="album-art" src="https://f4.bcbits.com/img/a772174284_1x1_120.jpg">
        </picture></div>
        <p class="title-and-artist">
            <a class="album-link" href="https://kolter.bandcamp.com/album/hooked-ep?from=footer-cc-a1228047017"><span class="release-title">Hooked EP</span></a>
        </p>
        <div class="album-details">
            <p class="supporters-text">supported by 11 fans who also own “TOMA TODO”</p>
            <p class="comment"><span class="comment-contents">only big tunes </span><span class="comment-author">bloemusiclovesu</span></p>
        </div>
    </li>
    <li class="recommended-album footer-cc" data-albumid="3812637427" data-albumtitle="XPRESS Edits Vol.17" data-artist="Various Artists" data-artistid="4070279172">
        <img class="album-art" src="https://f4.bcbits.com/img/a2270665229_1x1_120.jpg">
        <a class="album-link" href="https://thediscoexpress.bandcamp.com/album/xpress-edits-vol-17?from=footer-cc-a1">x</a>
    </li>
    """

    @Test("Album page recommendations keep the release, the preview track and the fan comment")
    func albumRecommendations() throws {
        let recommendations = BandcampRecommendationsParser.recommendations(fromAlbumHTML: Self.recommendationBlock)
        #expect(recommendations.count == 2)
        let first = try #require(recommendations.first)
        #expect(first.item.url.absoluteString == "https://kolter.bandcamp.com/album/hooked-ep")
        #expect(first.item.tralbumKey == "a3792060617")
        #expect(first.item.artURL?.absoluteString == "https://f4.bcbits.com/img/a772174284_5.jpg")
        #expect(first.comment == "only big tunes")
        #expect(first.commentAuthor == "bloemusiclovesu")
        #expect(first.previewTrack?.streamURL?.absoluteString.contains("track_id=955467746") == true)
        #expect(recommendations.last?.previewTrack == nil)
    }

    @Test("Similar sellers group recommendations by Bandcamp page and name compilations after the label")
    func similarSellers() {
        let recommendations = BandcampRecommendationsParser.recommendations(fromAlbumHTML: Self.recommendationBlock)
        let sellers = BandcampRecommendationsParser.similarSellers(from: recommendations + recommendations.prefix(1), excludingHosts: [])
        #expect(sellers.first?.item.title == "Kolter")
        #expect(sellers.first?.occurrences == 2)
        #expect(sellers.first?.item.url.absoluteString == "https://kolter.bandcamp.com")
        #expect(sellers.last?.item.kind == .label)
        #expect(sellers.last?.item.title == "Thediscoexpress")

        let excluded = BandcampRecommendationsParser.similarSellers(from: recommendations, excludingHosts: ["kolter.bandcamp.com"])
        #expect(excluded.map(\.item.title) == ["Thediscoexpress"])
    }

    @Test("Supporters merge reviews and thumbs without duplicates")
    func supporters() {
        let json: [String: Any] = [
            "reviews": [["fan_id": 1, "name": "Ana", "username": "ana", "url": "https://bandcamp.com/ana", "why": "Huge record", "image_id": 5]],
            "thumbs": [
                ["fan_id": 1, "name": "Ana", "username": "ana", "url": "https://bandcamp.com/ana", "image_id": 5],
                ["fan_id": 3_988_977, "name": "", "username": "kiryushiki", "url": "https://bandcamp.com/kiryushiki", "image_id": 27_158_539],
            ],
        ]
        let supporters = BandcampRecommendationsParser.supporters(json)
        #expect(supporters.count == 2)
        #expect(supporters.first?.review == "Huge record")
        #expect(supporters.last?.fan.title == "kiryushiki")
        #expect(supporters.last?.fan.route == .fan(supporters[1].fan.url))
    }

    @Test("For you ranks releases recommended by several records first and skips what you own")
    func forYouRanking() {
        let recommendations = BandcampRecommendationsParser.recommendations(fromAlbumHTML: Self.recommendationBlock)
        let kolter = recommendations[0]
        let xpress = recommendations[1]
        let ranked = BandcampForYouRanking.rank([[xpress, kolter], [kolter]], excludingKeys: [])
        #expect(ranked.map(\.id) == [kolter.id, xpress.id])
        let owned = BandcampForYouRanking.rank([[xpress, kolter]], excludingKeys: ["a3792060617"])
        #expect(owned.map(\.id) == [xpress.id])
    }

    @Test("Featured channel shelves come from grid channel renderers")
    func featuredChannels() {
        let data: [String: Any] = ["contents": ["tabs": [[
            "shelfRenderer": [
                "title": ["runs": [["text": "My favorite channels"]]],
                "content": ["horizontalListRenderer": ["items": [
                    ["gridChannelRenderer": [
                        "channelId": "UCY1kMZp36IQSyNx_9h4mpCg", "title": ["simpleText": "Mark Rober"],
                        "subscriberCountText": ["simpleText": "88M subscribers"],
                    ]],
                    ["gridChannelRenderer": ["channelId": "UCself", "title": ["simpleText": "Self"]]],
                ]]],
            ],
        ], [
            "shelfRenderer": ["title": ["simpleText": "Popular videos"], "content": ["horizontalListRenderer": ["items": []]]],
        ]]]]
        let shelves = ChannelRecommendationsParser.featuredShelves(from: data, excluding: "UCself")
        #expect(shelves.count == 1)
        #expect(shelves.first?.title == "My favorite channels")
        #expect(shelves.first?.channels.map(\.name) == ["Mark Rober"])
    }

    @Test("Similar channels count each related list once and skip excluded channels")
    func similarChannels() {
        func video(_ id: String, channel: String) -> YouTubeVideo {
            YouTubeVideo(videoId: id, title: id, channelName: channel, channelId: channel)
        }
        let lists = [
            [video("1", channel: "A"), video("2", channel: "A"), video("3", channel: "B")],
            [video("4", channel: "B"), video("5", channel: "self")],
            [video("6", channel: "B"), video("7", channel: "C")],
        ]
        let ranked = ChannelRecommendationsParser.rankSimilar(relatedLists: lists, excluding: ["self"])
        #expect(ranked.map(\.channelId) == ["B", "A", "C"])
        #expect(ranked.first?.occurrences == 3)
    }
}
