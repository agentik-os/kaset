import Foundation

struct BandcampTTLCache<Value: Sendable>: Sendable {
    let ttl: TimeInterval
    let maxEntries: Int

    private var entries: [String: (value: Value, storedAt: Date, lastUsed: UInt64)] = [:]
    private var tick: UInt64 = 0

    init(ttl: TimeInterval, maxEntries: Int) {
        self.ttl = ttl
        self.maxEntries = maxEntries
    }

    var count: Int {
        self.entries.count
    }

    mutating func value(for key: String, now: Date) -> (value: Value, storedAt: Date)? {
        guard let entry = self.entries[key] else { return nil }
        guard now.timeIntervalSince(entry.storedAt) < self.ttl else {
            self.entries[key] = nil
            return nil
        }
        self.tick += 1
        self.entries[key] = (entry.value, entry.storedAt, self.tick)
        return (entry.value, entry.storedAt)
    }

    func contains(_ key: String, now: Date) -> Bool {
        guard let entry = self.entries[key] else { return false }
        return now.timeIntervalSince(entry.storedAt) < self.ttl
    }

    mutating func set(_ value: Value, for key: String, now: Date) {
        self.tick += 1
        self.entries[key] = (value, now, self.tick)
        while self.entries.count > self.maxEntries {
            guard let oldest = self.entries.min(by: { $0.value.lastUsed < $1.value.lastUsed })?.key else { break }
            self.entries[oldest] = nil
        }
    }

    mutating func removeAll() {
        self.entries = [:]
    }
}

actor BandcampForYouCache {
    static let shared = BandcampForYouCache()

    private let clock: @Sendable () -> Date
    private var albums = BandcampTTLCache<BandcampAlbum>(ttl: 6 * 3600, maxEntries: 60)
    private var bands = BandcampTTLCache<BandcampBand>(ttl: 6 * 3600, maxEntries: 60)
    private var details = BandcampTTLCache<BandcampTralbumDetails>(ttl: 24 * 3600, maxEntries: 400)
    private var discographies = BandcampTTLCache<[BandcampDiscographyEntry]>(ttl: 24 * 3600, maxEntries: 60)
    private var discover = BandcampTTLCache<[BandcampForYouPick]>(ttl: 3600, maxEntries: 30)
    private var libraries = BandcampTTLCache<[BandcampItem]>(ttl: 15 * 60, maxEntries: 12)

    init(clock: @escaping @Sendable () -> Date = { Date() }) {
        self.clock = clock
    }

    func album(_ url: URL) -> BandcampAlbum? {
        self.albums.value(for: BandcampForYouKey.url(url), now: self.clock())?.value
    }

    func hasAlbum(_ url: URL) -> Bool {
        self.albums.contains(BandcampForYouKey.url(url), now: self.clock())
    }

    func store(album: BandcampAlbum, for url: URL) {
        self.albums.set(album, for: BandcampForYouKey.url(url), now: self.clock())
    }

    func band(_ url: URL) -> BandcampBand? {
        self.bands.value(for: BandcampForYouKey.url(url), now: self.clock())?.value
    }

    func store(band: BandcampBand, for url: URL) {
        self.bands.set(band, for: BandcampForYouKey.url(url), now: self.clock())
    }

    func details(_ key: String) -> BandcampTralbumDetails? {
        let now = self.clock()
        guard var entry = self.details.value(for: key, now: now)?.value else { return nil }
        if now.timeIntervalSince(entry.fetchedAt) >= BandcampForYouPick.previewLifetime {
            entry.featured = nil
        }
        return entry
    }

    func hasDetails(_ key: String) -> Bool {
        self.details.contains(key, now: self.clock())
    }

    func store(details value: BandcampTralbumDetails) {
        self.details.set(value, for: value.key, now: self.clock())
    }

    func discography(_ bandID: Int64) -> [BandcampDiscographyEntry]? {
        self.discographies.value(for: String(bandID), now: self.clock())?.value
    }

    func hasDiscography(_ bandID: Int64) -> Bool {
        self.discographies.contains(String(bandID), now: self.clock())
    }

    func store(discography: [BandcampDiscographyEntry], for bandID: Int64) {
        self.discographies.set(discography, for: String(bandID), now: self.clock())
    }

    func discoverPicks(_ key: String) -> [BandcampForYouPick]? {
        self.discover.value(for: key, now: self.clock())?.value
    }

    func hasDiscover(_ key: String) -> Bool {
        self.discover.contains(key, now: self.clock())
    }

    func store(discover picks: [BandcampForYouPick], for key: String) {
        self.discover.set(picks, for: key, now: self.clock())
    }

    func library(_ key: String) -> [BandcampItem]? {
        self.libraries.value(for: key, now: self.clock())?.value
    }

    func store(library items: [BandcampItem], for key: String) {
        self.libraries.set(items, for: key, now: self.clock())
    }

    func invalidateLibraries() {
        self.libraries.removeAll()
    }

    func removeAll() {
        self.albums.removeAll()
        self.bands.removeAll()
        self.details.removeAll()
        self.discographies.removeAll()
        self.discover.removeAll()
        self.libraries.removeAll()
    }
}

struct BandcampForYouSnapshot: Codable, Equatable, Sendable {
    static let schemaVersion = 1
    static let maxPicks = 150
    static let maxRecommendations = 200

    var schemaVersion = Self.schemaVersion
    let fanID: Int64
    let createdAt: Date
    let optionsKey: String
    let seeds: [SeedRecord]
    let pool: [PickRecord]
    var heroIDs: [String]
    let seedTags: [[BandcampForYouTag]]
    var recommendations: [RecommendationRecord]?

    struct RecommendationRecord: Codable, Equatable, Sendable {
        let item: ItemRecord
        let artistID: String?

        init(_ recommendation: BandcampRecommendation) {
            self.item = ItemRecord(recommendation.item)
            self.artistID = recommendation.artistID
        }

        var recommendation: BandcampRecommendation {
            BandcampRecommendation(
                item: self.item.item,
                artistID: self.artistID,
                supportersText: nil,
                comment: nil,
                commentAuthor: nil,
                previewTrack: nil
            )
        }
    }

    struct ItemRecord: Codable, Equatable, Sendable {
        let id: String
        let kind: String
        let title: String
        let artist: String?
        let url: URL
        let artURL: URL?
        let subtitle: String?
        let physicalFormat: String?
        let tralbumKey: String?

        init(_ item: BandcampItem) {
            self.id = item.id
            self.kind = item.kind.rawValue
            self.title = item.title
            self.artist = item.artist
            self.url = item.url
            self.artURL = item.artURL
            self.subtitle = item.subtitle
            self.physicalFormat = item.physicalFormat
            self.tralbumKey = item.tralbumKey
        }

        var item: BandcampItem {
            BandcampItem(
                id: self.id,
                kind: BandcampItemKind(rawValue: self.kind) ?? .album,
                title: self.title,
                artist: self.artist,
                url: self.url,
                artURL: self.artURL,
                subtitle: self.subtitle,
                physicalFormat: self.physicalFormat,
                tralbumKey: self.tralbumKey
            )
        }
    }

    struct TrackRecord: Codable, Equatable, Sendable {
        let id: String
        let title: String
        let artist: String
        let duration: TimeInterval
        let streamURL: URL?
        let albumTitle: String?
        let albumURL: URL?
        let artURL: URL?

        init(_ track: BandcampTrack) {
            self.id = track.id
            self.title = track.title
            self.artist = track.artist
            self.duration = track.duration
            self.streamURL = track.streamURL
            self.albumTitle = track.albumTitle
            self.albumURL = track.albumURL
            self.artURL = track.artURL
        }

        var track: BandcampTrack {
            BandcampTrack(
                id: self.id,
                title: self.title,
                artist: self.artist,
                trackNumber: nil,
                duration: self.duration,
                streamURL: self.streamURL,
                albumTitle: self.albumTitle,
                albumURL: self.albumURL,
                artURL: self.artURL
            )
        }
    }

    struct SeedRecord: Codable, Equatable, Sendable {
        let item: ItemRecord
        let origin: BandcampForYouSeedOrigin
        let followedName: String?

        init(_ seed: BandcampForYouSeed) {
            self.item = ItemRecord(seed.item)
            self.origin = seed.origin
            self.followedName = seed.followedName
        }

        var seed: BandcampForYouSeed {
            BandcampForYouSeed(item: self.item.item, origin: self.origin, followedName: self.followedName)
        }
    }

    struct PickRecord: Codable, Equatable, Sendable {
        let id: String
        let item: ItemRecord
        let artistID: String?
        let preview: TrackRecord?
        let supportersCount: Int?
        let seedKeys: [String]
        let reasons: [BandcampForYouReason]
        let source: BandcampForYouSourceKind
        let score: Double
        let previewFetchedAt: Date
        let occurrences: Int
        let averagePosition: Double
        let hop: Int
        let releaseDate: Date?
        let isPreorder: Bool
        let isVinyl: Bool
        let label: String?
        let tags: [BandcampForYouTag]
        let hasDetails: Bool
        let resolvedURL: URL?
        let sellerName: String?

        init(_ pick: BandcampForYouPick) {
            self.id = pick.id
            self.item = ItemRecord(pick.item)
            self.artistID = pick.artistID
            self.preview = pick.preview.map(TrackRecord.init)
            self.supportersCount = pick.supportersCount
            self.seedKeys = pick.seedKeys
            self.reasons = pick.reasons
            self.source = pick.source
            self.score = pick.score
            self.previewFetchedAt = pick.previewFetchedAt
            self.occurrences = pick.occurrences
            self.averagePosition = pick.averagePosition
            self.hop = pick.hop
            self.releaseDate = pick.releaseDate
            self.isPreorder = pick.isPreorder
            self.isVinyl = pick.isVinyl
            self.label = pick.label
            self.tags = pick.tags
            self.hasDetails = pick.hasDetails
            self.resolvedURL = pick.resolvedURL
            self.sellerName = pick.sellerName
        }

        var pick: BandcampForYouPick {
            var pick = BandcampForYouPick(
                id: self.id,
                item: self.item.item,
                artistID: self.artistID,
                preview: self.preview?.track,
                supportersCount: self.supportersCount,
                seedKeys: self.seedKeys,
                reasons: self.reasons,
                source: self.source,
                score: self.score,
                previewFetchedAt: self.previewFetchedAt
            )
            pick.occurrences = self.occurrences
            pick.averagePosition = self.averagePosition
            pick.hop = self.hop
            pick.releaseDate = self.releaseDate
            pick.isPreorder = self.isPreorder
            pick.isVinyl = self.isVinyl
            pick.label = self.label
            pick.tags = self.tags
            pick.hasDetails = self.hasDetails
            pick.resolvedURL = self.resolvedURL
            pick.sellerName = self.sellerName
            return pick
        }
    }

    init(
        fanID: Int64,
        createdAt: Date,
        optionsKey: String,
        seeds: [BandcampForYouSeed],
        pool: [BandcampForYouPick],
        heroIDs: [String],
        seedTags: [[BandcampForYouTag]] = [],
        recommendations: [BandcampRecommendation] = []
    ) {
        self.fanID = fanID
        self.createdAt = createdAt
        self.optionsKey = optionsKey
        self.seeds = seeds.map(SeedRecord.init)
        self.pool = pool.prefix(Self.maxPicks).map(PickRecord.init)
        self.heroIDs = heroIDs
        self.seedTags = seedTags
        self.recommendations = recommendations.isEmpty
            ? nil
            : recommendations.prefix(Self.maxRecommendations).map(RecommendationRecord.init)
    }
}

struct BandcampForYouSnapshotStore: Sendable {
    let directory: URL?

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            self.directory = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first?
                .appendingPathComponent("Kaset/Bandcamp", isDirectory: true)
        }
    }

    func fileURL(fanID: Int64) -> URL? {
        self.directory?.appendingPathComponent("for-you-\(fanID).json")
    }

    func load(fanID: Int64) -> BandcampForYouSnapshot? {
        guard let url = self.fileURL(fanID: fanID),
              let data = try? Data(contentsOf: url)
        else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let snapshot = try? decoder.decode(BandcampForYouSnapshot.self, from: data),
              snapshot.schemaVersion == BandcampForYouSnapshot.schemaVersion,
              snapshot.fanID == fanID
        else { return nil }
        return snapshot
    }

    func save(_ snapshot: BandcampForYouSnapshot) throws {
        guard let directory, let url = self.fileURL(fanID: snapshot.fanID) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        try encoder.encode(snapshot).write(to: url, options: .atomic)
    }

    func remove(fanID: Int64) {
        guard let url = self.fileURL(fanID: fanID) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func removeAll() {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        for file in files where file.lastPathComponent.hasPrefix("for-you-") && file.pathExtension == "json" {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
