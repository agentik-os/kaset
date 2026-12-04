import Foundation

public enum DiggerSearchKind: String, CaseIterable, Codable, Sendable {
    case any
    case album
    case track
    case artist
    case label
}

public enum DiggerDiscoverFormat: String, CaseIterable, Codable, Sendable {
    case all
    case vinyl
    case cd
    case cassette
}

public enum DiggerDiscoverSlice: String, CaseIterable, Codable, Sendable {
    case top
    case new
}

public enum DiggerPlaybackAction: String, CaseIterable, Codable, Sendable {
    case play
    case pause
    case toggle
    case next
    case previous
}

public enum DiggerToolCall: Hashable, Sendable {
    case nowPlaying
    case currentPage
    case bandcampSearch(query: String, kind: DiggerSearchKind, limit: Int)
    case bandcampRelease(url: URL)
    case bandcampArtist(url: URL, limit: Int)
    case bandcampSimilar(url: URL?)
    case bandcampDiscover(tag: String?, format: DiggerDiscoverFormat, slice: DiggerDiscoverSlice, limit: Int)
    case findVinyl(artist: String?, title: String?)
    case musicSearch(query: String, limit: Int)
    case playBandcamp(url: URL, track: Int?)
    case openBandcamp(url: URL)
    case playMusic(videoIDs: [String], startingAt: Int)
    case queueMusic(videoIDs: [String], next: Bool)
    case playback(action: DiggerPlaybackAction)
    case openWhereToBuy(artist: String?, title: String?)
    case bandcampWishlistAdd(url: URL)
    case memorySearch(DiggerMemoryQuery)
    case memorySave(DiggerMemorySave)
    case crateSuggest(DiggerCrateSuggestion)
    case likeCurrent
    case influenceList(DiggerInfluenceQuery)
    case foryouList(limit: Int, refresh: Bool)
    case dataChores(DiggerChoreRequest)
    case versionCheck(DiggerVersionQuery)
    case sceneSearch(query: String, limit: Int)
    case sceneArtist(DiggerSceneSubject)
    case sceneLabel(DiggerSceneSubject)
    case sceneNextNights(limit: Int, refresh: Bool)
    case bandcampFollow(url: URL)

    public var tool: DiggerTool {
        switch self {
        case .nowPlaying: .nowPlaying
        case .currentPage: .currentPage
        case .bandcampSearch: .bandcampSearch
        case .bandcampRelease: .bandcampRelease
        case .bandcampArtist: .bandcampArtist
        case .bandcampSimilar: .bandcampSimilar
        case .bandcampDiscover: .bandcampDiscover
        case .findVinyl: .findVinyl
        case .musicSearch: .musicSearch
        case .playBandcamp: .playBandcamp
        case .openBandcamp: .openBandcamp
        case .playMusic: .playMusic
        case .queueMusic: .queueMusic
        case .playback: .playback
        case .openWhereToBuy: .openWhereToBuy
        case .bandcampWishlistAdd: .bandcampWishlistAdd
        case .memorySearch: .memorySearch
        case .memorySave: .memorySave
        case .crateSuggest: .crateSuggest
        case .likeCurrent: .likeCurrent
        case .influenceList: .influenceList
        case .foryouList: .foryouList
        case .dataChores: .dataChores
        case .versionCheck: .versionCheck
        case .sceneSearch: .sceneSearch
        case .sceneArtist: .sceneArtist
        case .sceneLabel: .sceneLabel
        case .sceneNextNights: .sceneNextNights
        case .bandcampFollow: .bandcampFollow
        }
    }

    public static func parse(tool name: String, arguments: DiggerJSON) throws(DiggerToolError) -> DiggerToolCall {
        guard let tool = DiggerTool(rawValue: name.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw .unknownTool(name)
        }
        let reader = try ArgumentReader(arguments)
        if let call = try Self.parseBandcamp(tool, reader) {
            return call
        }
        if let call = try Self.parseDigging(tool, reader) {
            return call
        }
        if let call = try Self.parseScenes(tool, reader) {
            return call
        }
        return try Self.parseOther(tool, reader)
    }

    private static func parseBandcamp(_ tool: DiggerTool, _ reader: ArgumentReader) throws(DiggerToolError) -> DiggerToolCall? {
        switch tool {
        case .bandcampSearch:
            try .bandcampSearch(
                query: reader.requiredString("query"),
                kind: reader.enumeration("kind", default: .any),
                limit: reader.limit(default: 10)
            )
        case .bandcampRelease:
            try .bandcampRelease(url: reader.bandcampURL("url"))
        case .bandcampArtist:
            try .bandcampArtist(url: reader.bandcampURL("url"), limit: reader.limit(default: 25))
        case .bandcampSimilar:
            try .bandcampSimilar(url: reader.optionalBandcampURL("url"))
        case .bandcampDiscover:
            try .bandcampDiscover(
                tag: reader.optionalString("tag"),
                format: reader.enumeration("format", default: .all),
                slice: reader.enumeration("slice", default: .top),
                limit: reader.limit(default: 20)
            )
        case .playBandcamp:
            try .playBandcamp(url: reader.bandcampURL("url"), track: reader.optionalPositiveInt("track"))
        case .openBandcamp:
            try .openBandcamp(url: reader.bandcampURL("url"))
        case .bandcampWishlistAdd:
            try .bandcampWishlistAdd(url: reader.bandcampURL("url"))
        default:
            nil
        }
    }

    private static func parseOther(_ tool: DiggerTool, _ reader: ArgumentReader) throws(DiggerToolError) -> DiggerToolCall {
        switch tool {
        case .nowPlaying:
            return .nowPlaying
        case .currentPage:
            return .currentPage
        case .findVinyl:
            return try .findVinyl(artist: reader.optionalString("artist"), title: reader.optionalString("title"))
        case .openWhereToBuy:
            return try .openWhereToBuy(artist: reader.optionalString("artist"), title: reader.optionalString("title"))
        case .musicSearch:
            return try .musicSearch(query: reader.requiredString("query"), limit: reader.limit(default: 10))
        case .playMusic:
            let videoIDs = try reader.videoIDs("videoIds")
            let start = try reader.optionalPositiveInt("startingAt") ?? 1
            guard start <= videoIDs.count else {
                throw .invalidArgument("startingAt", "must be between 1 and \(videoIDs.count).")
            }
            return .playMusic(videoIDs: videoIDs, startingAt: start)
        case .queueMusic:
            return try .queueMusic(videoIDs: reader.videoIDs("videoIds"), next: reader.bool("next", default: false))
        case .playback:
            guard reader.has("action") else { throw .missingArgument("action") }
            return try .playback(action: reader.enumeration("action", default: .toggle))
        default:
            throw .unknownTool(tool.rawValue)
        }
    }
}

public enum DiggerBandcampURL {
    public static func validate(_ value: String) throws(DiggerToolError) -> URL {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              Self.isBandcampHost(host),
              components.user == nil,
              components.password == nil,
              components.port == nil
        else {
            throw .notBandcampURL(trimmed)
        }
        components.scheme = "https"
        components.host = host
        components.query = nil
        components.fragment = nil
        guard let url = components.url else { throw .notBandcampURL(trimmed) }
        return url
    }

    public static func isBandcampHost(_ host: String) -> Bool {
        let host = host.lowercased()
        guard host == "bandcamp.com" || host.hasSuffix(".bandcamp.com") else { return false }
        let label = host.dropLast("bandcamp.com".count)
        return !label.contains("..") && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." }
    }

    public static func isRelease(_ url: URL) -> Bool {
        url.path.contains("/album/") || url.path.contains("/track/")
    }
}

public enum DiggerVideoID {
    private static let allowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    )

    public static func isValid(_ value: String) -> Bool {
        !value.isEmpty && value.unicodeScalars.allSatisfy(self.allowed.contains)
    }
}

struct ArgumentReader {
    let values: [String: DiggerJSON]

    init(_ arguments: DiggerJSON) throws(DiggerToolError) {
        switch arguments {
        case .null:
            self.values = [:]
        case let .object(object):
            self.values = object.filter { !$0.value.isNull }
        default:
            throw DiggerToolError(code: DiggerToolError.Code.invalidArgument, message: "Arguments must be a JSON object.")
        }
    }

    func has(_ key: String) -> Bool {
        self.values[key] != nil
    }

    func requiredString(_ key: String) throws(DiggerToolError) -> String {
        guard let value = try self.optionalString(key) else { throw .missingArgument(key) }
        return value
    }

    func optionalString(_ key: String) throws(DiggerToolError) -> String? {
        guard let value = self.values[key] else { return nil }
        guard let string = value.stringValue else { throw .invalidArgument(key, "expected a string.") }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func int(_ key: String) throws(DiggerToolError) -> Int? {
        guard let value = self.values[key] else { return nil }
        if let int = value.intValue {
            return int
        }
        if let string = value.stringValue, let int = Int(string.trimmingCharacters(in: .whitespaces)) {
            return int
        }
        throw .invalidArgument(key, "expected an integer.")
    }

    func limit(default defaultValue: Int, maximum: Int = DiggerTool.maxResults) throws(DiggerToolError) -> Int {
        guard let value = try self.int("limit") else { return defaultValue }
        return min(max(value, 1), maximum)
    }

    func optionalPositiveInt(_ key: String) throws(DiggerToolError) -> Int? {
        guard let value = try self.int(key) else { return nil }
        guard value >= 1 else { throw .invalidArgument(key, "must be 1 or more.") }
        return value
    }

    func bool(_ key: String, default defaultValue: Bool) throws(DiggerToolError) -> Bool {
        guard let value = self.values[key] else { return defaultValue }
        if let bool = value.boolValue {
            return bool
        }
        switch value.stringValue?.lowercased() {
        case "true": return true
        case "false": return false
        default: throw .invalidArgument(key, "expected true or false.")
        }
    }

    func enumeration<T: RawRepresentable & CaseIterable>(_ key: String, default defaultValue: T) throws(DiggerToolError) -> T
        where T.RawValue == String
    {
        guard let value = self.values[key] else { return defaultValue }
        guard let string = value.stringValue else { throw .invalidArgument(key, "expected a string.") }
        guard let parsed = T(rawValue: string.trimmingCharacters(in: .whitespaces).lowercased()) else {
            let allowed = T.allCases.map(\.rawValue).joined(separator: ", ")
            throw .invalidArgument(key, "expected one of \(allowed).")
        }
        return parsed
    }

    func bandcampURL(_ key: String) throws(DiggerToolError) -> URL {
        guard let url = try self.optionalBandcampURL(key) else { throw .missingArgument(key) }
        return url
    }

    func optionalBandcampURL(_ key: String) throws(DiggerToolError) -> URL? {
        guard let string = try self.optionalString(key) else { return nil }
        return try DiggerBandcampURL.validate(string)
    }

    func videoIDs(_ key: String) throws(DiggerToolError) -> [String] {
        guard let value = self.values[key] else { throw .missingArgument(key) }
        let items: [DiggerJSON] = if let array = value.arrayValue {
            array
        } else if value.stringValue != nil {
            [value]
        } else {
            throw .invalidArgument(key, "expected a list of videoIds.")
        }
        var ids: [String] = []
        for item in items {
            guard let raw = item.stringValue else { throw .invalidArgument(key, "every videoId must be a string.") }
            let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard DiggerVideoID.isValid(id) else {
                throw .invalidArgument(key, "\"\(raw)\" is not a videoId (letters, digits, - and _).")
            }
            ids.append(id)
        }
        guard !ids.isEmpty else { throw .invalidArgument(key, "give at least one videoId.") }
        return Array(ids.prefix(DiggerTool.maxVideoIDs))
    }
}
