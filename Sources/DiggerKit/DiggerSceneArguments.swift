import Foundation

public enum DiggerVersionFormat: String, CaseIterable, Codable, Sendable {
    case all
    case vinyl
    case cd
    case digital
}

public struct DiggerVersionQuery: Hashable, Sendable {
    public static let maxCandidates = 25

    public var artist: String?
    public var title: String?
    public var format: DiggerVersionFormat
    public var limit: Int

    public init(artist: String? = nil, title: String? = nil, format: DiggerVersionFormat = .all, limit: Int = 10) {
        self.artist = artist
        self.title = title
        self.format = format
        self.limit = limit
    }
}

public struct DiggerSceneSubject: Hashable, Sendable {
    public static let maxName = 200

    public var name: String
    public var bandcampURL: URL?
    public var discogsID: Int?
    public var raSlug: String?
    public var mbid: String?
    public var limit: Int

    public init(name: String, bandcampURL: URL? = nil, discogsID: Int? = nil, raSlug: String? = nil, mbid: String? = nil, limit: Int = 10) {
        self.name = name
        self.bandcampURL = bandcampURL
        self.discogsID = discogsID
        self.raSlug = raSlug
        self.mbid = mbid
        self.limit = limit
    }
}

public enum DiggerSceneIdentifier {
    public static func isSlug(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 128 && value.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil
    }

    public static func isMBID(_ value: String) -> Bool {
        value.range(of: #"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"#, options: .regularExpression) != nil
    }
}

extension DiggerToolCall {
    static func parseScenes(_ tool: DiggerTool, _ reader: ArgumentReader) throws(DiggerToolError) -> DiggerToolCall? {
        switch tool {
        case .versionCheck:
            try .versionCheck(DiggerVersionQuery(
                artist: reader.optionalString("artist"),
                title: reader.optionalString("title"),
                format: reader.enumeration("format", default: .all),
                limit: reader.limit(default: 10, maximum: DiggerVersionQuery.maxCandidates)
            ))
        case .sceneSearch:
            try .sceneSearch(query: self.sceneQuery(reader), limit: reader.limit(default: 10))
        case .sceneArtist:
            try .sceneArtist(self.sceneSubject(reader, allowsArtistIDs: true))
        case .sceneLabel:
            try .sceneLabel(self.sceneSubject(reader, allowsArtistIDs: false))
        case .sceneNextNights:
            try .sceneNextNights(
                limit: reader.limit(default: 20, maximum: DiggerTool.maxDiggingResults),
                refresh: reader.bool("refresh", default: false)
            )
        case .bandcampFollow:
            try .bandcampFollow(url: reader.bandcampURL("url"))
        default:
            nil
        }
    }

    private static func sceneQuery(_ reader: ArgumentReader) throws(DiggerToolError) -> String {
        let query = try reader.requiredString("query")
        guard query.count >= 2 else { throw .invalidArgument("query", "use at least 2 characters.") }
        guard query.count <= DiggerSceneSubject.maxName else {
            throw .invalidArgument("query", "use at most \(DiggerSceneSubject.maxName) characters.")
        }
        return query
    }

    private static func sceneSubject(_ reader: ArgumentReader, allowsArtistIDs: Bool) throws(DiggerToolError) -> DiggerSceneSubject {
        let name = try reader.requiredString("name")
        guard name.count <= DiggerSceneSubject.maxName else {
            throw .invalidArgument("name", "use at most \(DiggerSceneSubject.maxName) characters.")
        }
        var subject = try DiggerSceneSubject(
            name: name,
            bandcampURL: reader.optionalBandcampURL("bandcamp_url"),
            discogsID: reader.optionalPositiveInt("discogs_id"),
            limit: reader.limit(default: 10)
        )
        guard allowsArtistIDs else { return subject }
        if let slug = try reader.optionalString("ra_slug") {
            guard DiggerSceneIdentifier.isSlug(slug) else { throw .invalidArgument("ra_slug", "\"\(slug)\" is not a Resident Advisor slug.") }
            subject.raSlug = slug
        }
        if let mbid = try reader.optionalString("mbid") {
            guard DiggerSceneIdentifier.isMBID(mbid) else { throw .invalidArgument("mbid", "\"\(mbid)\" is not a MusicBrainz id.") }
            subject.mbid = mbid.lowercased()
        }
        return subject
    }
}
