import Foundation
import Observation

enum DiscogsWatchParser {
    static func entities(from data: Data, kind: VinylWatch.Kind) -> [DiscogsEntity] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = object["results"] as? [[String: Any]]
        else { return [] }
        return results.compactMap { result in
            guard let id = (result["id"] as? NSNumber)?.intValue,
                  let title = result["title"] as? String
            else { return nil }
            let thumb = (result["thumb"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
            return DiscogsEntity(id: id, kind: kind, name: title, thumbURL: thumb)
        }
    }

    static func releases(from data: Data) -> [WatchedRelease] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let releases = object["releases"] as? [[String: Any]]
        else { return [] }
        return releases.compactMap { entry in
            guard let id = (entry["id"] as? NSNumber)?.intValue,
                  let title = entry["title"] as? String
            else { return nil }
            if let role = entry["role"] as? String, role != "Main" { return nil }
            let year = (entry["year"] as? NSNumber)?.intValue ?? Int(entry["year"] as? String ?? "")
            let thumb = (entry["thumb"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
            return WatchedRelease(
                id: id,
                title: title,
                artist: entry["artist"] as? String,
                label: entry["label"] as? String,
                catalogNumber: (entry["catno"] as? String).flatMap { $0 == "none" ? nil : $0 },
                year: year.flatMap { $0 > 0 ? $0 : nil },
                format: entry["format"] as? String,
                thumbURL: thumb,
                isMaster: (entry["type"] as? String) == "master"
            )
        }
    }
}

@MainActor
@Observable
final class VinylWatchService {
    static let shared = VinylWatchService()
    static let refreshInterval: TimeInterval = 12 * 3600

    private(set) var watches: [VinylWatch] = []
    private(set) var feed: [WatchedRelease] = []
    private(set) var isChecking = false
    private(set) var lastError: String?

    @ObservationIgnored private var didLoad = false
    private let logger = DiagnosticsLogger.api

    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Kaset", isDirectory: true)
            .appendingPathComponent("vinyl-watchlist.json")
    }

    var newCount: Int {
        self.feed.count(where: \.isNew)
    }

    func loadIfNeeded() {
        guard !self.didLoad else { return }
        self.didLoad = true
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        self.watches = (try? JSONDecoder().decode([VinylWatch].self, from: data)) ?? []
    }

    func isWatching(kind: VinylWatch.Kind, discogsID: Int) -> Bool {
        self.watches.contains { $0.kind == kind && $0.discogsID == discogsID }
    }

    func search(_ text: String, kind: VinylWatch.Kind) async throws -> [DiscogsEntity] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let data = try await DiscogsClient.shared.get(
            "/database/search",
            parameters: ["q": trimmed, "type": kind.rawValue, "per_page": "10"],
            token: self.requireToken()
        )
        return DiscogsWatchParser.entities(from: data, kind: kind)
    }

    func add(_ entity: DiscogsEntity) async {
        self.loadIfNeeded()
        guard !self.isWatching(kind: entity.kind, discogsID: entity.id) else { return }
        let watch = VinylWatch(kind: entity.kind, discogsID: entity.id, name: entity.name, thumbURL: entity.thumbURL, addedAt: .now)
        self.watches.append(watch)
        self.save()
        await self.check(watchIDs: [watch.id])
    }

    func addByName(_ name: String, kind: VinylWatch.Kind) async -> Bool {
        guard let results = try? await self.search(name, kind: kind) else { return false }
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let match = results.first {
            $0.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) == folded
        } ?? results.first
        guard let match else { return false }
        await self.add(match)
        return true
    }

    func remove(_ watch: VinylWatch) {
        self.watches.removeAll { $0.id == watch.id }
        self.feed.removeAll { $0.watchID == watch.id }
        self.save()
    }

    func markAllSeen() {
        for index in self.watches.indices {
            let ids = self.feed.filter { $0.watchID == self.watches[index].id }.map(\.id)
            self.watches[index].seenReleaseIDs.formUnion(ids)
        }
        self.feed = self.feed.map { release in
            var release = release
            release.isNew = false
            return release
        }
        self.save()
    }

    func refreshIfStale() async {
        self.loadIfNeeded()
        let stale = self.watches.contains { watch in
            guard let last = watch.lastCheckedAt else { return true }
            return Date.now.timeIntervalSince(last) > Self.refreshInterval
        }
        if stale || self.feed.isEmpty {
            await self.check(watchIDs: nil)
        }
    }

    func check(watchIDs: Set<String>?) async {
        self.loadIfNeeded()
        guard !self.isChecking else { return }
        guard let token = DiscogsTokenStore.shared.token else {
            self.lastError = DiscogsError.missingToken.localizedDescription
            return
        }
        self.isChecking = true
        self.lastError = nil
        defer { self.isChecking = false }

        let targets = self.watches.filter { watchIDs?.contains($0.id) ?? true }
        for watch in targets {
            let path = watch.kind == .label
                ? "/labels/\(watch.discogsID)/releases"
                : "/artists/\(watch.discogsID)/releases"
            do {
                let data = try await DiscogsClient.shared.get(
                    path,
                    parameters: ["sort": "year", "sort_order": "desc", "per_page": "60"],
                    token: token
                )
                let isFirstCheck = watch.lastCheckedAt == nil
                var releases = DiscogsWatchParser.releases(from: data).filter(\.isVinyl)
                releases = WatchedReleaseFeed.mark(releases, seen: watch.seenReleaseIDs, isFirstCheck: isFirstCheck)
                releases = releases.map { release in
                    var release = release
                    release.watchID = watch.id
                    release.watchName = watch.name
                    return release
                }
                guard let index = self.watches.firstIndex(where: { $0.id == watch.id }) else { continue }
                self.feed.removeAll { $0.watchID == watch.id }
                self.feed.append(contentsOf: releases)
                self.watches[index].lastCheckedAt = .now
                if isFirstCheck {
                    self.watches[index].seenReleaseIDs = Set(releases.map(\.id))
                }
            } catch {
                self.lastError = error.localizedDescription
                self.logger.error("Vinyl watch check failed for one entry")
            }
        }
        self.feed = WatchedReleaseFeed.sorted(self.feed)
        self.save()
    }

    private func requireToken() throws -> String {
        guard let token = DiscogsTokenStore.shared.token else { throw DiscogsError.missingToken }
        return token
    }

    private func save() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(self.watches)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            self.logger.error("Vinyl watch list could not be saved")
        }
    }
}
