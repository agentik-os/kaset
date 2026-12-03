import Foundation

enum SceneSourceError: LocalizedError, Equatable {
    case disabled
    case missingKey
    case rateLimited
    case refused
    case http(Int)
    case parse
    case notReadOnly

    var errorDescription: String? {
        switch self {
        case .disabled: String(localized: "This source is turned off in Settings → Digging.")
        case .missingKey: String(localized: "This source needs a key in Settings → Digging.")
        case .rateLimited: String(localized: "The source asks to slow down. Try again in a minute.")
        case .refused: String(localized: "The source refused the request.")
        case let .http(status): String(localized: "The source answered with error \(status).")
        case .parse: String(localized: "Could not read the source's answer.")
        case .notReadOnly: String(localized: "Only read-only requests are allowed.")
        }
    }
}

enum SceneGraphQLVariable: Encodable, Hashable, Sendable {
    case string(String)
    case int(Int)

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value): try container.encode(value)
        case let .int(value): try container.encode(value)
        }
    }
}

struct SceneGraphQLBody: Encodable, Sendable {
    let query: String
    let variables: [String: SceneGraphQLVariable]
}

actor SceneHTTPClient {
    struct HostPolicy: Sendable {
        var interval: Duration
        var windowLimit: Int?
        var window: Duration = .seconds(600)
        var maxWait: Duration?
    }

    static let shared = SceneHTTPClient()
    static let userAgent = "Kaset/1.0 ( https://github.com/agentik-os/kaset )"

    static let defaultPolicies: [String: HostPolicy] = [
        "musicbrainz.org": HostPolicy(interval: .milliseconds(1100)),
        "ra.co": HostPolicy(interval: .seconds(2), windowLimit: 30, maxWait: .seconds(20)),
    ]

    private let session: URLSession
    private let policies: [String: HostPolicy]
    private let fallbackPolicy: HostPolicy
    private let retryDelays: [Duration]
    private let sleep: @Sendable (Duration) async throws -> Void
    private let clock = ContinuousClock()
    private var nextAllowed: [String: ContinuousClock.Instant] = [:]
    private var windowStamps: [String: [ContinuousClock.Instant]] = [:]
    private(set) var requestCount = 0

    init(
        session: URLSession? = nil,
        policies: [String: HostPolicy] = SceneHTTPClient.defaultPolicies,
        fallbackPolicy: HostPolicy = HostPolicy(interval: .seconds(10)),
        retryDelays: [Duration] = [.seconds(2), .seconds(4), .seconds(8)],
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.httpCookieAcceptPolicy = .never
            configuration.timeoutIntervalForRequest = 20
            self.session = URLSession(configuration: configuration)
        }
        self.policies = policies
        self.fallbackPolicy = fallbackPolicy
        self.retryDelays = retryDelays
        self.sleep = sleep
    }

    func getJSON(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await self.data(for: request)
    }

    func postGraphQL(_ url: URL, query: String, variables: [String: SceneGraphQLVariable] = [:]) async throws -> Data {
        guard ResidentAdvisorQueries.isReadOnly(query) else { throw SceneSourceError.notReadOnly }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(SceneGraphQLBody(query: query, variables: variables))
        return try await self.data(for: request)
    }

    nonisolated static func json(_ data: Data) throws -> Any {
        do {
            return try JSONSerialization.jsonObject(with: data)
        } catch {
            throw SceneSourceError.parse
        }
    }

    func waitTime(for host: String) -> Duration {
        guard let next = self.nextAllowed[host] else { return .zero }
        return max(.zero, next - self.clock.now)
    }

    private func data(for request: URLRequest) async throws -> Data {
        let host = request.url?.host()?.lowercased() ?? ""
        var attempt = 0
        while true {
            try await self.reserveSlot(for: host)
            try Task.checkCancellation()
            self.requestCount += 1
            let (data, response) = try await self.session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch status {
            case 200 ..< 300:
                return data
            case 404:
                throw SceneSourceError.http(404)
            case 401, 403:
                throw SceneSourceError.refused
            case 429, 503:
                guard attempt < self.retryDelays.count else { throw SceneSourceError.rateLimited }
                let delay = self.retryDelays[attempt]
                attempt += 1
                self.nextAllowed[host] = max(self.nextAllowed[host] ?? self.clock.now, self.clock.now + delay)
            default:
                throw SceneSourceError.http(status)
            }
        }
    }

    private func reserveSlot(for host: String) async throws {
        let policy = self.policy(for: host)
        let now = self.clock.now
        let previousNext = self.nextAllowed[host]
        var start = max(now, previousNext ?? now)
        var stamps: [ContinuousClock.Instant] = []
        if let limit = policy.windowLimit {
            stamps = (self.windowStamps[host] ?? []).filter { start - $0 < policy.window }
            if stamps.count >= limit, let oldest = stamps.first {
                start = max(start, oldest + policy.window)
            }
        }
        let wait = start - now
        if let maxWait = policy.maxWait, wait > maxWait {
            throw SceneSourceError.rateLimited
        }
        if policy.windowLimit != nil {
            stamps = stamps.filter { start - $0 < policy.window }
            stamps.append(start)
            self.windowStamps[host] = stamps
        }
        let reserved = start + policy.interval
        self.nextAllowed[host] = reserved
        guard wait > .zero else { return }
        do {
            try await self.sleep(wait)
        } catch {
            self.release(host: host, stamp: start, reserved: reserved, previous: previousNext)
            throw error
        }
    }

    private func release(host: String, stamp: ContinuousClock.Instant, reserved: ContinuousClock.Instant, previous: ContinuousClock.Instant?) {
        if var stamps = self.windowStamps[host], let index = stamps.lastIndex(of: stamp) {
            stamps.remove(at: index)
            self.windowStamps[host] = stamps
        }
        if self.nextAllowed[host] == reserved {
            self.nextAllowed[host] = previous
        }
    }

    func reservedStampCount(for host: String) -> Int {
        self.windowStamps[host]?.count ?? 0
    }

    private func policy(for host: String) -> HostPolicy {
        if let exact = self.policies[host] {
            return exact
        }
        for (suffix, policy) in self.policies where host.hasSuffix("." + suffix) {
            return policy
        }
        return self.fallbackPolicy
    }
}
