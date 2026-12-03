import Foundation

enum DiscogsError: LocalizedError, Equatable {
    case missingToken
    case invalidToken
    case rateLimited
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .missingToken: String(localized: "Add your Discogs token in Settings → Digging.")
        case .invalidToken: String(localized: "Discogs refused the token. Check it in Settings → Digging.")
        case .rateLimited: String(localized: "Discogs asks to slow down. Try again in a minute.")
        case let .http(status): String(localized: "Discogs answered with error \(status).")
        }
    }
}

final class DiscogsClient: Sendable {
    static let shared = DiscogsClient()

    private static let baseURL = "https://api.discogs.com"
    private static let userAgent = "Kaset/1.0 +https://github.com/agentik-os/kaset"
    private static let marketplaceLookups = 8

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func vinylPressings(for query: VinylQuery, token: String?, currency: String) async throws -> [DiscogsPressing] {
        guard let token, !token.isEmpty else { throw DiscogsError.missingToken }
        let artist = query.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = query.title.trimmingCharacters(in: .whitespacesAndNewlines)

        var attempts: [[String: String]] = []
        if !artist.isEmpty, !title.isEmpty {
            attempts.append(["artist": artist, "release_title": title])
            attempts.append(["artist": artist, "track": title])
        }
        attempts.append(["q": query.searchText])

        var pressings: [DiscogsPressing] = []
        for parameters in attempts {
            let data = try await self.get(
                "/database/search",
                parameters: parameters.merging(["type": "release", "format": "Vinyl", "per_page": "30"]) { $1 },
                token: token
            )
            pressings = DiscogsParser.searchResults(from: data)
            if !pressings.isEmpty { break }
        }

        let lookups = Array(pressings.prefix(Self.marketplaceLookups))
        let tasks = lookups.map { pressing in
            (pressing.id, Task { () -> DiscogsParser.MarketplaceStats? in
                guard let data = try? await self.get(
                    "/marketplace/stats/\(pressing.id)",
                    parameters: ["curr_abbr": currency],
                    token: token
                ) else { return nil }
                return DiscogsParser.marketplaceStats(from: data)
            })
        }
        var stats: [Int: DiscogsParser.MarketplaceStats] = [:]
        for (id, task) in tasks {
            stats[id] = await task.value
        }
        return pressings.map { pressing in
            var pressing = pressing
            if let entry = stats[pressing.id] {
                pressing.lowestPrice = entry.lowestPrice
                pressing.currency = entry.currency
                pressing.forSaleCount = entry.forSaleCount
            }
            return pressing
        }
    }

    func verify(token: String) async throws -> String? {
        let data = try await self.get("/oauth/identity", parameters: [:], token: token)
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return object?["username"] as? String
    }

    func get(_ path: String, parameters: [String: String] = [:], token: String) async throws -> Data {
        try await self.send(method: "GET", path: path, parameters: parameters, body: nil, token: token)
    }

    func send(
        method: String,
        path: String,
        parameters: [String: String] = [:],
        body: Data? = nil,
        token: String
    ) async throws -> Data {
        guard var components = URLComponents(string: Self.baseURL + path) else { throw URLError(.badURL) }
        if !parameters.isEmpty {
            components.queryItems = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.discogs.v2.discogs+json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        await DiscogsRateLimiter.shared.acquire()
        let (data, response) = try await self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200 ..< 300: return data
        case 401, 403: throw DiscogsError.invalidToken
        case 429: throw DiscogsError.rateLimited
        default: throw DiscogsError.http(http.statusCode)
        }
    }
}

actor DiscogsRateLimiter {
    static let shared = DiscogsRateLimiter()

    private let limit: Int
    private let window: Duration
    private var stamps: [ContinuousClock.Instant] = []

    init(limit: Int = 55, window: Duration = .seconds(60)) {
        self.limit = limit
        self.window = window
    }

    func acquire() async {
        while true {
            let now = ContinuousClock.now
            self.stamps.removeAll { now - $0 >= self.window }
            if self.stamps.count < self.limit {
                self.stamps.append(now)
                return
            }
            guard let oldest = self.stamps.first else { return }
            try? await Task.sleep(until: oldest + self.window, clock: .continuous)
            if Task.isCancelled { return }
        }
    }
}

enum DiscogsParser {
    struct MarketplaceStats: Sendable, Equatable {
        let lowestPrice: Double?
        let currency: String?
        let forSaleCount: Int?
    }

    static func searchResults(from data: Data) -> [DiscogsPressing] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = object["results"] as? [[String: Any]]
        else { return [] }
        return results.compactMap(Self.pressing)
    }

    static func pressing(from result: [String: Any]) -> DiscogsPressing? {
        guard let id = (result["id"] as? NSNumber)?.intValue,
              let title = result["title"] as? String
        else { return nil }
        let uri = result["uri"] as? String ?? "/release/\(id)"
        guard let pageURL = URL(string: uri.hasPrefix("http") ? uri : "https://www.discogs.com\(uri)") else { return nil }
        let community = result["community"] as? [String: Any]
        let thumb = (result["thumb"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        return DiscogsPressing(
            id: id,
            title: title,
            year: (result["year"] as? String) ?? (result["year"] as? NSNumber)?.stringValue,
            country: result["country"] as? String,
            labels: Self.unique(result["label"] as? [String] ?? []),
            catalogNumber: result["catno"] as? String,
            formats: Self.unique(result["format"] as? [String] ?? []),
            thumbURL: thumb,
            pageURL: pageURL,
            have: (community?["have"] as? NSNumber)?.intValue,
            want: (community?["want"] as? NSNumber)?.intValue
        )
    }

    static func marketplaceStats(from data: Data) -> MarketplaceStats? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let lowest = object["lowest_price"] as? [String: Any]
        return MarketplaceStats(
            lowestPrice: (lowest?["value"] as? NSNumber)?.doubleValue,
            currency: lowest?["currency"] as? String,
            forSaleCount: (object["num_for_sale"] as? NSNumber)?.intValue
        )
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
