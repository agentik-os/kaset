import Foundation

enum ChannelVideosParser {
    static func parse(_ data: [String: Any]) -> YouTubeChannelVideosPage {
        guard let grid = Self.selectedRichGrid(data) else {
            return YouTubeChannelVideosPage(
                videos: [],
                continuation: nil,
                latestToken: nil,
                popularToken: nil,
                oldestToken: nil
            )
        }

        var videos: [YouTubeVideo] = []
        var continuation: String?
        for item in grid["contents"] as? [[String: Any]] ?? [] {
            if let renderer = item["continuationItemRenderer"] as? [String: Any] {
                continuation = YouTubeFeedParser.token(fromContinuationItem: renderer)
                continue
            }
            if let video = YouTubeItemParser.video(fromAnyItem: item), !video.isShort {
                videos.append(video)
            }
        }

        let tokens = Self.chipTokens(grid["header"])
        return YouTubeChannelVideosPage(
            videos: YouTubeFeedParser.deduplicate(videos),
            continuation: continuation,
            latestToken: tokens.indices.contains(0) ? tokens[0] : nil,
            popularToken: tokens.indices.contains(1) ? tokens[1] : nil,
            oldestToken: tokens.indices.contains(2) ? tokens[2] : nil
        )
    }

    static func likeCount(fromWatchNext data: [String: Any]) -> Int? {
        guard let likeButton = Self.firstValue(forKey: "likeButtonViewModel", in: data) else {
            return nil
        }
        let candidates = Self.strings(forKey: "accessibilityText", in: likeButton)
            + Self.strings(forKey: "title", in: likeButton)
        for text in candidates {
            if let count = Self.integer(in: text) {
                return count
            }
        }
        return nil
    }

    static func integer(in text: String) -> Int? {
        let digits = text.filter(\.isASCII).filter(\.isNumber)
        guard digits.count >= 1, text.contains(where: \.isNumber) else { return nil }
        let hasAbbreviation = text.range(of: #"\d\s*[KMBkmb]\b"#, options: .regularExpression) != nil
        if hasAbbreviation {
            return Self.abbreviatedCount(in: text)
        }
        return Int(digits)
    }

    static func abbreviatedCount(in text: String) -> Int? {
        guard let match = text.range(
            of: #"(\d+(?:[.,]\d+)?)\s*([KMBkmb])"#,
            options: .regularExpression
        ) else {
            return nil
        }
        let token = String(text[match])
        let number = token.prefix { $0.isNumber || $0 == "." || $0 == "," }
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(number), let suffix = token.last?.lowercased() else { return nil }
        let multiplier: Double = switch suffix {
        case "k": 1000
        case "m": 1_000_000
        default: 1_000_000_000
        }
        return Int(value * multiplier)
    }

    private static func selectedRichGrid(_ data: [String: Any]) -> [String: Any]? {
        let tabs = (
            (data["contents"] as? [String: Any])?["twoColumnBrowseResultsRenderer"]
                as? [String: Any]
        )?["tabs"] as? [[String: Any]] ?? []

        var fallback: [String: Any]?
        for tab in tabs {
            guard let renderer = tab["tabRenderer"] as? [String: Any],
                  let content = renderer["content"] as? [String: Any],
                  let grid = content["richGridRenderer"] as? [String: Any]
            else {
                continue
            }
            if renderer["selected"] as? Bool == true {
                return grid
            }
            fallback = fallback ?? grid
        }
        return fallback
    }

    private static func chipTokens(_ header: Any?) -> [String] {
        guard let header = header as? [String: Any] else { return [] }

        if let bar = header["chipBarViewModel"] as? [String: Any] {
            return (bar["chips"] as? [[String: Any]] ?? []).compactMap { entry in
                let chip = entry["chipViewModel"] as? [String: Any]
                let command = (chip?["tapCommand"] as? [String: Any])?["innertubeCommand"]
                    as? [String: Any]
                return (command?["continuationCommand"] as? [String: Any])?["token"] as? String
            }
        }

        if let bar = header["feedFilterChipBarRenderer"] as? [String: Any] {
            return (bar["contents"] as? [[String: Any]] ?? []).compactMap { entry in
                let chip = entry["chipCloudChipRenderer"] as? [String: Any]
                let command = (chip?["navigationEndpoint"] as? [String: Any])?["continuationCommand"]
                    as? [String: Any]
                return command?["token"] as? String
            }
        }

        return []
    }

    private static func firstValue(forKey key: String, in value: Any) -> Any? {
        if let dict = value as? [String: Any] {
            if let found = dict[key] {
                return found
            }
            for nested in dict.values {
                if let found = Self.firstValue(forKey: key, in: nested) {
                    return found
                }
            }
        } else if let array = value as? [Any] {
            for element in array {
                if let found = Self.firstValue(forKey: key, in: element) {
                    return found
                }
            }
        }
        return nil
    }

    private static func strings(forKey key: String, in value: Any) -> [String] {
        var result: [String] = []
        if let dict = value as? [String: Any] {
            if let text = dict[key] as? String {
                result.append(text)
            }
            for nested in dict.values {
                result += Self.strings(forKey: key, in: nested)
            }
        } else if let array = value as? [Any] {
            for element in array {
                result += Self.strings(forKey: key, in: element)
            }
        }
        return result
    }
}
