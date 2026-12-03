import Foundation

public enum DiggerMemoryStatus: String, CaseIterable, Codable, Sendable {
    case all
    case toRelisten = "to_relisten"
    case due
    case kept
    case wanted
    case owned
    case liked
    case passed
}

public enum DiggerMemoryUse: String, CaseIterable, Codable, Sendable {
    case opening
    case build
    case tension
    case peak
    case breather
    case closing
    case homeListening = "home_listening"
    case reference
}

public enum DiggerInfluenceSection: String, CaseIterable, Codable, Sendable {
    case all
    case releases
    case influences
}

public enum DiggerChore: String, CaseIterable, Codable, Sendable {
    case rank
    case dedup
    case tags
    case summary
}

public enum DiggerChoreScope: String, CaseIterable, Codable, Sendable {
    case memory
    case influence
    case foryou
}

public enum DiggerChoreEngine: String, CaseIterable, Codable, Sendable {
    case auto
    case ollama
    case builtin
}

public struct DiggerMemoryQuery: Hashable, Sendable {
    public var query: String?
    public var status: DiggerMemoryStatus
    public var use: DiggerMemoryUse?
    public var crateID: UUID?
    public var includeCrates: Bool
    public var limit: Int

    public init(
        query: String? = nil,
        status: DiggerMemoryStatus = .all,
        use: DiggerMemoryUse? = nil,
        crateID: UUID? = nil,
        includeCrates: Bool = true,
        limit: Int = 20
    ) {
        self.query = query
        self.status = status
        self.use = use
        self.crateID = crateID
        self.includeCrates = includeCrates
        self.limit = limit
    }
}

public struct DiggerMemorySave: Hashable, Sendable {
    public enum Target: Hashable, Sendable {
        case existing(UUID)
        case nowPlaying
        case url(URL)
        case videoID(String)
    }

    public static let maxReason = 500
    public static let maxSource = 300

    public var target: Target
    public var artist: String?
    public var title: String?
    public var version: String?
    public var reason: String
    public var source: String

    public init(target: Target, artist: String? = nil, title: String? = nil, version: String? = nil, reason: String, source: String) {
        self.target = target
        self.artist = artist
        self.title = title
        self.version = version
        self.reason = reason
        self.source = source
    }
}

public struct DiggerCrateSuggestion: Hashable, Sendable {
    public enum Crate: Hashable, Sendable {
        case existing(UUID)
        case new(name: String)
    }

    public static let maxFinds = 25
    public static let maxCrateName = 120

    public var crate: Crate
    public var findIDs: [UUID]
    public var reason: String
    public var source: String

    public init(crate: Crate, findIDs: [UUID], reason: String, source: String) {
        self.crate = crate
        self.findIDs = findIDs
        self.reason = reason
        self.source = source
    }
}

public struct DiggerInfluenceQuery: Hashable, Sendable {
    public var section: DiggerInfluenceSection
    public var unheardOnly: Bool
    public var refresh: Bool
    public var limit: Int

    public init(section: DiggerInfluenceSection = .all, unheardOnly: Bool = true, refresh: Bool = false, limit: Int = 20) {
        self.section = section
        self.unheardOnly = unheardOnly
        self.refresh = refresh
        self.limit = limit
    }
}

public struct DiggerChoreRequest: Hashable, Sendable {
    public var chore: DiggerChore
    public var scope: DiggerChoreScope
    public var goal: String?
    public var query: String?
    public var engine: DiggerChoreEngine
    public var limit: Int

    public init(
        chore: DiggerChore,
        scope: DiggerChoreScope = .memory,
        goal: String? = nil,
        query: String? = nil,
        engine: DiggerChoreEngine = .auto,
        limit: Int = 30
    ) {
        self.chore = chore
        self.scope = scope
        self.goal = goal
        self.query = query
        self.engine = engine
        self.limit = limit
    }
}

public enum DiggerMemoryURL {
    private static let videoHosts: Set = ["www.youtube.com", "youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"]
    private static let discogsHosts: Set = ["www.discogs.com", "discogs.com"]

    public static func validate(_ value: String) throws(DiggerToolError) -> URL {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              components.user == nil,
              components.password == nil,
              components.port == nil
        else {
            throw Self.error(trimmed)
        }
        if DiggerBandcampURL.isBandcampHost(host) {
            return try DiggerBandcampURL.validate(trimmed)
        }
        guard Self.videoHosts.contains(host) || Self.discogsHosts.contains(host), let url = components.url else {
            throw Self.error(trimmed)
        }
        return url
    }

    public static func videoID(in url: URL) -> String? {
        guard let host = url.host()?.lowercased(), videoHosts.contains(host) else { return nil }
        if host == "youtu.be" {
            let id = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return DiggerVideoID.isValid(id) ? id : nil
        }
        let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
        return id.flatMap { DiggerVideoID.isValid($0) ? $0 : nil }
    }

    public static func isMusicHost(_ url: URL) -> Bool {
        url.host()?.lowercased() == "music.youtube.com"
    }

    public static func discogsReleaseID(in url: URL) -> Int? {
        guard let host = url.host()?.lowercased(), discogsHosts.contains(host) else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard let index = parts.firstIndex(of: "release"), parts.indices.contains(index + 1) else { return nil }
        return Int(parts[index + 1].prefix { $0.isNumber })
    }

    private static func error(_ value: String) -> DiggerToolError {
        DiggerToolError(
            code: DiggerToolError.Code.invalidArgument,
            message: "\"\(value)\" is not an https Bandcamp, YouTube, YouTube Music or Discogs URL."
        )
    }
}

extension DiggerToolCall {
    static func parseDigging(_ tool: DiggerTool, _ reader: ArgumentReader) throws(DiggerToolError) -> DiggerToolCall? {
        switch tool {
        case .memorySearch:
            try .memorySearch(DiggerMemoryQuery(
                query: reader.optionalString("query"),
                status: reader.enumeration("status", default: .all),
                use: reader.has("use") ? reader.enumeration("use", default: .reference) : nil,
                crateID: reader.optionalUUID("crate_id"),
                includeCrates: reader.bool("include_crates", default: true),
                limit: reader.limit(default: 20, maximum: DiggerTool.maxDiggingResults)
            ))
        case .memorySave:
            try .memorySave(self.memorySave(reader))
        case .crateSuggest:
            try .crateSuggest(self.crateSuggestion(reader))
        case .likeCurrent:
            .likeCurrent
        case .influenceList:
            try .influenceList(DiggerInfluenceQuery(
                section: reader.enumeration("section", default: .all),
                unheardOnly: reader.bool("unheard_only", default: true),
                refresh: reader.bool("refresh", default: false),
                limit: reader.limit(default: 20, maximum: DiggerTool.maxDiggingResults)
            ))
        case .foryouList:
            try .foryouList(
                limit: reader.limit(default: 20, maximum: DiggerTool.maxDiggingResults),
                refresh: reader.bool("refresh", default: false)
            )
        case .dataChores:
            try .dataChores(self.choreRequest(reader))
        default:
            nil
        }
    }

    private static func memorySave(_ reader: ArgumentReader) throws(DiggerToolError) -> DiggerMemorySave {
        let reason = try reader.boundedString("reason", maximum: DiggerMemorySave.maxReason)
        let source = try reader.boundedString("source", maximum: DiggerMemorySave.maxSource)
        var targets: [DiggerMemorySave.Target] = []
        if let id = try reader.optionalUUID("find_id") {
            targets.append(.existing(id))
        }
        if try reader.bool("from_now_playing", default: false) {
            targets.append(.nowPlaying)
        }
        if let url = try reader.optionalString("url") {
            try targets.append(.url(DiggerMemoryURL.validate(url)))
        }
        if let videoID = try reader.optionalString("video_id") {
            guard DiggerVideoID.isValid(videoID) else {
                throw .invalidArgument("video_id", "\"\(videoID)\" is not a videoId (letters, digits, - and _).")
            }
            targets.append(.videoID(videoID))
        }
        guard let target = targets.first else {
            throw .invalidArgument("find_id", "give find_id, from_now_playing, url or video_id.")
        }
        guard targets.count == 1 else {
            throw .invalidArgument("find_id", "give only one of find_id, from_now_playing, url or video_id.")
        }
        return try DiggerMemorySave(
            target: target,
            artist: reader.optionalString("artist"),
            title: reader.optionalString("title"),
            version: reader.optionalString("version"),
            reason: reason,
            source: source
        )
    }

    private static func crateSuggestion(_ reader: ArgumentReader) throws(DiggerToolError) -> DiggerCrateSuggestion {
        let crate: DiggerCrateSuggestion.Crate
        if let id = try reader.optionalUUID("crate_id") {
            guard !reader.has("new_crate_name") else {
                throw .invalidArgument("crate_id", "give crate_id or new_crate_name, not both.")
            }
            crate = .existing(id)
        } else if let name = try reader.optionalString("new_crate_name") {
            guard name.count <= DiggerCrateSuggestion.maxCrateName else {
                throw .invalidArgument("new_crate_name", "use at most \(DiggerCrateSuggestion.maxCrateName) characters.")
            }
            crate = .new(name: name)
        } else {
            throw .missingArgument("crate_id")
        }
        let ids = try reader.uuids("find_ids", maximum: DiggerCrateSuggestion.maxFinds)
        return try DiggerCrateSuggestion(
            crate: crate,
            findIDs: ids,
            reason: reader.boundedString("reason", maximum: DiggerMemorySave.maxReason),
            source: reader.boundedString("source", maximum: DiggerMemorySave.maxSource)
        )
    }

    private static func choreRequest(_ reader: ArgumentReader) throws(DiggerToolError) -> DiggerChoreRequest {
        guard reader.has("chore") else { throw .missingArgument("chore") }
        return try DiggerChoreRequest(
            chore: reader.enumeration("chore", default: .summary),
            scope: reader.enumeration("scope", default: .memory),
            goal: reader.optionalString("goal").map { String($0.prefix(300)) },
            query: reader.optionalString("query"),
            engine: reader.enumeration("engine", default: .auto),
            limit: reader.limit(default: 30, maximum: DiggerTool.maxDiggingResults)
        )
    }
}

extension ArgumentReader {
    func optionalUUID(_ key: String) throws(DiggerToolError) -> UUID? {
        guard let string = try self.optionalString(key) else { return nil }
        guard let id = UUID(uuidString: string) else { throw .invalidArgument(key, "\"\(string)\" is not an id from memory_search.") }
        return id
    }

    func boundedString(_ key: String, maximum: Int) throws(DiggerToolError) -> String {
        let value = try self.requiredString(key)
        guard value.count <= maximum else { throw .invalidArgument(key, "use at most \(maximum) characters.") }
        return value
    }

    func uuids(_ key: String, maximum: Int) throws(DiggerToolError) -> [UUID] {
        guard let value = self.values[key] else { throw .missingArgument(key) }
        let items: [DiggerJSON] = if let array = value.arrayValue {
            array
        } else if value.stringValue != nil {
            [value]
        } else {
            throw .invalidArgument(key, "expected a list of ids.")
        }
        var ids: [UUID] = []
        for item in items {
            guard let raw = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), let id = UUID(uuidString: raw) else {
                throw .invalidArgument(key, "every id must come from memory_search.")
            }
            if !ids.contains(id) {
                ids.append(id)
            }
        }
        guard (1 ... maximum).contains(ids.count) else { throw .invalidArgument(key, "give between 1 and \(maximum) ids.") }
        return ids
    }
}
