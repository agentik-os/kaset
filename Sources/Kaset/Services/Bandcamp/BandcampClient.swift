import Foundation
import Synchronization

enum BandcampError: LocalizedError {
    case badResponse(Int)
    case parse(String)
    case notSignedIn
    case rejected(String)
    case signInAgain
    case wishlistUnavailable

    var errorDescription: String? {
        switch self {
        case let .badResponse(code) where BandcampRequestLimiter.isThrottleStatus(code):
            String(localized: "Bandcamp asked Kaset to slow down (HTTP \(code)). Try again in a minute.")
        case let .badResponse(code): String(localized: "Bandcamp answered with HTTP \(code).")
        case let .parse(what): String(localized: "Could not read Bandcamp \(what).")
        case .notSignedIn: String(localized: "Sign in to Bandcamp first.")
        case let .rejected(message): message
        case .signInAgain: String(localized: "Bandcamp asked you to sign in again.")
        case .wishlistUnavailable: String(localized: "Couldn't load your Bandcamp wishlist.")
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
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private let logger = DiagnosticsLogger.api
    private let cookieHeader = Mutex<String?>(nil)
    private let limiter: BandcampRequestLimiter

    init(session: URLSession? = nil, limiter: BandcampRequestLimiter = .shared) {
        self.limiter = limiter
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.httpCookieAcceptPolicy = .never
            self.session = URLSession(configuration: configuration)
        }
    }

    func setCookieHeader(_ header: String?) {
        self.cookieHeader.withLock { $0 = header }
    }

    var hasSession: Bool {
        self.cookieHeader.withLock { $0 != nil }
    }

    func currentFan() async throws -> BandcampFan? {
        guard self.hasSession, let url = URL(string: "https://bandcamp.com/") else { return nil }
        let html = try await self.getHTML(url)
        return BandcampParser.fan(fromHomepageHTML: html)
    }

    func library(_ kind: BandcampLibraryKind, fanID: Int64, token: String? = nil, count: Int = 60) async throws
        -> BandcampLibraryPage
    {
        let start = token ?? (kind.isFollowList
            ? "\(Int(Date().timeIntervalSince1970) + 86400):0"
            : "\(Int(Date().timeIntervalSince1970) + 86400)::a::")
        let body: [String: Any] = ["fan_id": fanID, "older_than_token": start, "count": count]
        let json = try await self.postJSON("https://bandcamp.com/api/fancollection/1/\(kind.endpoint)", body: body)
        return BandcampParser.libraryPage(json, kind: kind)
    }

    func fanProfile(at url: URL) async throws -> BandcampFanProfile {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "bandcamp.com"
        components.path = "/" + (url.pathComponents.dropFirst().first ?? "")
        let profileURL = components.url ?? url
        let html = try await self.getHTML(profileURL)
        guard let profile = BandcampParser.fanProfile(fromHTML: html, url: profileURL) else {
            throw BandcampError.parse(String(localized: "fan page"))
        }
        return profile
    }

    func allItems(_ kind: BandcampLibraryKind, fanID: Int64, limit: Int = 1000) async throws -> [BandcampItem] {
        var items: [BandcampItem] = []
        var token: String?
        repeat {
            let page = try await self.library(kind, fanID: fanID, token: token, count: 500)
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            token = page.nextToken
        } while token != nil && items.count < limit
        return items
    }

    func allKeys(_ kind: BandcampLibraryKind, fanID: Int64, limit: Int? = 5000) async throws -> Set<String> {
        var keys = Set<String>()
        var token: String?
        var seenTokens = Set<String>()
        repeat {
            let page = try await self.library(kind, fanID: fanID, token: token, count: 500)
            keys.formUnion(page.items.compactMap(\.tralbumKey))
            token = page.nextToken
            if let token, !seenTokens.insert(token).inserted {
                break
            }
        } while token != nil && keys.count < (limit ?? .max)
        return keys
    }

    func setWishlisted(_ wishlisted: Bool, album: BandcampAlbum, fanID: Int64) async throws {
        guard let itemID = album.itemID, let itemType = album.itemType, let bandID = album.bandID else {
            throw BandcampError.parse(String(localized: "album page"))
        }
        let endpoint = wishlisted ? "collect_item_cb" : "uncollect_item_cb"
        try await self.postAction(endpoint, page: album.url, crumb: album.crumbs[endpoint], fields: [
            "fan_id": "\(fanID)",
            "item_id": "\(itemID)",
            "item_type": itemType,
            "band_id": "\(bandID)",
        ])
    }

    func setFollowing(_ following: Bool, bandID: Int64, bandURL: URL, fanID: Int64) async throws {
        try await self.postAction("fan_follow_band_cb", page: bandURL, crumb: nil, fields: [
            "fan_id": "\(fanID)",
            "band_id": "\(bandID)",
            "action": following ? "follow" : "unfollow",
        ])
    }

    static func isBandcampHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "bandcamp.com" || host.hasSuffix(".bandcamp.com")
    }

    static func actionRoot(page: URL) -> URL {
        if self.isBandcampHost(page) {
            return self.bandRoot(of: page)
        }
        return URL(string: "https://bandcamp.com") ?? self.bandRoot(of: page)
    }

    static func actionURL(_ endpoint: String, page: URL) -> URL {
        self.actionRoot(page: page).appendingPathComponent(endpoint)
    }

    private func postAction(_ endpoint: String, page: URL, crumb initialCrumb: String?, fields: [String: String]) async throws {
        let root = Self.actionRoot(page: page)
        let url = root.appendingPathComponent(endpoint)
        guard Self.isBandcampHost(url) else { throw BandcampError.parse("URL") }
        let origin = root.absoluteString
        let referer = Self.isBandcampHost(page) ? Self.stripTracking(page).absoluteString : origin + "/"
        var crumb = initialCrumb
        for _ in 0 ..< 3 {
            guard let cookies = self.cookieHeader.withLock({ $0 }) else { throw BandcampError.notSignedIn }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue(cookies, forHTTPHeaderField: "Cookie")
            request.setValue(referer, forHTTPHeaderField: "Referer")
            request.setValue(origin, forHTTPHeaderField: "Origin")
            request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            var form = fields
            if let crumb {
                form["crumb"] = crumb
            }
            request.httpBody = Self.formEncode(form).data(using: .utf8)
            let prepared = request
            let session = self.session
            let (data, response) = try await BandcampRequestLimiter.$isInteractive.withValue(true) {
                try await self.limiter.perform {
                    try await session.data(for: prepared)
                }
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                self.logger.error("Bandcamp: \(endpoint) answered HTTP \(status) without JSON")
                if (200 ..< 300).contains(status) {
                    throw BandcampError.signInAgain
                }
                throw BandcampError.badResponse(status)
            }
            if json["error"] as? String == "invalid_crumb", let fresh = json["crumb"] as? String {
                crumb = fresh
                continue
            }
            if json["ok"] as? Bool == true {
                return
            }
            if let message = json["error_message"] as? String ?? json["error"] as? String {
                self.logger.error("Bandcamp: \(endpoint) refused: \(message)")
                throw BandcampError.rejected(message)
            }
            throw BandcampError.badResponse(status)
        }
        throw BandcampError.rejected(String(localized: "Bandcamp refused the request."))
    }

    static func formEncode(_ fields: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return fields.sorted { $0.key < $1.key }.map { key, value in
            let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(key)=\(encoded)"
        }.joined(separator: "&")
    }

    func search(_ query: String, fansOnly: Bool = false) async throws -> [BandcampItem] {
        let body: [String: Any] = [
            "search_text": query, "search_filter": fansOnly ? "f" : "", "full_page": false, "fan_id": NSNull(),
        ]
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

    func album(at url: URL, interactive: Bool = false) async throws -> BandcampAlbum {
        let html = try await BandcampRequestLimiter.$isInteractive.withValue(interactive || BandcampRequestLimiter.isInteractive) {
            try await self.getHTML(Self.stripTracking(url))
        }
        guard let album = BandcampParser.album(fromHTML: html, url: Self.stripTracking(url)) else {
            throw BandcampError.parse(String(localized: "album page"))
        }
        BandcampStreamURLCache.shared.remember(album.tracks)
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

    func postJSON(_ urlString: String, body: [String: Any], sendCookies: Bool = true) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else { throw BandcampError.parse("URL") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if sendCookies {
            self.attachCookies(to: &request)
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await self.limitedData(for: request)
        try Self.check(response)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BandcampError.parse("JSON")
        }
        return json
    }

    func getHTML(_ url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        self.attachCookies(to: &request)
        let (data, response) = try await self.limitedData(for: request)
        try Self.check(response)
        return String(decoding: data, as: UTF8.self)
    }

    func getData(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        self.attachCookies(to: &request)
        let (data, response) = try await self.session.data(for: request)
        try Self.check(response)
        return data
    }

    func downloadFile(_ url: URL) async throws -> (URL, URLResponse) {
        var request = URLRequest(url: url, timeoutInterval: 600)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        self.attachCookies(to: &request)
        let (fileURL, response) = try await self.session.download(for: request)
        try Self.check(response)
        return (fileURL, response)
    }

    private func limitedData(for request: URLRequest) async throws -> (Data, URLResponse) {
        let session = self.session
        return try await self.limiter.perform {
            try await session.data(for: request)
        }
    }

    private func attachCookies(to request: inout URLRequest) {
        guard let url = request.url, Self.isBandcampHost(url),
              let cookies = self.cookieHeader.withLock({ $0 })
        else { return }
        request.setValue(cookies, forHTTPHeaderField: "Cookie")
    }

    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw BandcampError.badResponse(http.statusCode)
        }
    }
}
