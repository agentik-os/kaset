import Foundation

enum BandcampError: LocalizedError {
    case badResponse(Int)
    case parse(String)

    var errorDescription: String? {
        switch self {
        case let .badResponse(code): String(localized: "Bandcamp answered with HTTP \(code).")
        case let .parse(what): String(localized: "Could not read Bandcamp \(what).")
        }
    }
}

struct BandcampDiscoverPage: Sendable {
    let items: [BandcampItem]
    let cursor: String?
}

final class BandcampClient: Sendable {
    static let shared = BandcampClient()

    private let session: URLSession
    private static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private let logger = DiagnosticsLogger.api

    init(session: URLSession = .shared) {
        self.session = session
    }

    func search(_ query: String) async throws -> [BandcampItem] {
        let body: [String: Any] = ["search_text": query, "search_filter": "", "full_page": false, "fan_id": NSNull()]
        let json = try await self.postJSON("https://bandcamp.com/api/bcsearch_public_api/1/autocomplete_elastic", body: body)
        let results = ((json["auto"] as? [String: Any])?["results"] as? [[String: Any]]) ?? []
        return results.compactMap(BandcampParser.searchItem)
    }

    func discover(
        tag: String?,
        format: BandcampFormat,
        slice: BandcampDiscoverSlice,
        cursor: String? = nil
    ) async throws -> BandcampDiscoverPage {
        var body: [String: Any] = [
            "category_id": format.rawValue,
            "geoname_id": 0,
            "slice": slice.rawValue,
            "size": 60,
            "cursor": cursor ?? "*",
            "include_result_types": ["a", "s"],
        ]
        body["tag_norm_names"] = tag.map { [BandcampParser.normalizedTag($0)] } ?? []
        let json = try await self.postJSON("https://bandcamp.com/api/discover/1/discover_web", body: body)
        let results = json["results"] as? [[String: Any]] ?? []
        return BandcampDiscoverPage(
            items: results.compactMap(BandcampParser.discoverItem),
            cursor: json["cursor"] as? String
        )
    }

    func album(at url: URL) async throws -> BandcampAlbum {
        let html = try await self.getHTML(Self.stripTracking(url))
        guard let album = BandcampParser.album(fromHTML: html, url: Self.stripTracking(url)) else {
            throw BandcampError.parse(String(localized: "album page"))
        }
        return album
    }

    func band(at url: URL) async throws -> BandcampBand {
        let root = Self.bandRoot(of: url)
        let musicURL = root.appendingPathComponent("music")
        let html = try await self.getHTML(musicURL)
        if let band = BandcampParser.band(fromHTML: html, root: root), !band.releases.isEmpty {
            return band
        }
        let home = try await self.getHTML(root)
        guard let band = BandcampParser.band(fromHTML: home, root: root) else {
            throw BandcampError.parse(String(localized: "artist page"))
        }
        return band
    }

    static func bandRoot(of url: URL) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = url.host
        return components.url ?? url
    }

    static func stripTracking(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.queryItems = nil
        components.scheme = "https"
        return components.url ?? url
    }

    private func postJSON(_ urlString: String, body: [String: Any]) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else { throw BandcampError.parse("URL") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await self.session.data(for: request)
        try Self.check(response)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BandcampError.parse("JSON")
        }
        return json
    }

    private func getHTML(_ url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await self.session.data(for: request)
        try Self.check(response)
        return String(decoding: data, as: UTF8.self)
    }

    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw BandcampError.badResponse(http.statusCode)
        }
    }
}
