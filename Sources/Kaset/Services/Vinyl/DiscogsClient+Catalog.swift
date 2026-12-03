import Foundation

actor DiscogsReleaseCache {
    static let shared = DiscogsReleaseCache()

    private enum Value {
        case release(DiscogsRelease)
        case master(DiscogsMaster)
    }

    private struct Entry {
        let value: Value
        let storedAt: ContinuousClock.Instant
        var usedAt: ContinuousClock.Instant
    }

    private let ttl: Duration
    private let capacity: Int
    private var entries: [String: Entry] = [:]

    init(ttl: Duration = .seconds(6 * 60 * 60), capacity: Int = 300) {
        self.ttl = ttl
        self.capacity = capacity
    }

    func release(_ id: Int) -> DiscogsRelease? {
        guard case let .release(release) = self.value(for: "release:\(id)") else { return nil }
        return release
    }

    func master(_ id: Int) -> DiscogsMaster? {
        guard case let .master(master) = self.value(for: "master:\(id)") else { return nil }
        return master
    }

    func store(_ release: DiscogsRelease) {
        self.insert(.release(release), for: "release:\(release.id)")
    }

    func store(_ master: DiscogsMaster) {
        self.insert(.master(master), for: "master:\(master.id)")
    }

    func removeAll() {
        self.entries.removeAll()
    }

    private func value(for key: String) -> Value? {
        let now = ContinuousClock.now
        guard var entry = self.entries[key] else { return nil }
        guard now - entry.storedAt < self.ttl else {
            self.entries[key] = nil
            return nil
        }
        entry.usedAt = now
        self.entries[key] = entry
        return entry.value
    }

    private func insert(_ value: Value, for key: String) {
        let now = ContinuousClock.now
        self.entries[key] = Entry(value: value, storedAt: now, usedAt: now)
        while self.entries.count > self.capacity,
              let oldest = self.entries.min(by: { $0.value.usedAt < $1.value.usedAt })?.key
        {
            self.entries[oldest] = nil
        }
    }
}

extension DiscogsClient {
    func searchReleases(
        artist: String?,
        track: String?,
        credit: String?,
        query: String?,
        token: String?,
        perPage: Int = 50
    ) async throws -> [DiscogsSearchHit] {
        let token = try Self.requireToken(token)
        var parameters = ["type": "release", "per_page": String(perPage)]
        for (key, value) in [("artist", artist), ("track", track), ("credit", credit), ("q", query)] {
            if let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                parameters[key] = value
            }
        }
        let data = try await self.get("/database/search", parameters: parameters, token: token)
        return DiscogsCatalogParser.searchHits(from: data)
    }

    func release(id: Int, token: String?, cache: DiscogsReleaseCache? = .shared) async throws -> DiscogsRelease {
        let token = try Self.requireToken(token)
        if let cached = await cache?.release(id) {
            return cached
        }
        let data = try await self.get("/releases/\(id)", token: token)
        guard let release = DiscogsCatalogParser.release(from: data) else { throw URLError(.cannotParseResponse) }
        await cache?.store(release)
        return release
    }

    func master(id: Int, token: String?, cache: DiscogsReleaseCache? = .shared) async throws -> DiscogsMaster {
        let token = try Self.requireToken(token)
        if let cached = await cache?.master(id) {
            return cached
        }
        let data = try await self.get("/masters/\(id)", token: token)
        guard let master = DiscogsCatalogParser.master(from: data) else { throw URLError(.cannotParseResponse) }
        await cache?.store(master)
        return master
    }

    func masterVersions(
        id: Int,
        token: String?,
        format: String?,
        country: String? = nil,
        page: Int = 1,
        perPage: Int = 100
    ) async throws -> DiscogsMasterVersionsPage {
        let token = try Self.requireToken(token)
        var parameters = ["page": String(page), "per_page": String(perPage)]
        if let format, !format.isEmpty {
            parameters["format"] = format
        }
        if let country, !country.isEmpty {
            parameters["country"] = country
        }
        let data = try await self.get("/masters/\(id)/versions", parameters: parameters, token: token)
        return DiscogsCatalogParser.masterVersions(from: data)
    }

    static func requireToken(_ token: String?) throws -> String {
        guard let token, !token.isEmpty else { throw DiscogsError.missingToken }
        return token
    }
}
