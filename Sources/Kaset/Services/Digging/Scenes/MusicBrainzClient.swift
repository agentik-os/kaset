import Foundation

struct MusicBrainzClient: Sendable {
    static let shared = MusicBrainzClient(http: .shared)

    let http: SceneHTTPClient

    private static let base = "https://musicbrainz.org/ws/2"

    func searchArtists(name: String, limit: Int = 5) async throws -> [SceneMusicBrainzCandidate] {
        let escaped = name.replacingOccurrences(of: "\"", with: "")
        guard let url = Self.url("/artist/", ["query": "artist:\"\(escaped)\"", "limit": "\(limit)"]) else { return [] }
        return try await MusicBrainzParser.artistSearch(SceneHTTPClient.json(self.http.getJSON(url)))
    }

    func artists(linkedTo resource: URL) async throws -> [SceneMusicBrainzCandidate] {
        let root = resource.absoluteString
        let variants = root.hasSuffix("/") ? [root, String(root.dropLast())] : [root + "/", root]
        for variant in variants {
            guard let url = Self.url("/url", ["resource": variant, "inc": "artist-rels"]) else { continue }
            do {
                let found = try await MusicBrainzParser.urlLookupArtists(SceneHTTPClient.json(self.http.getJSON(url)))
                if !found.isEmpty {
                    return found
                }
            } catch SceneSourceError.http(404) {
                continue
            }
        }
        return []
    }

    func artist(mbid: String) async throws -> MusicBrainzArtistDetail? {
        guard let url = Self.url("/artist/\(mbid)", ["inc": "url-rels+artist-rels+event-rels+aliases"]) else { return nil }
        return try await MusicBrainzParser.artistDetail(SceneHTTPClient.json(self.http.getJSON(url)))
    }

    func events(artistMBID: String, fetchedAt: Date = .now) async throws -> [SceneEvent] {
        guard let url = Self.url("/event", ["artist": artistMBID, "inc": "place-rels+event-rels", "limit": "100"]) else { return [] }
        return try await MusicBrainzParser.eventsBrowse(SceneHTTPClient.json(self.http.getJSON(url)), fetchedAt: fetchedAt)
    }

    func event(id: String, fetchedAt: Date = .now) async throws -> SceneEvent? {
        guard let url = Self.url("/event/\(id)", ["inc": "artist-rels+place-rels+event-rels+url-rels"]) else { return nil }
        return try await MusicBrainzParser.event(SceneHTTPClient.json(self.http.getJSON(url)), fetchedAt: fetchedAt)
    }

    static func url(_ path: String, _ parameters: [String: String]) -> URL? {
        guard var components = URLComponents(string: base + path) else { return nil }
        var items = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        items.append(URLQueryItem(name: "fmt", value: "json"))
        components.queryItems = items
        return components.url
    }
}
