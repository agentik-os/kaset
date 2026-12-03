import Foundation
import Observation

@MainActor
@Observable
final class YouTubeSimilarChannelsLoader {
    private(set) var featured: [YouTubeChannelShelf] = []
    private(set) var similar: [YouTubeSimilarChannel] = []
    private(set) var isLoading = false
    private(set) var hasLoaded = false

    private static let sampledVideos = 4
    private static let avatarLookups = 12

    let channelId: String
    @ObservationIgnored private let client: any YouTubeClientProtocol

    init(channelId: String, client: any YouTubeClientProtocol) {
        self.channelId = channelId
        self.client = client
    }

    func load(videos: [YouTubeVideo]) async {
        guard !self.hasLoaded, !self.isLoading else { return }
        self.isLoading = true
        defer {
            self.isLoading = false
            self.hasLoaded = true
        }

        self.featured = (try? await self.client.getFeaturedChannels(channelId: self.channelId)) ?? []

        let samples = Array(videos.prefix(Self.sampledVideos))
        let client = self.client
        let tasks = samples.map { video in
            Task { () -> [YouTubeVideo] in
                (try? await client.getWatchNext(videoId: video.videoId).related) ?? []
            }
        }
        var relatedLists: [[YouTubeVideo]] = []
        for task in tasks {
            await relatedLists.append(task.value)
        }
        guard !Task.isCancelled else { return }

        let featuredIDs = Set(self.featured.flatMap(\.channels).map(\.channelId))
        var ranked = ChannelRecommendationsParser.rankSimilar(
            relatedLists: relatedLists,
            excluding: featuredIDs.union([self.channelId])
        )
        self.similar = ranked

        let lookups = ranked.prefix(Self.avatarLookups).map { channel in
            Task { () -> YouTubeChannel? in
                try? await client.getChannel(channelId: channel.channelId).channel
            }
        }
        for (index, task) in lookups.enumerated() {
            if let channel = await task.value {
                ranked[index].thumbnailURL = channel.thumbnailURL
                ranked[index].subscriberCountText = channel.subscriberCountText
            }
        }
        guard !Task.isCancelled else { return }
        self.similar = ranked
    }
}
