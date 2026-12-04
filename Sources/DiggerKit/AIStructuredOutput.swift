import Foundation

public enum AIFeature: String, CaseIterable, Sendable {
    case commandBar
    case lyricsExplanation
    case queueAnalysis
    case playlistRefinement

    public var jsonContract: String {
        switch self {
        case .commandBar:
            """
            {"action": one of "play", "queue", "search", "inspectQueue", "shuffle", "clearQueue", "like", "dislike", "skip", "previous", "pause", "resume", \
            "subject": string, "shuffleScope": "queue" | "library" | "likes" | "", "artist": string, "genre": string, "mood": string, \
            "era": string, "version": string, "activity": string}
            Use "" for every field that does not apply.
            """
        case .lyricsExplanation:
            """
            {"themes": [2 to 5 short strings], "mood": string, "explanation": string of 2 to 4 sentences}
            """
        case .queueAnalysis:
            """
            {"opening": string, "vibe": string, "highlights": [2 to 4 strings naming songs or artists from the list], "summary": string of 3 to 5 sentences}
            """
        case .playlistRefinement:
            """
            {"removals": [video IDs to remove], "reorderedIds": [every video ID in the new order] or null, "reasoning": string of 1 to 2 sentences}
            Use only video IDs from the list.
            """
        }
    }
}

public enum AIJSONError: Error, Equatable, Sendable {
    case noJSONObject
    case invalid(String)
}

public enum AIJSON {
    public static func instructions(for feature: AIFeature) -> String {
        """
        Reply with exactly one JSON object and nothing else: no prose, no Markdown, no code fences, and do not call any tool.
        The object has this shape:
        \(feature.jsonContract)
        """
    }

    public static func objects(in text: String) -> [String] {
        var results: [String] = []
        var depth = 0
        var start: String.Index?
        var inString = false
        var escaped = false
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else if character == "\"" {
                if depth > 0 {
                    inString = true
                }
            } else if character == "{" {
                if depth == 0 {
                    start = index
                }
                depth += 1
            } else if character == "}", depth > 0 {
                depth -= 1
                if depth == 0, let begin = start {
                    results.append(String(text[begin ... index]))
                    start = nil
                }
            }
            index = text.index(after: index)
        }
        return results
    }

    public static func decode<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        let candidates = Self.objects(in: text)
        guard !candidates.isEmpty else { throw AIJSONError.noJSONObject }
        var lastError: (any Error)?
        for candidate in candidates.reversed() {
            do {
                return try JSONDecoder().decode(type, from: Data(candidate.utf8))
            } catch {
                lastError = error
            }
        }
        throw AIJSONError.invalid(lastError.map { String(describing: $0) } ?? "")
    }
}

public struct AICommandJSON: Codable, Hashable, Sendable {
    public var action: String
    public var subject: String
    public var shuffleScope: String
    public var artist: String
    public var genre: String
    public var mood: String
    public var era: String
    public var version: String
    public var activity: String

    public init(
        action: String,
        subject: String = "",
        shuffleScope: String = "",
        artist: String = "",
        genre: String = "",
        mood: String = "",
        era: String = "",
        version: String = "",
        activity: String = ""
    ) {
        self.action = action
        self.subject = subject
        self.shuffleScope = shuffleScope
        self.artist = artist
        self.genre = genre
        self.mood = mood
        self.era = era
        self.version = version
        self.activity = activity
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.action = try container.decode(String.self, forKey: .action)
        self.subject = Self.text(container, .subject)
        self.shuffleScope = Self.text(container, .shuffleScope)
        self.artist = Self.text(container, .artist)
        self.genre = Self.text(container, .genre)
        self.mood = Self.text(container, .mood)
        self.era = Self.text(container, .era)
        self.version = Self.text(container, .version)
        self.activity = Self.text(container, .activity)
    }

    private static func text(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String {
        guard let value = try? container.decodeIfPresent(String.self, forKey: key) else { return "" }
        return value
    }

    private enum CodingKeys: String, CodingKey {
        case action
        case subject
        case shuffleScope
        case artist
        case genre
        case mood
        case era
        case version
        case activity
    }
}

public struct AILyricsJSON: Codable, Hashable, Sendable {
    public var themes: [String]
    public var mood: String
    public var explanation: String

    public init(themes: [String], mood: String, explanation: String) {
        self.themes = themes
        self.mood = mood
        self.explanation = explanation
    }
}

public struct AIQueueJSON: Codable, Hashable, Sendable {
    public var opening: String
    public var vibe: String
    public var highlights: [String]
    public var summary: String

    public init(opening: String, vibe: String, highlights: [String], summary: String) {
        self.opening = opening
        self.vibe = vibe
        self.highlights = highlights
        self.summary = summary
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.summary = try container.decode(String.self, forKey: .summary)
        self.opening = try container.decodeIfPresent(String.self, forKey: .opening) ?? ""
        self.vibe = try container.decodeIfPresent(String.self, forKey: .vibe) ?? ""
        self.highlights = try container.decodeIfPresent([String].self, forKey: .highlights) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case opening
        case vibe
        case highlights
        case summary
    }
}

public struct AIPlaylistJSON: Codable, Hashable, Sendable {
    public var removals: [String]
    public var reorderedIds: [String]?
    public var reasoning: String

    public init(removals: [String], reorderedIds: [String]?, reasoning: String) {
        self.removals = removals
        self.reorderedIds = reorderedIds
        self.reasoning = reasoning
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.reasoning = try container.decode(String.self, forKey: .reasoning)
        self.removals = try container.decodeIfPresent([String].self, forKey: .removals) ?? []
        self.reorderedIds = try container.decodeIfPresent([String].self, forKey: .reorderedIds)
    }

    public func restricted(shown shownIDs: [String], all allIDs: [String]) -> Self {
        let known = Set(shownIDs)
        let removals = self.removals.filter { known.contains($0) }
        let reordered = self.reorderedIds.flatMap { ids -> [String]? in
            guard ids.sorted() == shownIDs.sorted() else { return nil }
            return ids + allIDs.dropFirst(shownIDs.count)
        }
        return Self(removals: removals, reorderedIds: reordered, reasoning: self.reasoning)
    }

    private enum CodingKeys: String, CodingKey {
        case removals
        case reorderedIds
        case reasoning
    }
}
