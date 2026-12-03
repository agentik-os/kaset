import Foundation

public enum GrokHandoff {
    public static let bundleIdentifier = "com.anysphere.sand"
    public static let defaultAgentID = "b659b8b2-8277-4301-99e6-d3b1699294ab"
    public static let maxTextLength = 1000
    public static let maxURLLength = 2048

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    public static func isValidAgentID(_ id: String) -> Bool {
        (1 ... 128).contains(id.utf8.count)
            && id.unicodeScalars.allSatisfy { scalar in
                scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
            }
    }

    public static func agentURL(agentID: String) -> URL? {
        guard self.isValidAgentID(agentID) else { return nil }
        return URL(string: "grokbot://app/v1/agent?id=\(agentID)")
    }

    public static func promptURL(agentID: String, text: String) -> URL? {
        guard self.isValidAgentID(agentID) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var limit = Self.maxTextLength
        while limit > 0 {
            let candidate = Self.truncate(trimmed, toUTF16Length: limit)
            guard !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let string = "grokbot://app/v1/prompt?id=\(agentID)&text=\(Self.encode(candidate))"
            if string.utf8.count <= Self.maxURLLength {
                return URL(string: string)
            }
            limit = min(limit - 1, limit * 9 / 10)
        }
        return nil
    }

    public static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: self.unreserved) ?? ""
    }

    public static func truncate(_ text: String, toUTF16Length limit: Int) -> String {
        guard text.utf16.count > limit else { return text }
        let ellipsis = "…"
        let budget = max(0, limit - ellipsis.utf16.count)
        var prefix = ""
        var used = 0
        for character in text {
            let size = String(character).utf16.count
            if used + size > budget {
                break
            }
            prefix.append(character)
            used += size
        }
        if let lastSpace = prefix.lastIndex(where: \.isWhitespace),
           prefix.distance(from: prefix.startIndex, to: lastSpace) > prefix.count / 2
        {
            prefix = String(prefix[..<lastSpace])
        }
        let cleaned = prefix.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        return cleaned.isEmpty ? "" : cleaned + ellipsis
    }
}
