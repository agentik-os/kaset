import Foundation

struct YouTubeChannelVideosPage: Hashable {
    let videos: [YouTubeVideo]
    let continuation: String?
    let latestToken: String?
    let popularToken: String?
    let oldestToken: String?
}

enum YouTubeChannelSortKey: String, CaseIterable, Identifiable, Hashable {
    case date
    case views
    case likes
    case title

    var id: String {
        self.rawValue
    }

    var label: String {
        switch self {
        case .date: String(localized: "Release date")
        case .views: String(localized: "Views")
        case .likes: String(localized: "Likes")
        case .title: String(localized: "Title")
        }
    }

    var systemImage: String {
        switch self {
        case .date: "calendar"
        case .views: "eye"
        case .likes: "hand.thumbsup"
        case .title: "textformat"
        }
    }
}

enum YouTubeChannelSortDirection: String, CaseIterable, Hashable {
    case descending
    case ascending

    func label(for key: YouTubeChannelSortKey) -> String {
        switch (key, self) {
        case (.date, .descending): String(localized: "Newest first")
        case (.date, .ascending): String(localized: "Oldest first")
        case (.title, .ascending): String(localized: "A to Z")
        case (.title, .descending): String(localized: "Z to A")
        case (_, .descending): String(localized: "Most first")
        case (_, .ascending): String(localized: "Fewest first")
        }
    }
}

struct YouTubeChannelPlaybackOrder: Hashable {
    var key: YouTubeChannelSortKey = .date
    var direction: YouTubeChannelSortDirection = .descending
}

struct YouTubeChannelQueue: Hashable {
    let channelId: String
    let channelName: String
    let order: YouTubeChannelPlaybackOrder
    let videos: [YouTubeVideo]

    func contains(_ videoId: String) -> Bool {
        self.videos.contains { $0.videoId == videoId }
    }

    func videos(after videoId: String?) -> [YouTubeVideo] {
        guard let videoId, let index = self.videos.firstIndex(where: { $0.videoId == videoId }) else {
            return self.videos
        }
        return Array(self.videos[self.videos.index(after: index)...])
    }

    func position(of videoId: String?) -> Int? {
        guard let videoId else { return nil }
        return self.videos.firstIndex { $0.videoId == videoId }.map { $0 + 1 }
    }
}
