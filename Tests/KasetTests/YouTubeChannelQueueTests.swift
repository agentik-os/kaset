import Foundation
import Testing
@testable import Kaset

@Suite("YouTube channel queue", .serialized, .tags(.service), .timeLimit(.minutes(1)))
@MainActor
struct YouTubeChannelQueueTests {
    private let controller = MockYouTubeWatchPlaybackController()
    private let sut: YouTubePlayerService

    init() {
        self.sut = YouTubePlayerService(
            playbackController: self.controller,
            shouldPopOutOnNavigateAway: { true }
        )
    }

    private func queue(_ ids: [String]) -> YouTubeChannelQueue {
        YouTubeChannelQueue(
            channelId: "UC-test",
            channelName: "Test",
            order: YouTubeChannelPlaybackOrder(),
            videos: ids.map { MockYouTubeClient.makeVideo(videoId: $0) }
        )
    }

    @Test("Starting a queue requests the first video and locks up next to the channel")
    func startLocksUpNext() {
        self.sut.startChannelQueue(self.queue(["a", "b", "c"]))
        #expect(self.sut.watchRequest?.videoId == "a")

        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        self.sut.setUpNext([MockYouTubeClient.makeVideo(videoId: "other-channel")])

        #expect(self.sut.channelQueue != nil)
        #expect(self.sut.upNext.map(\.videoId) == ["b", "c"])
    }

    @Test("A finished video advances to the next channel video")
    func endAdvancesWithinQueue() {
        self.sut.startChannelQueue(self.queue(["a", "b"]))
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))

        #expect(self.sut.handleVideoEnded(videoId: "a"))

        #expect(self.sut.currentVideo?.videoId == "b")
        #expect(self.controller.loadedVideoIds == ["a", "b"])
        #expect(self.sut.upNext.isEmpty)
    }

    @Test("The queue ends after its last video without falling back to related videos")
    func queueEndsCleanly() async {
        self.sut.startChannelQueue(self.queue(["a"]))
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))

        self.sut.handleVideoEnded(videoId: "a")
        await self.sut.skipForward()

        #expect(self.sut.currentVideo?.videoId == "a")
        #expect(self.sut.channelQueue == nil)
        #expect(self.controller.loadedVideoIds == ["a"])
    }

    @Test("Playing a video outside the queue releases the lock")
    func outsideVideoReleasesLock() {
        self.sut.startChannelQueue(self.queue(["a", "b"]))
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))

        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "elsewhere"))
        self.sut.setUpNext([MockYouTubeClient.makeVideo(videoId: "related")])

        #expect(self.sut.channelQueue == nil)
        #expect(self.sut.upNext.map(\.videoId) == ["related"])
    }

    @Test("Queue helpers report the remaining videos and position")
    func queueHelpers() {
        let queue = self.queue(["a", "b", "c"])
        #expect(queue.videos(after: "a").map(\.videoId) == ["b", "c"])
        #expect(queue.videos(after: "c").isEmpty)
        #expect(queue.position(of: "b") == 2)
    }
}

@Suite("Channel videos parser", .tags(.parser))
struct ChannelVideosParserTests {
    private static func lockup(_ id: String, title: String) -> [String: Any] {
        [
            "richItemRenderer": [
                "content": [
                    "videoRenderer": [
                        "videoId": id,
                        "title": ["runs": [["text": title]]],
                        "lengthText": ["simpleText": "3:00"],
                    ],
                ],
            ],
        ]
    }

    private static func chip(_ token: String) -> [String: Any] {
        ["chipViewModel": ["tapCommand": ["innertubeCommand": ["continuationCommand": ["token": token]]]]]
    }

    @Test("Parses videos, continuation and sort chips from the selected tab")
    func parsesVideosTab() {
        let grid: [String: Any] = [
            "header": ["chipBarViewModel": ["chips": [Self.chip("latest"), Self.chip("popular"), Self.chip("oldest")]]],
            "contents": [
                Self.lockup("v1", title: "One"),
                Self.lockup("v2", title: "Two"),
                ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "next"]]]],
            ],
        ]
        let data: [String: Any] = [
            "contents": ["twoColumnBrowseResultsRenderer": ["tabs": [
                ["tabRenderer": ["title": "Home"]],
                ["tabRenderer": ["selected": true, "content": ["richGridRenderer": grid]]],
            ]]],
        ]

        let page = ChannelVideosParser.parse(data)

        #expect(page.videos.map(\.videoId) == ["v1", "v2"])
        #expect(page.continuation == "next")
        #expect(page.latestToken == "latest")
        #expect(page.popularToken == "popular")
        #expect(page.oldestToken == "oldest")
    }

    @Test("Reads the exact like count from the like button")
    func parsesLikeCount() {
        let data: [String: Any] = [
            "contents": ["likeButtonViewModel": ["toggleButtonViewModel": ["defaultButtonViewModel": ["buttonViewModel": [
                "title": "19M",
                "accessibilityText": "like this video along with 19,527,341 other people",
            ]]]]],
        ]
        #expect(ChannelVideosParser.likeCount(fromWatchNext: data) == 19_527_341)
    }

    @Test("Parses abbreviated counts", arguments: [
        ("1.8B views", 1_800_000_000),
        ("209M views", 209_000_000),
        ("12K views", 12000),
        ("1,234 views", 1234),
    ])
    func parsesCounts(text: String, expected: Int) {
        #expect(ChannelVideosParser.integer(in: text) == expected)
    }
}

@Suite("Watch-next collaborators", .tags(.parser))
struct WatchNextCollaboratorTests {
    private static func collaborator(_ id: String, name: String, subscribed: Bool) -> [String: Any] {
        [
            "listItemViewModel": [
                "title": [
                    "content": name,
                    "commandRuns": [["onTap": ["innertubeCommand": ["browseEndpoint": ["browseId": id]]]]],
                ],
                "subtitle": ["content": "\u{200E}\u{2068}@\(name)\u{2069} • \u{2068}9.66K subscribers\u{2069}"],
                "leadingAccessory": ["avatarViewModel": ["image": ["sources": [["url": "https://yt3.ggpht.com/\(id)"]]]]],
                "trailingButtons": ["buttons": [["subscribeButtonViewModel": ["subscribeState": ["subscribed": subscribed]]]]],
            ],
        ]
    }

    @Test("A collaboration video resolves every collaborating channel")
    func parsesCollaborators() {
        let owner: [String: Any] = [
            "attributedTitle": ["content": "Automatic and trommel"],
            "navigationEndpoint": ["showDialogCommand": ["panelLoadingStrategy": ["inlineContent": ["dialogViewModel": [
                "customContent": ["listViewModel": ["listItems": [
                    Self.collaborator("UC-one", name: "Automatic", subscribed: true),
                    Self.collaborator("UC-two", name: "trommel", subscribed: false),
                ]]],
            ]]]]],
        ]
        let data: [String: Any] = [
            "contents": ["twoColumnWatchNextResults": ["results": ["results": ["contents": [
                ["videoSecondaryInfoRenderer": ["owner": ["videoOwnerRenderer": owner]]],
            ]]]]],
        ]

        let parsed = WatchNextParser.parse(data)

        #expect(parsed.collaborators.map(\.channelId) == ["UC-one", "UC-two"])
        #expect(parsed.collaborators.first?.handle == "@Automatic")
        #expect(parsed.collaborators.first?.subscriberCountText == "9.66K subscribers")
        #expect(parsed.channel?.channelId == "UC-one")
        #expect(parsed.isSubscribed == true)
    }
}
