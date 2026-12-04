import Foundation

struct DiscogsNamedRef: Codable, Hashable, Sendable {
    let id: Int
    let name: String
}

struct DiscogsSceneArtist: Codable, Hashable, Sendable {
    let id: Int
    let name: String
    let realName: String?
    let nameVariations: [String]
    let aliases: [DiscogsNamedRef]
    let groups: [DiscogsNamedRef]
    let members: [DiscogsNamedRef]
    let urls: [String]

    var pageURL: URL? {
        URL(string: "https://www.discogs.com/artist/\(self.id)")
    }
}

struct DiscogsSceneLabel: Codable, Hashable, Sendable {
    let id: Int
    let name: String
    let urls: [String]
    let sublabels: [DiscogsNamedRef]
    let parent: DiscogsNamedRef?

    var pageURL: URL? {
        URL(string: "https://www.discogs.com/label/\(self.id)")
    }

    var bandcampURL: URL? {
        self.urls.lazy.compactMap(URL.init(string:)).first { $0.host()?.lowercased().hasSuffix(".bandcamp.com") == true }
            .map(BandcampClient.bandRoot)
    }
}

struct DiscogsSceneRelease: Codable, Hashable, Sendable {
    let id: Int
    let title: String
    let artist: String?
    let labels: [String]
    let role: String?
    let year: Int?
    let catalogNumber: String?

    var creditedArtists: [String] {
        guard let artist else { return [] }
        return DiscogsSceneParser.splitCredit(artist)
    }
}

struct DiscogsSceneSearchHit: Codable, Hashable, Sendable {
    let id: Int
    let title: String
    let type: String
    let labels: [String]
    let year: Int?
}

enum DiscogsSceneParser {
    static func artist(_ data: Data) -> DiscogsSceneArtist? {
        guard let object = Self.object(data), let id = (object["id"] as? NSNumber)?.intValue,
              let name = object["name"] as? String
        else { return nil }
        return DiscogsSceneArtist(
            id: id,
            name: name,
            realName: Self.nonEmpty(object["realname"] as? String),
            nameVariations: object["namevariations"] as? [String] ?? [],
            aliases: Self.refs(object["aliases"]),
            groups: Self.refs(object["groups"]),
            members: Self.refs(object["members"]),
            urls: object["urls"] as? [String] ?? []
        )
    }

    static func label(_ data: Data) -> DiscogsSceneLabel? {
        guard let object = Self.object(data), let id = (object["id"] as? NSNumber)?.intValue,
              let name = object["name"] as? String
        else { return nil }
        return DiscogsSceneLabel(
            id: id,
            name: name,
            urls: object["urls"] as? [String] ?? [],
            sublabels: Self.refs(object["sublabels"]),
            parent: Self.refs([object["parent_label"] as Any]).first
        )
    }

    static func releases(_ data: Data) -> [DiscogsSceneRelease] {
        let rows = Self.object(data)?["releases"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let id = (row["id"] as? NSNumber)?.intValue, let title = row["title"] as? String else { return nil }
            let label = Self.nonEmpty(row["label"] as? String)
            return DiscogsSceneRelease(
                id: id,
                title: title,
                artist: Self.nonEmpty(row["artist"] as? String),
                labels: label.map { [Self.cleanName($0)] } ?? [],
                role: row["role"] as? String,
                year: (row["year"] as? NSNumber)?.intValue,
                catalogNumber: Self.nonEmpty(row["catno"] as? String)
            )
        }
    }

    static func search(_ data: Data) -> [DiscogsSceneSearchHit] {
        let rows = Self.object(data)?["results"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let id = (row["id"] as? NSNumber)?.intValue, let title = row["title"] as? String,
                  let type = row["type"] as? String
            else { return nil }
            var seen = Set<String>()
            let labels = (row["label"] as? [String] ?? []).map(Self.cleanName).filter { seen.insert(SceneIdentity.key(for: $0)).inserted }
            let year = (row["year"] as? String).flatMap(Int.init) ?? (row["year"] as? NSNumber)?.intValue
            return DiscogsSceneSearchHit(id: id, title: title, type: type, labels: labels, year: year)
        }
    }

    static func splitCredit(_ credit: String) -> [String] {
        let separators = #"\s+(?:&|and|vs\.?|Vs\.?|x|X|Feat\.?|feat\.?|Featuring|with)\s+|\s*,\s*|\s*/\s*"#
        return credit
            .replacingOccurrences(of: separators, with: "\u{1}", options: .regularExpression)
            .split(separator: "\u{1}")
            .map { Self.cleanName(String($0)) }
            .filter { !$0.isEmpty && !Self.isVarious($0) }
    }

    static func cleanName(_ name: String) -> String {
        name.replacingOccurrences(of: #"\s*\(\d+\)$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "*", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    static func isVarious(_ name: String) -> Bool {
        let key = SceneIdentity.key(for: name)
        return key == "various" || key == "various artists" || key == "unknown artist" || key == "not on label"
    }

    private static func refs(_ value: Any?) -> [DiscogsNamedRef] {
        (value as? [Any] ?? []).compactMap { item in
            guard let row = item as? [String: Any], let id = (row["id"] as? NSNumber)?.intValue,
                  let name = row["name"] as? String
            else { return nil }
            return DiscogsNamedRef(id: id, name: Self.cleanName(name))
        }
    }

    private static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension DiscogsClient {
    func sceneArtist(id: Int, token: String) async throws -> DiscogsSceneArtist? {
        try await DiscogsSceneParser.artist(self.get("/artists/\(id)", token: token))
    }

    func sceneArtistReleases(id: Int, token: String, perPage: Int = 75) async throws -> [DiscogsSceneRelease] {
        try await DiscogsSceneParser.releases(self.get(
            "/artists/\(id)/releases",
            parameters: ["sort": "year", "sort_order": "desc", "per_page": "\(perPage)"],
            token: token
        ))
    }

    func sceneLabel(id: Int, token: String) async throws -> DiscogsSceneLabel? {
        try await DiscogsSceneParser.label(self.get("/labels/\(id)", token: token))
    }

    func sceneLabelReleases(id: Int, token: String, perPage: Int = 100) async throws -> [DiscogsSceneRelease] {
        try await DiscogsSceneParser.releases(self.get(
            "/labels/\(id)/releases",
            parameters: ["per_page": "\(perPage)", "sort": "year", "sort_order": "desc"],
            token: token
        ))
    }

    func sceneSearch(_ query: String, type: String, token: String, perPage: Int = 5) async throws -> [DiscogsSceneSearchHit] {
        try await DiscogsSceneParser.search(self.get(
            "/database/search",
            parameters: ["q": query, "type": type, "per_page": "\(perPage)"],
            token: token
        ))
    }

    func sceneReleases(byArtist name: String, token: String, perPage: Int = 50) async throws -> [DiscogsSceneSearchHit] {
        try await DiscogsSceneParser.search(self.get(
            "/database/search",
            parameters: ["artist": name, "type": "release", "per_page": "\(perPage)"],
            token: token
        ))
    }
}
