import Foundation

actor BandcampCatalogCache {
    struct Snapshot: Codable, Sendable {
        static let currentVersion = 1

        var version = Snapshot.currentVersion
        var bands: [BandcampBandDetails] = []
        var releases: [BandcampReleaseDetails] = []
    }

    static let shared = BandcampCatalogCache()

    static let releaseTTL: TimeInterval = 7 * 24 * 3600
    static let bandTTL: TimeInterval = 7 * 24 * 3600
    static let maxBands = 2000
    static let maxReleases = 10000

    static var defaultFileURL: URL {
        JSONFileStore<Snapshot>.kasetSupportDirectory
            .appendingPathComponent("Bandcamp", isDirectory: true)
            .appendingPathComponent("catalog-cache.json")
    }

    private let store: JSONFileStore<Snapshot>?
    private let saveDelay: Duration
    private let now: @Sendable () -> Date
    private var bands: [Int64: BandcampBandDetails] = [:]
    private var releases: [String: BandcampReleaseDetails] = [:]
    private var isLoaded = false
    private var saveTask: Task<Void, Never>?
    private(set) var saveCount = 0

    init(
        fileURL: URL? = BandcampCatalogCache.defaultFileURL,
        saveDelay: Duration = .seconds(10),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = fileURL.map { JSONFileStore(url: $0, keepsUnreadableCopy: false) }
        self.saveDelay = saveDelay
        self.now = now
    }

    func band(_ bandID: Int64, maxAge: TimeInterval = .infinity) -> BandcampBandDetails? {
        self.loadIfNeeded()
        guard let band = self.bands[bandID], self.isFresh(band.fetchedAt, maxAge: maxAge) else { return nil }
        return band
    }

    func bands(_ ids: [Int64]) -> [Int64: BandcampBandDetails] {
        self.loadIfNeeded()
        var found: [Int64: BandcampBandDetails] = [:]
        for id in ids {
            if let band = self.bands[id] {
                found[id] = band
            }
        }
        return found
    }

    func release(_ key: String, maxAge: TimeInterval = .infinity) -> BandcampReleaseDetails? {
        self.loadIfNeeded()
        guard let release = self.releases[key], self.isFresh(release.fetchedAt, maxAge: maxAge) else { return nil }
        return release
    }

    func releases(_ keys: [String]) -> [String: BandcampReleaseDetails] {
        self.loadIfNeeded()
        var found: [String: BandcampReleaseDetails] = [:]
        for key in keys {
            if let release = self.releases[key] {
                found[key] = release
            }
        }
        return found
    }

    func store(_ band: BandcampBandDetails) {
        self.loadIfNeeded()
        self.bands[band.bandID] = band
        self.scheduleSave()
    }

    func store(_ release: BandcampReleaseDetails) {
        self.loadIfNeeded()
        self.releases[release.key] = release
        self.scheduleSave()
    }

    func flush() {
        self.saveTask?.cancel()
        self.saveTask = nil
        self.save()
    }

    private func isFresh(_ date: Date, maxAge: TimeInterval) -> Bool {
        maxAge == .infinity || self.now().timeIntervalSince(date) <= maxAge
    }

    private func loadIfNeeded() {
        guard !self.isLoaded else { return }
        self.isLoaded = true
        guard let store, let snapshot = store.load() else { return }
        guard snapshot.version == Snapshot.currentVersion else {
            store.remove()
            return
        }
        for band in snapshot.bands where self.bands[band.bandID] == nil {
            self.bands[band.bandID] = band
        }
        for release in snapshot.releases where self.releases[release.key] == nil {
            self.releases[release.key] = release
        }
    }

    private func scheduleSave() {
        guard self.store != nil, self.saveTask == nil else { return }
        let delay = self.saveDelay
        self.saveTask = Task {
            try? await Task.sleep(for: delay)
            self.saveTask = nil
            self.save()
        }
    }

    private func save() {
        guard let store else { return }
        let bands = self.bands.values.sorted { $0.fetchedAt > $1.fetchedAt }.prefix(Self.maxBands)
        let releases = self.releases.values.sorted { $0.fetchedAt > $1.fetchedAt }.prefix(Self.maxReleases)
        if bands.count < self.bands.count {
            self.bands = Dictionary(uniqueKeysWithValues: bands.map { ($0.bandID, $0) })
        }
        if releases.count < self.releases.count {
            self.releases = Dictionary(uniqueKeysWithValues: releases.map { ($0.key, $0) })
        }
        do {
            try store.save(Snapshot(bands: Array(bands), releases: Array(releases)))
            self.saveCount += 1
        } catch {
            DiagnosticsLogger.api.error("Bandcamp: could not save the catalog cache: \(error.localizedDescription)")
        }
    }
}

struct BandcampCatalog: Sendable {
    static let shared = BandcampCatalog(client: .shared, cache: .shared)

    let client: BandcampClient
    let cache: BandcampCatalogCache

    func band(_ bandID: Int64, maxAge: TimeInterval) async throws -> BandcampBandDetails {
        if let cached = await self.cache.band(bandID, maxAge: maxAge) {
            return cached
        }
        let band = try await self.client.bandDetails(bandID: bandID)
        await self.cache.store(band)
        return band
    }

    func release(
        _ entry: BandcampDiscographyEntry,
        merchFormats: Set<BandcampPhysicalFormat> = [],
        maxAge: TimeInterval = BandcampCatalogCache.releaseTTL
    ) async throws -> BandcampReleaseDetails {
        if let cached = await self.cache.release(entry.key, maxAge: maxAge) {
            return cached
        }
        return try await self.releaseWithTracks(entry, merchFormats: merchFormats).details
    }

    func releaseWithTracks(
        _ entry: BandcampDiscographyEntry,
        merchFormats: Set<BandcampPhysicalFormat> = []
    ) async throws -> (details: BandcampReleaseDetails, tracks: [BandcampTrack]) {
        let result = try await self.client.releaseDetails(
            bandID: entry.bandID,
            tralbumType: entry.tralbumType,
            tralbumID: entry.itemID,
            merchFormats: merchFormats
        )
        await self.cache.store(result.details)
        return result
    }
}

extension BandcampCatalogCache.Snapshot {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 0
        self.bands = (try? container.decodeIfPresent([BandcampBandDetails].self, forKey: .bands)) ?? []
        self.releases = (try? container.decodeIfPresent([BandcampReleaseDetails].self, forKey: .releases)) ?? []
    }
}
