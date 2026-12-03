import Foundation

enum VinylQueryParser {
    private static let separators = [" - ", " – ", " — ", " | ", " ~ "]
    private static let noisePatterns = [
        #"\((?:official|original|extended|radio|club|vinyl|full|hq|hd|4k|audio|video|lyric|visuali[sz]er|premiere|preview|clip)[^)]*\)"#,
        #"\[(?:official|original|extended|radio|club|vinyl|full|hq|hd|4k|audio|video|lyric|visuali[sz]er|premiere|preview|clip|free|out now)[^\]]*\]"#,
        #"\[[A-Z0-9]{2,}[- ]?\d{1,5}[A-Z]?\]"#,
        #"\b(?:out now|free download|premiere)\b.*$"#,
        #"\s+(?:ft\.?|feat\.?|featuring)\s.*$"#,
    ]

    static func query(fromVideoTitle title: String, channelName: String?) -> VinylQuery {
        var cleaned = title
        for pattern in Self.noisePatterns {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        cleaned = Self.collapseWhitespace(cleaned)

        for separator in Self.separators {
            let parts = cleaned.components(separatedBy: separator)
            if parts.count >= 2 {
                let artist = Self.collapseWhitespace(parts[0])
                let rest = Self.collapseWhitespace(parts.dropFirst().joined(separator: separator))
                if !artist.isEmpty, !rest.isEmpty {
                    return VinylQuery(artist: artist, title: rest)
                }
            }
        }

        let artist = channelName.map(Self.cleanChannelName) ?? ""
        return VinylQuery(artist: artist, title: cleaned)
    }

    private static let videoNoisePatterns = [
        #"\((?:official|full|hq|hd|4k|audio|video|lyric|visuali[sz]er|premiere|preview|clip)[^)]*\)"#,
        #"\[(?:official|full|hq|hd|4k|audio|video|lyric|visuali[sz]er|premiere|preview|clip|free|out now)[^\]]*\]"#,
        #"\[[A-Z0-9]{2,}[- ]?\d{1,5}[A-Z]?\]"#,
        #"\b(?:out now|free download|premiere)\b.*$"#,
    ]

    static func versionedTitle(fromVideoTitle title: String, artist: String) -> String {
        var cleaned = title
        for pattern in Self.videoNoisePatterns {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        cleaned = Self.collapseWhitespace(cleaned)
        for separator in Self.separators {
            let parts = cleaned.components(separatedBy: separator)
            if parts.count >= 2, Self.collapseWhitespace(parts[0]).caseInsensitiveCompare(artist) == .orderedSame {
                return Self.collapseWhitespace(parts.dropFirst().joined(separator: separator))
            }
        }
        return cleaned
    }

    static func cleanChannelName(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: #"\s*-\s*Topic$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"VEVO$"#, with: "", options: .regularExpression)
        return Self.collapseWhitespace(cleaned)
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—|")))
    }
}
