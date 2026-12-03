import Foundation

enum TrackVersionKind: String, Codable, CaseIterable, Hashable, Sendable {
    case original
    case remix
    case mix
    case dub
    case edit
    case extended
    case radio
    case instrumental
    case vip
    case rework
    case live
    case unspecified

    var isOriginal: Bool {
        self == .original || self == .unspecified
    }

    func isCompatible(with other: TrackVersionKind) -> Bool {
        self == other || self == .mix || other == .mix
    }
}

struct TrackVersion: Hashable, Sendable {
    let baseTitle: String
    let descriptors: [String]
    let kind: TrackVersionKind
    let creditNames: [String]
    let isRemastered: Bool

    var primaryCredit: String? {
        self.creditNames.first
    }

    var descriptorText: String {
        self.descriptors.joined(separator: " ")
    }

    var displayVersion: String {
        if self.kind.isOriginal || self.descriptors.isEmpty {
            return String(localized: "Original")
        }
        return self.descriptors.joined(separator: " / ")
    }

    var displayTitle: String {
        guard !self.descriptors.isEmpty else { return self.baseTitle }
        return self.baseTitle + self.descriptors.map { " (\($0))" }.joined()
    }
}

enum TitleNormalizer {
    static func normalize(_ text: String) -> String {
        let folded = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: "`", with: "")
        let mapped = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        var words = String(mapped).split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        if words.count > 1, words.first == "the" {
            words.removeFirst()
        }
        return words.joined(separator: " ")
    }

    static func artist(_ text: String) -> String {
        self.normalize(self.strippedArtistName(text))
    }

    static func strippedArtistName(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("*") {
            value.removeLast()
        }
        if let range = value.range(of: #"\s\(\d+\)$"#, options: .regularExpression) {
            value.removeSubrange(range)
        }
        return value.trimmingCharacters(in: .whitespaces)
    }

    static func tokens(_ text: String) -> Set<String> {
        Set(self.normalize(text).split(separator: " ").map(String.init))
    }

    static func jaccard(_ lhs: Set<String>, _ rhs: Set<String>) -> Double {
        let union = lhs.union(rhs)
        guard !union.isEmpty else { return 0 }
        return Double(lhs.intersection(rhs).count) / Double(union.count)
    }
}

enum TrackVersionParser {
    private static let kindPriority: [TrackVersionKind] = [
        .remix, .dub, .vip, .rework, .instrumental, .extended, .radio, .live, .edit, .original, .mix,
    ]

    private static let keywordKinds: [String: TrackVersionKind] = [
        "remix": .remix, "rmx": .remix,
        "original": .original,
        "dub": .dub,
        "edit": .edit, "reedit": .edit,
        "extended": .extended,
        "radio": .radio,
        "instrumental": .instrumental, "inst": .instrumental,
        "vip": .vip,
        "rework": .rework, "refix": .rework, "flip": .rework, "bootleg": .rework,
        "live": .live,
        "mix": .mix, "version": .mix, "relayed": .mix,
    ]

    private static let remasterWords: Set<String> = ["remaster", "remastered"]
    private static let prefixedWords: [String: String] = ["edit": "reedit", "work": "rework", "layed": "relayed"]

    static func parse(_ rawTitle: String) -> TrackVersion {
        var title = self.strippingFeaturing(rawTitle.trimmingCharacters(in: .whitespacesAndNewlines))
        var descriptors: [String] = []
        var isRemastered = false

        while let group = self.trailingGroup(in: title) {
            let words = self.keywordWords(group.inner)
            if words.contains(where: self.remasterWords.contains) {
                isRemastered = true
                title = group.base
                continue
            }
            guard words.contains(where: { self.keywordKinds[$0] != nil }) else { break }
            descriptors.insert(group.inner, at: 0)
            title = group.base
        }

        if descriptors.isEmpty, let range = title.range(of: " - ", options: .backwards) {
            let suffix = title[range.upperBound...].trimmingCharacters(in: .whitespaces)
            let base = title[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let words = self.keywordWords(suffix)
            if !base.isEmpty, words.count <= 6, words.contains(where: { self.keywordKinds[$0] != nil }) {
                descriptors = [suffix]
                title = base
            } else if !base.isEmpty, words.contains(where: self.remasterWords.contains) {
                isRemastered = true
                title = base
            }
        }

        let kinds = descriptors.flatMap { self.keywordWords($0).compactMap { self.keywordKinds[$0] } }
        let kind = descriptors.isEmpty ? .unspecified : (self.kindPriority.first(where: kinds.contains) ?? .mix)
        return TrackVersion(
            baseTitle: title.trimmingCharacters(in: .whitespaces),
            descriptors: descriptors,
            kind: kind,
            creditNames: self.credits(in: descriptors),
            isRemastered: isRemastered
        )
    }

    static func keywordWords(_ text: String) -> [String] {
        let words = TitleNormalizer.normalize(text).split(separator: " ").map(String.init)
        var merged: [String] = []
        var index = 0
        while index < words.count {
            if words[index] == "re", index + 1 < words.count, let joined = self.prefixedWords[words[index + 1]] {
                merged.append(joined)
                index += 2
                continue
            }
            merged.append(words[index])
            index += 1
        }
        return merged
    }

    private static func credits(in descriptors: [String]) -> [String] {
        var names: [String] = []
        for descriptor in descriptors {
            guard let credit = self.credit(in: descriptor) else { continue }
            names.append(credit)
            let parts = credit.components(separatedBy: " & ").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count > 1 {
                names.append(contentsOf: parts.filter { !$0.isEmpty && !names.contains($0) })
            }
        }
        return names
    }

    private static func credit(in descriptor: String) -> String? {
        let pattern = #"(?i)\b(re-?edit|re-?work|re-?layed|remix|rmx|original|dub|edit|extended|radio|instrumental|inst|vip|refix|flip|bootleg|live|mix|version)\b"#
        var text = descriptor.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)['’]s\b"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let trimmed = text.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-&,.")))
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func trailingGroup(in title: String) -> (base: String, inner: String)? {
        guard let last = title.last, last == ")" || last == "]" else { return nil }
        let opening: Character = last == ")" ? "(" : "["
        guard let openIndex = title.lastIndex(of: opening) else { return nil }
        let inner = title[title.index(after: openIndex) ..< title.index(before: title.endIndex)]
            .trimmingCharacters(in: .whitespaces)
        let base = title[..<openIndex].trimmingCharacters(in: .whitespaces)
        guard !inner.isEmpty, !base.isEmpty else { return nil }
        return (base, inner)
    }

    private static func strippingFeaturing(_ title: String) -> String {
        var value = title.replacingOccurrences(
            of: #"(?i)\s*[\(\[]\s*(feat\.?|ft\.?|featuring)\s[^\)\]]*[\)\]]"#,
            with: "",
            options: .regularExpression
        )
        value = value.replacingOccurrences(
            of: #"(?i)\s+(feat\.?|ft\.?|featuring)\s+[^\(\[]*"#,
            with: " ",
            options: .regularExpression
        )
        return value.trimmingCharacters(in: .whitespaces)
    }
}
