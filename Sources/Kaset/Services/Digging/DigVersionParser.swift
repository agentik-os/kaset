import Foundation

enum DigVersionParser {
    struct Split: Hashable, Sendable {
        let title: String
        let version: String?
    }

    private static let keywords = [
        "mix", "remix", "edit", "dub", "version", "rework", "vip", "instrumental", "extended", "club", "refix", "bootleg",
    ]

    private static let excludedLeads = ["feat", "ft", "featuring", "live", "with", "prod"]

    static func split(_ rawTitle: String) -> Split {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if let bracketed = self.bracketedSuffix(in: title) {
            return bracketed
        }
        if let dashed = self.dashedSuffix(in: title) {
            return dashed
        }
        return Split(title: title, version: nil)
    }

    private static func bracketedSuffix(in title: String) -> Split? {
        guard let last = title.last, last == ")" || last == "]" else { return nil }
        let opening: Character = last == ")" ? "(" : "["
        guard let openIndex = title.lastIndex(of: opening) else { return nil }
        let inner = title[title.index(after: openIndex) ..< title.index(before: title.endIndex)]
            .trimmingCharacters(in: .whitespaces)
        let base = title[..<openIndex].trimmingCharacters(in: .whitespaces)
        guard !inner.isEmpty, !base.isEmpty, self.isVersion(inner) else { return nil }
        return Split(title: base, version: inner)
    }

    private static func dashedSuffix(in title: String) -> Split? {
        guard let range = title.range(of: " - ", options: .backwards) else { return nil }
        let suffix = title[range.upperBound...].trimmingCharacters(in: .whitespaces)
        let base = title[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        guard !suffix.isEmpty, !base.isEmpty, self.isVersion(suffix) else { return nil }
        let words = DigIdentity.normalize(suffix).split(separator: " ")
        guard words.count <= 5, let lastWord = words.last, self.keywords.contains(String(lastWord)) else { return nil }
        return Split(title: base, version: suffix)
    }

    static func isVersion(_ text: String) -> Bool {
        let words = DigIdentity.normalize(text).split(separator: " ").map(String.init)
        guard let first = words.first, !self.excludedLeads.contains(first) else { return false }
        return words.contains(where: self.keywords.contains)
    }
}
