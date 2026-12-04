import Foundation

struct SceneFetchMark: Codable, Hashable, Sendable {
    var fetchedAt: Date
    var upcoming: [String]
    var past: [String]
}

struct SceneTimedValue<Value: Codable & Hashable & Sendable>: Codable, Hashable, Sendable {
    var value: Value
    var fetchedAt: Date
}

struct SceneStoreSnapshot: Codable, Sendable {
    static let currentVersion = 1

    var version = SceneStoreSnapshot.currentVersion
    var artists: [String: SceneArtist] = [:]
    var events: [String: SceneEvent] = [:]
    var marks: [String: [String: SceneFetchMark]] = [:]
    var seeds: [SceneSeed] = []
    var seedsUpdatedAt: Date?
    var pinned: [String: [String: String]] = [:]
    var rejected: [String: [String]] = [:]
    var listings: [String: SceneFetchMark] = [:]
    var discogsArtists: [Int: SceneTimedValue<DiscogsSceneArtist>] = [:]
    var discogsArtistReleases: [Int: SceneTimedValue<[DiscogsSceneRelease]>] = [:]
    var discogsLabels: [Int: SceneTimedValue<DiscogsSceneLabel>] = [:]
    var discogsLabelReleases: [Int: SceneTimedValue<[DiscogsSceneRelease]>] = [:]
    var discogsArtistSearch: [String: SceneTimedValue<[DiscogsSceneSearchHit]>] = [:]
    var discogsLabelLinks: [String: Int] = [:]
    var recentArtists: [SceneArtistRef] = []
    var recentLabels: [SceneLabelRef] = []
}

enum SceneTTL {
    static let upcomingList: TimeInterval = 12 * 3600
    static let upcomingDetail: TimeInterval = 24 * 3600
    static let past: TimeInterval = 30 * 24 * 3600
    static let musicBrainz: TimeInterval = 7 * 24 * 3600
    static let discogs: TimeInterval = 30 * 24 * 3600
    static let bandcampShows: TimeInterval = 24 * 3600
    static let cityListings: TimeInterval = 6 * 3600
    static let seeds: TimeInterval = 12 * 3600
}

actor SceneStore {
    static let shared = SceneStore()

    static let maxEvents = 5000
    static let maxRecent = 24

    static var defaultFileURL: URL {
        JSONFileStore<SceneStoreSnapshot>.kasetSupportDirectory
            .appendingPathComponent("Scenes", isDirectory: true)
            .appendingPathComponent("scenes.json")
    }

    private let file: JSONFileStore<SceneStoreSnapshot>?
    private let saveDelay: Duration
    private let now: @Sendable () -> Date
    private var snapshot = SceneStoreSnapshot()
    private var isLoaded = false
    private var saveTask: Task<Void, Never>?
    private(set) var saveCount = 0

    init(
        fileURL: URL? = SceneStore.defaultFileURL,
        saveDelay: Duration = .seconds(3),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.file = fileURL.map { JSONFileStore(url: $0, keepsUnreadableCopy: false) }
        self.saveDelay = saveDelay
        self.now = now
    }

    func isFresh(_ date: Date?, ttl: TimeInterval) -> Bool {
        guard let date else { return false }
        return self.now().timeIntervalSince(date) < ttl
    }

    func artist(_ key: String) -> SceneArtist? {
        self.loadIfNeeded()
        return self.snapshot.artists[key]
    }

    func upsert(_ artist: SceneArtist) {
        self.loadIfNeeded()
        var artist = artist
        if let pins = self.snapshot.pinned[artist.id] {
            if let mbid = pins[SceneSource.musicBrainz.rawValue] {
                artist.mbid = mbid
            }
            if let slug = pins[SceneSource.residentAdvisor.rawValue] {
                artist.raSlug = slug
            }
            if let discogs = pins[SceneSource.discogs.rawValue].flatMap(Int.init) {
                artist.discogsID = discogs
            }
            artist.confidence = .pinned
        }
        self.snapshot.artists[artist.id] = artist
        self.scheduleSave()
    }

    func pin(_ artistKey: String, source: SceneSource, externalID: String) {
        self.loadIfNeeded()
        self.snapshot.pinned[artistKey, default: [:]][source.rawValue] = externalID
        self.snapshot.rejected[artistKey]?.removeAll { $0 == "\(source.rawValue):\(externalID)" }
        if var artist = self.snapshot.artists[artistKey] {
            artist.candidates.removeAll { $0.source == source }
            self.snapshot.artists[artistKey] = artist
            self.upsert(artist)
        }
        self.scheduleSave()
    }

    func reject(_ artistKey: String, source: SceneSource, externalID: String) {
        self.loadIfNeeded()
        let token = "\(source.rawValue):\(externalID)"
        if !(self.snapshot.rejected[artistKey] ?? []).contains(token) {
            self.snapshot.rejected[artistKey, default: []].append(token)
        }
        if var artist = self.snapshot.artists[artistKey] {
            artist.candidates.removeAll { $0.source == source && $0.externalID == externalID }
            self.snapshot.artists[artistKey] = artist
        }
        self.scheduleSave()
    }

    func isRejected(_ artistKey: String, source: SceneSource, externalID: String) -> Bool {
        self.loadIfNeeded()
        return (self.snapshot.rejected[artistKey] ?? []).contains("\(source.rawValue):\(externalID)")
    }

    func rejectedTokens(_ artistKey: String) -> Set<String> {
        self.loadIfNeeded()
        return Set(self.snapshot.rejected[artistKey] ?? [])
    }

    func pinnedID(_ artistKey: String, source: SceneSource) -> String? {
        self.loadIfNeeded()
        return self.snapshot.pinned[artistKey]?[source.rawValue]
    }

    func event(_ id: String) -> SceneEvent? {
        self.loadIfNeeded()
        return self.snapshot.events[id]
    }

    func events(_ ids: [String]) -> [SceneEvent] {
        self.loadIfNeeded()
        return ids.compactMap { self.snapshot.events[$0] }
    }

    func allEvents() -> [SceneEvent] {
        self.loadIfNeeded()
        return Array(self.snapshot.events.values)
    }

    func events(featuring artistKey: String) -> [SceneEvent] {
        self.loadIfNeeded()
        return self.snapshot.events.values.filter { $0.lineupKeys.contains(artistKey) }
    }

    func upsert(_ events: [SceneEvent]) {
        self.loadIfNeeded()
        for event in events {
            if let existing = self.snapshot.events[event.id] {
                self.snapshot.events[event.id] = SceneEventMerger.merge(existing, event)
            } else {
                self.snapshot.events[event.id] = event
            }
        }
        self.evictIfNeeded()
        self.scheduleSave()
    }

    func mark(_ artistKey: String, source: SceneSource, upcoming: [String]? = nil, past: [String]? = nil) {
        self.loadIfNeeded()
        var mark = self.snapshot.marks[artistKey]?[source.rawValue] ?? SceneFetchMark(fetchedAt: self.now(), upcoming: [], past: [])
        mark.fetchedAt = self.now()
        if let upcoming {
            mark.upcoming = upcoming
        }
        if let past {
            mark.past = past
        }
        self.snapshot.marks[artistKey, default: [:]][source.rawValue] = mark
        self.scheduleSave()
    }

    func fetchMark(_ artistKey: String, source: SceneSource) -> SceneFetchMark? {
        self.loadIfNeeded()
        return self.snapshot.marks[artistKey]?[source.rawValue]
    }

    func listingMark(_ key: String) -> SceneFetchMark? {
        self.loadIfNeeded()
        return self.snapshot.listings[key]
    }

    func setListing(_ key: String, ids: [String]) {
        self.loadIfNeeded()
        self.snapshot.listings[key] = SceneFetchMark(fetchedAt: self.now(), upcoming: ids, past: [])
        self.scheduleSave()
    }

    func seeds() -> (seeds: [SceneSeed], updatedAt: Date?) {
        self.loadIfNeeded()
        return (self.snapshot.seeds, self.snapshot.seedsUpdatedAt)
    }

    func setSeeds(_ seeds: [SceneSeed]) {
        self.loadIfNeeded()
        self.snapshot.seeds = seeds
        self.snapshot.seedsUpdatedAt = self.now()
        self.scheduleSave()
    }

    func discogsArtist(_ id: Int) -> DiscogsSceneArtist? {
        self.loadIfNeeded()
        return self.fresh(self.snapshot.discogsArtists[id], ttl: SceneTTL.discogs)
    }

    func setDiscogsArtist(_ artist: DiscogsSceneArtist) {
        self.loadIfNeeded()
        self.snapshot.discogsArtists[artist.id] = SceneTimedValue(value: artist, fetchedAt: self.now())
        self.scheduleSave()
    }

    func discogsArtistReleases(_ id: Int) -> [DiscogsSceneRelease]? {
        self.loadIfNeeded()
        return self.fresh(self.snapshot.discogsArtistReleases[id], ttl: SceneTTL.discogs)
    }

    func setDiscogsArtistReleases(_ id: Int, _ releases: [DiscogsSceneRelease]) {
        self.loadIfNeeded()
        self.snapshot.discogsArtistReleases[id] = SceneTimedValue(value: releases, fetchedAt: self.now())
        self.scheduleSave()
    }

    func discogsLabel(_ id: Int) -> DiscogsSceneLabel? {
        self.loadIfNeeded()
        return self.fresh(self.snapshot.discogsLabels[id], ttl: SceneTTL.discogs)
    }

    func setDiscogsLabel(_ label: DiscogsSceneLabel) {
        self.loadIfNeeded()
        self.snapshot.discogsLabels[label.id] = SceneTimedValue(value: label, fetchedAt: self.now())
        self.scheduleSave()
    }

    func discogsLabelReleases(_ id: Int) -> [DiscogsSceneRelease]? {
        self.loadIfNeeded()
        return self.fresh(self.snapshot.discogsLabelReleases[id], ttl: SceneTTL.discogs)
    }

    func setDiscogsLabelReleases(_ id: Int, _ releases: [DiscogsSceneRelease]) {
        self.loadIfNeeded()
        self.snapshot.discogsLabelReleases[id] = SceneTimedValue(value: releases, fetchedAt: self.now())
        self.scheduleSave()
    }

    func discogsReleaseSearch(_ artistKey: String) -> [DiscogsSceneSearchHit]? {
        self.loadIfNeeded()
        return self.fresh(self.snapshot.discogsArtistSearch[artistKey], ttl: SceneTTL.discogs)
    }

    func setDiscogsReleaseSearch(_ artistKey: String, _ hits: [DiscogsSceneSearchHit]) {
        self.loadIfNeeded()
        self.snapshot.discogsArtistSearch[artistKey] = SceneTimedValue(value: hits, fetchedAt: self.now())
        self.scheduleSave()
    }

    func discogsLabelLink(_ key: String) -> Int? {
        self.loadIfNeeded()
        return self.snapshot.discogsLabelLinks[key]
    }

    func setDiscogsLabelLink(_ key: String, id: Int) {
        self.loadIfNeeded()
        self.snapshot.discogsLabelLinks[key] = id
        self.scheduleSave()
    }

    func knownLabelReleases() -> [Int: [DiscogsSceneRelease]] {
        self.loadIfNeeded()
        return self.snapshot.discogsLabelReleases.mapValues(\.value)
    }

    func knownArtistReleases() -> [Int: [DiscogsSceneRelease]] {
        self.loadIfNeeded()
        return self.snapshot.discogsArtistReleases.mapValues(\.value)
    }

    func noteRecent(_ ref: SceneArtistRef) {
        self.loadIfNeeded()
        self.snapshot.recentArtists.removeAll { $0.key == ref.key }
        self.snapshot.recentArtists.insert(ref, at: 0)
        self.snapshot.recentArtists = Array(self.snapshot.recentArtists.prefix(Self.maxRecent))
        self.scheduleSave()
    }

    func noteRecent(_ label: SceneLabelRef) {
        self.loadIfNeeded()
        self.snapshot.recentLabels.removeAll { $0.key == label.key }
        self.snapshot.recentLabels.insert(label, at: 0)
        self.snapshot.recentLabels = Array(self.snapshot.recentLabels.prefix(Self.maxRecent))
        self.scheduleSave()
    }

    func recent() -> (artists: [SceneArtistRef], labels: [SceneLabelRef]) {
        self.loadIfNeeded()
        return (self.snapshot.recentArtists, self.snapshot.recentLabels)
    }

    func clear(keepingPins: Bool) {
        self.loadIfNeeded()
        let pinned = self.snapshot.pinned
        let rejected = self.snapshot.rejected
        self.snapshot = SceneStoreSnapshot()
        if keepingPins {
            self.snapshot.pinned = pinned
            self.snapshot.rejected = rejected
        }
        self.scheduleSave()
    }

    var eventCount: Int {
        self.loadIfNeeded()
        return self.snapshot.events.count
    }

    func flush() {
        self.saveTask?.cancel()
        self.saveTask = nil
        self.writeNow()
    }

    private func fresh<Value>(_ value: SceneTimedValue<Value>?, ttl: TimeInterval) -> Value? {
        guard let value, self.isFresh(value.fetchedAt, ttl: ttl) else { return nil }
        return value.value
    }

    private func evictIfNeeded() {
        let overflow = self.snapshot.events.count - Self.maxEvents
        guard overflow > 0 else { return }
        let today = SceneDay(date: self.now(), calendar: .current)
        let ordered = self.snapshot.events.values.sorted { lhs, rhs in
            let lhsUpcoming = lhs.isUpcoming(today: today)
            let rhsUpcoming = rhs.isUpcoming(today: today)
            if lhsUpcoming != rhsUpcoming {
                return !lhsUpcoming
            }
            return lhs.fetchedAt < rhs.fetchedAt
        }
        for event in ordered.prefix(overflow) {
            self.snapshot.events[event.id] = nil
        }
    }

    private func loadIfNeeded() {
        guard !self.isLoaded else { return }
        self.isLoaded = true
        guard let loaded = self.file?.load(), loaded.version == SceneStoreSnapshot.currentVersion else { return }
        self.snapshot = loaded
    }

    private func scheduleSave() {
        guard self.file != nil, self.saveTask == nil else { return }
        let delay = self.saveDelay
        self.saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.finishScheduledSave()
        }
    }

    private func finishScheduledSave() {
        self.saveTask = nil
        self.writeNow()
    }

    private func writeNow() {
        guard let file else { return }
        do {
            try file.save(self.snapshot)
            self.saveCount += 1
        } catch {
            DiagnosticsLogger.api.error("Could not save the scene cache: \(error.localizedDescription)")
        }
    }
}

enum SceneEventMerger {
    static func merge(_ existing: SceneEvent, _ incoming: SceneEvent) -> SceneEvent {
        var merged = existing
        if incoming.hasFullLineup, !existing.hasFullLineup {
            merged.lineup = incoming.lineup
        } else {
            merged.lineup = Self.mergeLineups(existing.lineup, incoming.lineup)
        }
        merged.hasFullLineup = existing.hasFullLineup || incoming.hasFullLineup
        merged.artistCount = [existing.artistCount, incoming.artistCount].compactMap(\.self).max()
        merged.isFestival = existing.isFestival || incoming.isFestival
        merged.day = existing.day ?? incoming.day
        merged.endDay = existing.endDay ?? incoming.endDay
        if existing.datePrecision == .inferredYear, incoming.datePrecision != .inferredYear, incoming.day != nil {
            merged.day = incoming.day
            merged.datePrecision = incoming.datePrecision
        }
        merged.startTime = existing.startTime ?? incoming.startTime
        merged.endTime = existing.endTime ?? incoming.endTime
        merged.venue = Self.mergeVenue(existing.venue, incoming.venue)
        merged.promoters = Self.unique(existing.promoters + incoming.promoters, by: \.id)
        merged.parentID = existing.parentID ?? incoming.parentID
        merged.parentTitle = existing.parentTitle ?? incoming.parentTitle
        merged.childIDs = Self.unique(existing.childIDs + incoming.childIDs, by: \.self)
        merged.stageName = existing.stageName ?? incoming.stageName
        merged.infoURL = existing.infoURL ?? incoming.infoURL
        merged.officialURL = existing.officialURL ?? incoming.officialURL
        merged.flyerURL = existing.flyerURL ?? incoming.flyerURL
        var sources = existing.sources.filter { record in record.source != incoming.sources.first?.source }
        sources += incoming.sources
        merged.sources = Self.unique(sources, by: \.source)
        return merged
    }

    static func mergeLineups(_ lhs: [SceneSlot], _ rhs: [SceneSlot]) -> [SceneSlot] {
        var result = lhs
        var known = Dictionary(lhs.enumerated().map { (SceneIdentity.key(for: $1.displayName), $0) }, uniquingKeysWith: { first, _ in first })
        for slot in rhs {
            let key = SceneIdentity.key(for: slot.displayName)
            if let index = known[key] {
                if let incoming = slot.artist {
                    result[index].artist = result[index].artist.map { $0.merged(with: incoming) } ?? incoming
                    result[index].unlinkedName = nil
                }
                result[index].start = result[index].start ?? slot.start
                result[index].end = result[index].end ?? slot.end
                result[index].stage = result[index].stage ?? slot.stage
            } else {
                var appended = slot
                appended.order = result.count
                known[key] = result.count
                result.append(appended)
            }
        }
        return result
    }

    static func mergeVenue(_ lhs: SceneVenue?, _ rhs: SceneVenue?) -> SceneVenue? {
        guard var venue = lhs else { return rhs }
        guard let other = rhs else { return venue }
        venue.city = venue.city ?? other.city
        venue.countryCode = venue.countryCode ?? other.countryCode
        venue.latitude = venue.latitude ?? other.latitude
        venue.longitude = venue.longitude ?? other.longitude
        venue.raID = venue.raID ?? other.raID
        venue.mbid = venue.mbid ?? other.mbid
        return venue
    }

    static func isSameEvent(_ lhs: SceneEvent, _ rhs: SceneEvent, calendar: Calendar = SceneEventMerger.calendar) -> Bool {
        guard let leftDay = lhs.day, let rightDay = rhs.day,
              let delta = leftDay.days(from: rightDay, calendar: calendar), abs(delta) <= 1,
              let leftVenue = lhs.venue, let rightVenue = rhs.venue
        else { return false }
        if let distance = SceneGeo.distanceKm(leftVenue, rightVenue) {
            return distance < 0.3
        }
        let sameVenue = SceneIdentity.sameName(leftVenue.name, rightVenue.name)
        let leftCity = leftVenue.city.map(SceneIdentity.normalize) ?? ""
        let rightCity = rightVenue.city.map(SceneIdentity.normalize) ?? ""
        return sameVenue && (leftCity.isEmpty || rightCity.isEmpty || leftCity == rightCity)
    }

    static func dedupe(_ events: [SceneEvent]) -> [SceneEvent] {
        let ordered = events.sorted { lhs, rhs in
            let left = Self.sourceRank(lhs)
            let right = Self.sourceRank(rhs)
            return left != right ? left < right : lhs.id < rhs.id
        }
        var result: [SceneEvent] = []
        for event in ordered {
            if let index = result.firstIndex(where: { Self.isSameEvent($0, event) }) {
                result[index] = Self.merge(result[index], event)
            } else {
                result.append(event)
            }
        }
        return result
    }

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    private static func sourceRank(_ event: SceneEvent) -> Int {
        switch event.primarySource {
        case .residentAdvisor: 0
        case .musicBrainz: 1
        case .bandcamp: 2
        case .discogs, nil: 3
        }
    }

    private static func unique<Element, Key: Hashable>(_ values: [Element], by key: (Element) -> Key) -> [Element] {
        var seen = Set<Key>()
        return values.filter { seen.insert(key($0)).inserted }
    }
}

enum SceneGeo {
    static func distanceKm(_ lhs: SceneVenue, _ rhs: SceneVenue) -> Double? {
        guard let lat1 = lhs.latitude, let lon1 = lhs.longitude, let lat2 = rhs.latitude, let lon2 = rhs.longitude else { return nil }
        return self.distanceKm(lat1: lat1, lon1: lon1, lat2: lat2, lon2: lon2)
    }

    static func distanceKm(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let radius = 6371.0
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return radius * 2 * atan2(sqrt(a), sqrt(1 - a))
    }
}
