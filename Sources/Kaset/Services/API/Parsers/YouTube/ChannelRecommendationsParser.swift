import Foundation

struct YouTubeChannelShelf: Identifiable, Hashable {
    let title: String
    let channels: [YouTubeChannel]

    var id: String {
        self.title
    }
}

struct YouTubeSimilarChannel: Identifiable, Hashable {
    let channelId: String
    let name: String
    let occurrences: Int
    var thumbnailURL: URL?
    var subscriberCountText: String?

    var id: String {
        self.channelId
    }
}

enum ChannelRecommendationsParser {
    static func featuredShelves(from data: [String: Any], excluding channelId: String) -> [YouTubeChannelShelf] {
        var shelves: [YouTubeChannelShelf] = []
        var seen = Set<String>()
        Self.walk(data) { node in
            guard let shelf = node["shelfRenderer"] as? [String: Any] else { return }
            var channels: [YouTubeChannel] = []
            Self.walk(shelf) { item in
                let renderer = item["gridChannelRenderer"] as? [String: Any] ?? item["channelRenderer"] as? [String: Any]
                guard let renderer,
                      let channel = YouTubeItemParser.channel(fromChannelRenderer: renderer),
                      channel.channelId != channelId,
                      seen.insert(channel.channelId).inserted
                else { return }
                channels.append(channel)
            }
            guard !channels.isEmpty else { return }
            let title = YouTubeItemParser.text(from: shelf["title"]) ?? String(localized: "Featured channels")
            shelves.append(YouTubeChannelShelf(title: title, channels: channels))
        }
        return shelves
    }

    static func rankSimilar(
        relatedLists: [[YouTubeVideo]],
        excluding excluded: Set<String>,
        limit: Int = 16
    ) -> [YouTubeSimilarChannel] {
        var counts: [String: (name: String, count: Int, firstSeen: Int)] = [:]
        var order = 0
        for related in relatedLists {
            var countedHere = Set<String>()
            for video in related {
                guard let channelId = video.channelId, let name = video.channelName,
                      !excluded.contains(channelId), countedHere.insert(channelId).inserted
                else { continue }
                order += 1
                let current = counts[channelId] ?? (name, 0, order)
                counts[channelId] = (current.name, current.count + 1, current.firstSeen)
            }
        }
        return counts
            .map { YouTubeSimilarChannel(channelId: $0.key, name: $0.value.name, occurrences: $0.value.count) }
            .sorted {
                let lhs = counts[$0.channelId]
                let rhs = counts[$1.channelId]
                if $0.occurrences != $1.occurrences {
                    return $0.occurrences > $1.occurrences
                }
                return (lhs?.firstSeen ?? 0) < (rhs?.firstSeen ?? 0)
            }
            .prefix(limit)
            .map(\.self)
    }

    private static func walk(_ value: Any, visit: ([String: Any]) -> Void) {
        if let dictionary = value as? [String: Any] {
            visit(dictionary)
            for child in dictionary.values {
                Self.walk(child, visit: visit)
            }
        } else if let array = value as? [Any] {
            for child in array {
                Self.walk(child, visit: visit)
            }
        }
    }
}
