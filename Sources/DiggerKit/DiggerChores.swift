import Foundation

public struct DiggerChoreItem: Codable, Hashable, Sendable {
    public var ref: String
    public var title: String
    public var artist: String?
    public var tags: [String]
    public var detail: String?

    public init(ref: String, title: String, artist: String? = nil, tags: [String] = [], detail: String? = nil) {
        self.ref = ref
        self.title = title
        self.artist = artist
        self.tags = tags
        self.detail = detail
    }
}

public struct DiggerChoreEntry: Codable, Hashable, Sendable {
    public var ref: String
    public var title: String
    public var artist: String?
    public var reason: String?

    public init(ref: String, title: String, artist: String? = nil, reason: String? = nil) {
        self.ref = ref
        self.title = title
        self.artist = artist
        self.reason = reason
    }
}

public struct DiggerChoreTag: Codable, Hashable, Sendable {
    public var tag: String
    public var count: Int

    public init(tag: String, count: Int) {
        self.tag = tag
        self.count = count
    }
}

public struct DiggerChoreResult: Codable, Hashable, Sendable {
    public var chore: String
    public var scope: String
    public var engine: String
    public var itemCount: Int
    public var ranked: [DiggerChoreEntry]?
    public var duplicates: [[DiggerChoreEntry]]?
    public var tags: [DiggerChoreTag]?
    public var summary: String?
    public var note: String?

    public init(
        chore: String,
        scope: String,
        engine: String,
        itemCount: Int,
        ranked: [DiggerChoreEntry]? = nil,
        duplicates: [[DiggerChoreEntry]]? = nil,
        tags: [DiggerChoreTag]? = nil,
        summary: String? = nil,
        note: String? = nil
    ) {
        self.chore = chore
        self.scope = scope
        self.engine = engine
        self.itemCount = itemCount
        self.ranked = ranked
        self.duplicates = duplicates
        self.tags = tags
        self.summary = summary
        self.note = note
    }
}

public enum DiggerChores {
    private struct RankedItem {
        let index: Int
        let item: DiggerChoreItem
        let matches: [String]
    }

    public static let builtinEngine = "builtin"
    public static let maxSummaryLength = 1200
    public static let maxReasonLength = 200
    public static let maxTags = 25

    public static let systemPrompt = """
    You do data chores on a DJ's own record lists inside Kaset. \
    Use only the refs given in the input. Never invent a record, an artist, a ref or a link. \
    Answer with one JSON object and nothing else.
    """

    public static func ollamaEngineName(model: String) -> String {
        "ollama:\(model)"
    }

    public static func builtin(_ request: DiggerChoreRequest, items: [DiggerChoreItem], note: String? = nil) -> DiggerChoreResult {
        var result = DiggerChoreResult(
            chore: request.chore.rawValue,
            scope: request.scope.rawValue,
            engine: Self.builtinEngine,
            itemCount: items.count,
            note: note
        )
        switch request.chore {
        case .rank:
            result.ranked = Self.rank(items, goal: request.goal)
            if request.goal == nil {
                result.note = [note, "No goal was given, so the list keeps its order."].compactMap(\.self).joined(separator: " ")
            }
        case .dedup:
            result.duplicates = Self.duplicates(items)
        case .tags:
            result.tags = Self.tagCounts(items)
            result.summary = Self.summary(items)
        case .summary:
            result.summary = Self.summary(items)
        }
        return result
    }

    public static func ollamaRequest(model: String, request: DiggerChoreRequest, items: [DiggerChoreItem]) -> OllamaChatRequest {
        let input = DiggerJSON.array(items.map { item in
            var object: [String: DiggerJSON] = ["ref": .string(item.ref), "title": .string(item.title)]
            if let artist = item.artist {
                object["artist"] = .string(artist)
            }
            if !item.tags.isEmpty {
                object["tags"] = .array(item.tags.map(DiggerJSON.string))
            }
            if let detail = item.detail {
                object["detail"] = .string(detail)
            }
            return .object(object)
        }).encodedString()
        let task = switch request.chore {
        case .rank:
            "Rank every item for this goal: \(request.goal ?? "a strong, varied DJ set"). Best first. Answer {\"ranked\":[{\"ref\":\"<ref>\",\"reason\":\"<one short sentence>\"}]}."
        case .dedup:
            "Find items that are the same recording or the same release (other uploads, versions listed twice, typos). Answer {\"duplicates\":[[\"<ref>\",\"<ref>\"]]}, or {\"duplicates\":[]} when there are none."
        case .tags:
            "Describe the picture these tags give in two or three sentences: the main styles, the moods and what is missing. Answer {\"summary\":\"<text>\"}."
        case .summary:
            "Summarise this list in two to four sentences for the DJ: styles, artists and labels that stand out, and what to dig next. Answer {\"summary\":\"<text>\"}."
        }
        return OllamaChatRequest(
            model: model,
            messages: [.system(Self.systemPrompt), .user("\(task)\nItems: \(input)")],
            tools: [],
            format: "json"
        )
    }

    public static func result(
        fromOllama content: String,
        model: String,
        request: DiggerChoreRequest,
        items: [DiggerChoreItem]
    ) -> DiggerChoreResult? {
        guard let json = try? DiggerJSON(parsing: content.trimmingCharacters(in: .whitespacesAndNewlines)), json.objectValue != nil else {
            return nil
        }
        let byRef = Dictionary(items.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
        var result = DiggerChoreResult(
            chore: request.chore.rawValue,
            scope: request.scope.rawValue,
            engine: Self.ollamaEngineName(model: model),
            itemCount: items.count
        )
        switch request.chore {
        case .rank:
            guard let entries = json["ranked"]?.arrayValue else { return nil }
            var seen = Set<String>()
            var ranked: [DiggerChoreEntry] = []
            for entry in entries {
                guard let ref = entry["ref"]?.stringValue, let item = byRef[ref], seen.insert(ref).inserted else { continue }
                ranked.append(Self.entry(item, reason: entry["reason"]?.stringValue))
            }
            guard !ranked.isEmpty else { return nil }
            ranked += items.filter { !seen.contains($0.ref) }.map { Self.entry($0, reason: nil) }
            result.ranked = ranked
        case .dedup:
            guard let groups = json["duplicates"]?.arrayValue else { return nil }
            var used = Set<String>()
            result.duplicates = groups.compactMap { group -> [DiggerChoreEntry]? in
                let refs = (group.arrayValue ?? []).compactMap(\.stringValue).filter { byRef[$0] != nil && used.insert($0).inserted }
                guard refs.count > 1 else { return nil }
                return refs.compactMap { byRef[$0].map { Self.entry($0, reason: nil) } }
            }
        case .tags, .summary:
            guard let summary = json["summary"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty else {
                return nil
            }
            result.summary = String(summary.prefix(Self.maxSummaryLength))
            if request.chore == .tags {
                result.tags = Self.tagCounts(items)
            }
        }
        return result
    }

    public static func rank(_ items: [DiggerChoreItem], goal: String?) -> [DiggerChoreEntry] {
        let words = Self.words(goal ?? "")
        guard !words.isEmpty else { return items.map { Self.entry($0, reason: nil) } }
        let scored = items.enumerated().map { index, item in
            let haystack = Self.words(([item.title, item.artist ?? "", item.detail ?? ""] + item.tags).joined(separator: " "))
            return RankedItem(index: index, item: item, matches: words.filter(haystack.contains).sorted())
        }
        return scored
            .sorted { $0.matches.count != $1.matches.count ? $0.matches.count > $1.matches.count : $0.index < $1.index }
            .map { ranked in
                Self.entry(ranked.item, reason: ranked.matches.isEmpty ? nil : "Matches \(ranked.matches.joined(separator: ", ")).")
            }
    }

    public static func duplicates(_ items: [DiggerChoreItem]) -> [[DiggerChoreEntry]] {
        var groups: [String: [DiggerChoreItem]] = [:]
        var order: [String] = []
        for item in items {
            let key = Self.identityKey(artist: item.artist, title: item.title)
            guard !key.isEmpty else { continue }
            if groups[key] == nil {
                order.append(key)
            }
            groups[key, default: []].append(item)
        }
        return order.compactMap { key in
            guard let group = groups[key], group.count > 1 else { return nil }
            return group.map { Self.entry($0, reason: nil) }
        }
    }

    public static func tagCounts(_ items: [DiggerChoreItem]) -> [DiggerChoreTag] {
        var counts: [String: Int] = [:]
        for item in items {
            for tag in Set(item.tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }) where !tag.isEmpty {
                counts[tag, default: 0] += 1
            }
        }
        return counts
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(Self.maxTags)
            .map { DiggerChoreTag(tag: $0.key, count: $0.value) }
    }

    public static func summary(_ items: [DiggerChoreItem]) -> String {
        guard !items.isEmpty else { return "The list is empty." }
        var parts = ["\(items.count) items."]
        let tags = Self.tagCounts(items).prefix(5)
        if !tags.isEmpty {
            parts.append("Most common tags: " + tags.map { "\($0.tag) (\($0.count))" }.joined(separator: ", ") + ".")
        }
        var artists: [String: Int] = [:]
        for artist in items.compactMap(\.artist) where !artist.isEmpty {
            artists[artist, default: 0] += 1
        }
        let repeated = artists.filter { $0.value > 1 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(5)
        if !repeated.isEmpty {
            parts.append("Artists that come back: " + repeated.map { "\($0.key) (\($0.value))" }.joined(separator: ", ") + ".")
        }
        return parts.joined(separator: " ")
    }

    public static func identityKey(artist: String?, title: String) -> String {
        let bracketPattern = #"[\(\[]([^\)\]]*)[\)\]]"#
        let cleanedTitle = title.replacingOccurrences(of: bracketPattern, with: " ", options: .regularExpression)
        let versions = Self.bracketGroups(in: title, pattern: bracketPattern).compactMap(Self.versionWords)
        return ([artist ?? "", cleanedTitle].map { Self.words($0).joined(separator: " ") } + versions)
            .filter { !$0.isEmpty }
            .joined(separator: " - ")
    }

    private static let versionNoise: Set<String> = [
        "remaster", "remastered", "remastering", "digital", "digitally", "explicit", "clean",
        "official", "audio", "video", "bonus", "track", "hd", "hq",
    ]

    private static let plainVersions: Set<[String]> = [["original"], ["original", "mix"], ["original", "version"]]

    private static func bracketGroups(in title: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(title.startIndex..., in: title)
        return regex.matches(in: title, range: range).compactMap { match in
            Range(match.range(at: 1), in: title).map { String(title[$0]) }
        }
    }

    private static func versionWords(_ group: String) -> String? {
        let words = Self.words(group).map { $0.lowercased() }.filter { word in
            !Self.versionNoise.contains(word) && !(word.count == 4 && Int(word).map { (1900 ... 2099).contains($0) } == true)
        }
        guard !words.isEmpty, !Self.plainVersions.contains(words) else { return nil }
        return words.joined(separator: " ")
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
    }

    private static func entry(_ item: DiggerChoreItem, reason: String?) -> DiggerChoreEntry {
        let trimmed = reason?.trimmingCharacters(in: .whitespacesAndNewlines)
        return DiggerChoreEntry(
            ref: item.ref,
            title: item.title,
            artist: item.artist,
            reason: trimmed.flatMap { $0.isEmpty ? nil : String($0.prefix(Self.maxReasonLength)) }
        )
    }
}
