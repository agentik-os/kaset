import Foundation
import Synchronization

final class ResidentAdvisorClient: Sendable {
    static let shared = ResidentAdvisorClient(http: .shared)

    private static let endpoint = URL(string: "https://ra.co/graphql")

    let http: SceneHTTPClient
    private let refusedThisSession = Mutex(false)
    private let isEnabled: @Sendable () -> Bool

    init(http: SceneHTTPClient, isEnabled: @escaping @Sendable () -> Bool = { SceneSettings.isRAEnabled }) {
        self.http = http
        self.isEnabled = isEnabled
    }

    var isAvailable: Bool {
        self.isEnabled() && !self.refusedThisSession.withLock { $0 }
    }

    var wasRefused: Bool {
        self.refusedThisSession.withLock { $0 }
    }

    func artistEvents(slugs: [String], kind: ResidentAdvisorQueries.EventKind, limit: Int = 20, fetchedAt: Date = .now) async throws
        -> [String: ResidentAdvisorArtistEvents]
    {
        let valid = slugs.filter(ResidentAdvisorQueries.isValidSlug)
        var results: [String: ResidentAdvisorArtistEvents] = [:]
        for start in stride(from: 0, to: valid.count, by: ResidentAdvisorQueries.maxBatch) {
            let batch = Array(valid[start ..< min(start + ResidentAdvisorQueries.maxBatch, valid.count)])
            var variables: [String: SceneGraphQLVariable] = [:]
            for (index, slug) in batch.enumerated() {
                variables["s\(index)"] = .string(slug)
            }
            let json = try await self.post(
                ResidentAdvisorQueries.artistEvents(slugCount: batch.count, kind: kind, limit: limit),
                variables: variables
            )
            for (index, value) in ResidentAdvisorParser.artistEvents(json, count: batch.count, fetchedAt: fetchedAt) {
                results[batch[index]] = value
            }
        }
        return results
    }

    func profile(slug: String) async throws -> ResidentAdvisorProfile? {
        guard ResidentAdvisorQueries.isValidSlug(slug) else { return nil }
        return try await ResidentAdvisorParser.profile(self.post(ResidentAdvisorQueries.artistProfile, variables: ["s": .string(slug)]))
    }

    func event(id: String, fetchedAt: Date = .now) async throws -> SceneEvent? {
        guard id.allSatisfy(\.isNumber), !id.isEmpty else { return nil }
        return try await ResidentAdvisorParser.eventDetail(
            self.post(ResidentAdvisorQueries.eventDetail, variables: ["id": .string(id)]),
            fetchedAt: fetchedAt
        )
    }

    func search(terms: [String]) async throws -> [String: [ResidentAdvisorSearchHit]] {
        var results: [String: [ResidentAdvisorSearchHit]] = [:]
        for start in stride(from: 0, to: terms.count, by: ResidentAdvisorQueries.maxBatch) {
            let batch = Array(terms[start ..< min(start + ResidentAdvisorQueries.maxBatch, terms.count)])
            var variables: [String: SceneGraphQLVariable] = [:]
            for (index, term) in batch.enumerated() {
                variables["t\(index)"] = .string(term)
            }
            let json = try await self.post(ResidentAdvisorQueries.search(count: batch.count), variables: variables)
            for (index, hits) in ResidentAdvisorParser.search(json, count: batch.count) {
                results[batch[index]] = hits
            }
        }
        return results
    }

    func promoter(id: String, fetchedAt: Date = .now) async throws -> ResidentAdvisorEventList? {
        guard id.allSatisfy(\.isNumber), !id.isEmpty else { return nil }
        return try await ResidentAdvisorParser.promoter(
            self.post(ResidentAdvisorQueries.promoter, variables: ["id": .string(id)]),
            fetchedAt: fetchedAt
        )
    }

    func venue(id: String, fetchedAt: Date = .now) async throws -> ResidentAdvisorEventList? {
        guard id.allSatisfy(\.isNumber), !id.isEmpty else { return nil }
        return try await ResidentAdvisorParser.venue(
            self.post(ResidentAdvisorQueries.venue, variables: ["id": .string(id)]),
            fetchedAt: fetchedAt
        )
    }

    func listings(areaID: Int, from: SceneDay, to: SceneDay, maxPages: Int = 3, fetchedAt: Date = .now) async throws -> [SceneEvent] {
        var events: [SceneEvent] = []
        for page in 1 ... max(1, maxPages) {
            let json = try await self.post(ResidentAdvisorQueries.eventListings, variables: [
                "area": .int(areaID),
                "from": .string(from.isoString),
                "to": .string(to.isoString),
                "page": .int(page),
            ])
            let result = ResidentAdvisorParser.listings(json, fetchedAt: fetchedAt)
            events += result.events
            if result.events.isEmpty || events.count >= result.total {
                break
            }
        }
        return events
    }

    func areas(matching term: String) async throws -> [SceneHomePlace] {
        try await ResidentAdvisorParser.areas(self.post(ResidentAdvisorQueries.areas, variables: ["t": .string(term)]))
    }

    private func post(_ document: String, variables: [String: SceneGraphQLVariable]) async throws -> Any {
        guard self.isEnabled() else { throw SceneSourceError.disabled }
        guard !self.wasRefused else { throw SceneSourceError.refused }
        guard let endpoint = Self.endpoint else { throw SceneSourceError.parse }
        do {
            return try await SceneHTTPClient.json(self.http.postGraphQL(endpoint, query: document, variables: variables))
        } catch SceneSourceError.refused {
            self.refusedThisSession.withLock { $0 = true }
            throw SceneSourceError.refused
        }
    }
}
