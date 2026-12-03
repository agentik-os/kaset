import Foundation

enum SceneSource: String, Codable, CaseIterable, Hashable, Sendable {
    case musicBrainz
    case bandcamp
    case discogs
    case residentAdvisor

    var displayName: String {
        switch self {
        case .musicBrainz: "MusicBrainz"
        case .bandcamp: "Bandcamp"
        case .discogs: "Discogs"
        case .residentAdvisor: String(localized: "Resident Advisor")
        }
    }

    var shortName: String {
        switch self {
        case .musicBrainz: "MB"
        case .bandcamp: "BC"
        case .discogs: "DG"
        case .residentAdvisor: "RA"
        }
    }
}

enum SceneDatePrecision: String, Codable, Hashable, Sendable {
    case exact
    case localDay
    case localTimeOnly
    case inferredYear
    case year
}

struct SceneDay: Codable, Hashable, Comparable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init?(isoPrefix text: String) {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1 ... 12).contains(parts[1]), (1 ... 31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    init(date: Date, calendar: Calendar) {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: components.year ?? 1970, month: components.month ?? 1, day: components.day ?? 1)
    }

    var isoString: String {
        String(format: "%04d-%02d-%02d", self.year, self.month, self.day)
    }

    var monthKey: String {
        String(format: "%04d-%02d", self.year, self.month)
    }

    func date(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: self.year, month: self.month, day: self.day, hour: 12))
    }

    func days(from other: SceneDay, calendar: Calendar) -> Int? {
        guard let lhs = self.date(in: calendar), let rhs = other.date(in: calendar) else { return nil }
        return calendar.dateComponents([.day], from: rhs, to: lhs).day
    }

    static func < (lhs: SceneDay, rhs: SceneDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

struct SceneSourceRecord: Codable, Hashable, Sendable {
    let source: SceneSource
    let url: URL?
    let fetchedAt: Date
}

struct SceneArtistRef: Codable, Hashable, Sendable, Identifiable {
    var name: String
    var mbid: String?
    var raID: String?
    var raSlug: String?
    var discogsID: Int?
    var bandcampURL: URL?

    init(
        name: String,
        mbid: String? = nil,
        raID: String? = nil,
        raSlug: String? = nil,
        discogsID: Int? = nil,
        bandcampURL: URL? = nil
    ) {
        self.name = name
        self.mbid = mbid
        self.raID = raID
        self.raSlug = raSlug
        self.discogsID = discogsID
        self.bandcampURL = bandcampURL
    }

    var key: String {
        SceneIdentity.key(for: self.name)
    }

    var id: String {
        self.key
    }

    func merged(with other: SceneArtistRef) -> SceneArtistRef {
        SceneArtistRef(
            name: self.name,
            mbid: self.mbid ?? other.mbid,
            raID: self.raID ?? other.raID,
            raSlug: self.raSlug ?? other.raSlug,
            discogsID: self.discogsID ?? other.discogsID,
            bandcampURL: self.bandcampURL ?? other.bandcampURL
        )
    }
}

enum SceneConfidence: String, Codable, Hashable, Sendable {
    case pinned
    case linked
    case corroborated
    case nameOnly
}

enum SceneAliasKind: String, Codable, Hashable, Sendable {
    case alias
    case group
    case member
    case realName
}

struct SceneAlias: Codable, Hashable, Sendable, Identifiable {
    let name: String
    let kind: SceneAliasKind
    let source: SceneSource

    var id: String {
        "\(self.kind.rawValue):\(SceneIdentity.key(for: self.name))"
    }
}

struct SceneArtistCandidate: Codable, Hashable, Sendable, Identifiable {
    let source: SceneSource
    let externalID: String
    let name: String
    let detail: String?
    let url: URL?

    var id: String {
        "\(self.source.rawValue):\(self.externalID)"
    }
}

struct SceneArtist: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    var mbid: String?
    var raID: String?
    var raSlug: String?
    var discogsID: Int?
    var bandcampURL: URL?
    var imageURL: URL?
    var countryCode: String?
    var aliases: [SceneAlias] = []
    var labels: [SceneLabelRef] = []
    var related: [SceneArtistRef] = []
    var links: [SceneLink] = []
    var candidates: [SceneArtistCandidate] = []
    var confidence: SceneConfidence = .nameOnly
    var resolvedAt: Date

    init(ref: SceneArtistRef, resolvedAt: Date) {
        self.id = ref.key
        self.name = ref.name
        self.mbid = ref.mbid
        self.raID = ref.raID
        self.raSlug = ref.raSlug
        self.discogsID = ref.discogsID
        self.bandcampURL = ref.bandcampURL
        self.resolvedAt = resolvedAt
    }

    var ref: SceneArtistRef {
        SceneArtistRef(
            name: self.name,
            mbid: self.mbid,
            raID: self.raID,
            raSlug: self.raSlug,
            discogsID: self.discogsID,
            bandcampURL: self.bandcampURL
        )
    }
}

struct SceneLink: Codable, Hashable, Sendable, Identifiable {
    let title: String
    let url: URL

    var id: String {
        self.url.absoluteString
    }
}

struct SceneVenue: Codable, Hashable, Sendable {
    var name: String
    var city: String?
    var countryCode: String?
    var latitude: Double?
    var longitude: Double?
    var raID: String?
    var mbid: String?

    init(
        name: String,
        city: String? = nil,
        countryCode: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        raID: String? = nil,
        mbid: String? = nil
    ) {
        self.name = name
        self.city = city
        self.countryCode = countryCode
        self.latitude = latitude
        self.longitude = longitude
        self.raID = raID
        self.mbid = mbid
    }

    var key: String {
        if let raID {
            return "ra:\(raID)"
        }
        if let mbid {
            return "mb:\(mbid)"
        }
        return "name:\(SceneIdentity.normalize(self.name))|\(SceneIdentity.normalize(self.city ?? ""))"
    }

    var hasCoordinates: Bool {
        self.latitude != nil && self.longitude != nil
    }

    var placeLine: String {
        [self.name, self.city].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct ScenePromoter: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let name: String
    let isFestival: Bool
    let source: SceneSource
    let url: URL?
}

struct SceneLabelRef: Codable, Hashable, Sendable, Identifiable {
    var name: String
    var discogsID: Int?
    var raID: String?
    var bandcampURL: URL?

    init(name: String, discogsID: Int? = nil, raID: String? = nil, bandcampURL: URL? = nil) {
        self.name = name
        self.discogsID = discogsID
        self.raID = raID
        self.bandcampURL = bandcampURL
    }

    var key: String {
        if let discogsID {
            return "dg:\(discogsID)"
        }
        return "name:\(SceneIdentity.normalize(self.name))"
    }

    var id: String {
        self.key
    }
}

struct SceneSlot: Codable, Hashable, Sendable, Identifiable {
    var artist: SceneArtistRef?
    var unlinkedName: String?
    var stage: String?
    var start: String?
    var end: String?
    var isLive = false
    var b2bGroup: Int?
    var order: Int

    var displayName: String {
        self.artist?.name ?? self.unlinkedName ?? ""
    }

    var id: String {
        "\(self.order):\(self.displayName)"
    }
}

struct SceneEvent: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var day: SceneDay?
    var endDay: SceneDay?
    var datePrecision: SceneDatePrecision
    var startTime: String?
    var endTime: String?
    var venue: SceneVenue?
    var promoters: [ScenePromoter] = []
    var isFestival = false
    var lineup: [SceneSlot] = []
    var hasFullLineup = false
    var artistCount: Int?
    var parentID: String?
    var parentTitle: String?
    var childIDs: [String] = []
    var stageName: String?
    var sources: [SceneSourceRecord] = []
    var infoURL: URL?
    var officialURL: URL?
    var flyerURL: URL?

    var size: Int {
        max(self.artistCount ?? 0, self.lineup.count)
    }

    var artistRefs: [SceneArtistRef] {
        self.lineup.compactMap(\.artist)
    }

    var lineupKeys: Set<String> {
        Set(self.lineup.map { SceneIdentity.key(for: $0.displayName) }.filter { !$0.isEmpty })
    }

    var primarySource: SceneSource? {
        self.sources.first?.source
    }

    var fetchedAt: Date {
        self.sources.map(\.fetchedAt).max() ?? .distantPast
    }

    func isUpcoming(today: SceneDay) -> Bool {
        guard let day else { return false }
        return (self.endDay ?? day) >= today
    }
}

struct SceneStage: Hashable, Sendable, Identifiable {
    let name: String
    let slots: [SceneSlot]

    var id: String {
        self.name
    }
}

struct SceneFestivalDay: Hashable, Sendable, Identifiable {
    let title: String
    let day: SceneDay?
    let stages: [SceneStage]

    var id: String {
        "\(self.day?.isoString ?? ""):\(self.title)"
    }
}

struct SceneFestivalEdition: Hashable, Sendable {
    let event: SceneEvent
    let days: [SceneFestivalDay]

    var stageCount: Int {
        self.days.reduce(0) { $0 + $1.stages.count }
    }
}

struct SceneHomePlace: Codable, Hashable, Sendable, Identifiable {
    var name: String
    var countryCode: String?
    var raAreaID: Int?
    var latitude: Double?
    var longitude: Double?

    var id: String {
        "\(SceneIdentity.normalize(self.name))|\(self.countryCode ?? "")"
    }
}

enum SceneScope: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case myCities
    case myCountries
    case anywhere

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .myCities: String(localized: "My cities")
        case .myCountries: String(localized: "My countries")
        case .anywhere: String(localized: "Anywhere")
        }
    }
}
