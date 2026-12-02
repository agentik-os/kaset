import Foundation
import Observation

@MainActor
@Observable
final class YouTubeChannelQueueBuilder {
    enum State: Equatable {
        case idle
        case loadingVideos(count: Int)
        case countingLikes(done: Int, total: Int)
        case failed(String)
    }

    private enum ListKind: Hashable {
        case latest
        case popular
        case oldest
    }

    private(set) var state: State = .idle

    var order = YouTubeChannelPlaybackOrder()

    var isBusy: Bool {
        switch self.state {
        case .loadingVideos, .countingLikes: true
        case .idle, .failed: false
        }
    }

    let channelId: String
    private let client: any YouTubeClientProtocol
    private let logger = DiagnosticsLogger.api
    private var firstPage: YouTubeChannelVideosPage?
    private var lists: [ListKind: [YouTubeVideo]] = [:]
    private var likeCounts: [String: Int] = [:]
    private var buildGeneration = 0

    static let maximumPages = 80
    static let likeCountConcurrency = 8

    init(channelId: String, client: any YouTubeClientProtocol) {
        self.channelId = channelId
        self.client = client
    }

    func buildQueue() async -> [YouTubeVideo] {
        self.buildGeneration += 1
        let generation = self.buildGeneration
        let order = self.order
        do {
            let queue = try await self.sortedVideos(for: order, generation: generation)
            guard generation == self.buildGeneration else { return [] }
            self.state = .idle
            return queue
        } catch is CancellationError {
            if generation == self.buildGeneration {
                self.state = .idle
            }
            return []
        } catch {
            guard generation == self.buildGeneration else { return [] }
            self.logger.error("Failed to build channel queue: \(error.localizedDescription)")
            self.state = .failed(error.localizedDescription)
            return []
        }
    }

    func cancel() {
        self.buildGeneration += 1
        self.state = .idle
    }

    private func sortedVideos(
        for order: YouTubeChannelPlaybackOrder,
        generation: Int
    ) async throws -> [YouTubeVideo] {
        switch (order.key, order.direction) {
        case (.date, .descending):
            return try await self.list(.latest, generation: generation)
        case (.date, .ascending):
            return try await self.list(.oldest, generation: generation)
        case (.views, .descending):
            return try await self.list(.popular, generation: generation)
        case (.views, .ascending):
            return try await self.list(.popular, generation: generation).reversed()
        case (.title, let direction):
            let videos = try await self.list(.latest, generation: generation)
            return videos.sorted {
                let comparison = $0.title.localizedStandardCompare($1.title)
                return direction == .ascending
                    ? comparison == .orderedAscending
                    : comparison == .orderedDescending
            }
        case (.likes, let direction):
            let videos = try await self.list(.latest, generation: generation)
            try await self.loadLikeCounts(for: videos, generation: generation)
            let indexed = videos.enumerated().map { (index: $0.offset, video: $0.element) }
            return indexed.sorted { lhs, rhs in
                let left = self.likeCounts[lhs.video.videoId] ?? -1
                let right = self.likeCounts[rhs.video.videoId] ?? -1
                if left == right {
                    return lhs.index < rhs.index
                }
                return direction == .ascending ? left < right : left > right
            }
            .map(\.video)
        }
    }

    private func list(_ kind: ListKind, generation: Int) async throws -> [YouTubeVideo] {
        if let cached = self.lists[kind] {
            return cached
        }

        let page = try await self.loadFirstPage()
        var videos: [YouTubeVideo]
        var token: String?
        switch kind {
        case .latest:
            videos = page.videos
            token = page.continuation
        case .popular:
            guard let popular = page.popularToken else {
                let latest = try await self.list(.latest, generation: generation)
                return self.store(Self.sortedByViewCount(latest), as: kind)
            }
            videos = []
            token = popular
        case .oldest:
            guard let oldest = page.oldestToken else {
                let latest = try await self.list(.latest, generation: generation)
                return self.store(latest.reversed(), as: kind)
            }
            videos = []
            token = oldest
        }

        var seen = Set(videos.map(\.videoId))
        var pages = 0
        self.publish(.loadingVideos(count: videos.count), generation: generation)
        while let current = token, pages < Self.maximumPages {
            try Task.checkCancellation()
            guard generation == self.buildGeneration else { throw CancellationError() }
            let feed = try await self.client.getChannelVideosContinuation(token: current)
            pages += 1
            for video in feed.videos where !video.isShort && seen.insert(video.videoId).inserted {
                videos.append(video)
            }
            token = feed.continuation == current ? nil : feed.continuation
            self.publish(.loadingVideos(count: videos.count), generation: generation)
        }
        return self.store(videos, as: kind)
    }

    private func loadFirstPage() async throws -> YouTubeChannelVideosPage {
        if let firstPage = self.firstPage {
            return firstPage
        }
        let page = try await self.client.getChannelVideos(channelId: self.channelId)
        self.firstPage = page
        return page
    }

    private func store(_ videos: [YouTubeVideo], as kind: ListKind) -> [YouTubeVideo] {
        self.lists[kind] = videos
        return videos
    }

    private func loadLikeCounts(for videos: [YouTubeVideo], generation: Int) async throws {
        let missing = videos.map(\.videoId).filter { self.likeCounts[$0] == nil }
        guard !missing.isEmpty else { return }

        let total = videos.count
        var done = total - missing.count
        self.publish(.countingLikes(done: done, total: total), generation: generation)

        let client = self.client
        var index = missing.startIndex
        while index < missing.endIndex {
            try Task.checkCancellation()
            guard generation == self.buildGeneration else { throw CancellationError() }
            let batchEnd = min(index + Self.likeCountConcurrency, missing.endIndex)
            let tasks = missing[index ..< batchEnd].map { videoId in
                Task { @MainActor in
                    (videoId, try? await client.getVideoLikeCount(videoId: videoId))
                }
            }
            for task in tasks {
                let (videoId, count) = await task.value
                self.likeCounts[videoId] = count ?? -1
                done += 1
                self.publish(.countingLikes(done: done, total: total), generation: generation)
            }
            index = batchEnd
        }
    }

    private func publish(_ state: State, generation: Int) {
        guard generation == self.buildGeneration else { return }
        self.state = state
    }

    nonisolated static func sortedByViewCount(_ videos: [YouTubeVideo]) -> [YouTubeVideo] {
        videos.enumerated()
            .sorted { lhs, rhs in
                let left = lhs.element.viewCountText.flatMap(ChannelVideosParser.integer(in:)) ?? -1
                let right = rhs.element.viewCountText.flatMap(ChannelVideosParser.integer(in:)) ?? -1
                return left == right ? lhs.offset < rhs.offset : left > right
            }
            .map(\.element)
    }
}
