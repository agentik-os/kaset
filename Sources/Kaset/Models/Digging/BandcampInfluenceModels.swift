import Foundation

struct BandcampFollowedPage: Codable, Hashable, Identifiable, Sendable {
    let bandID: Int64
    var name: String
    var url: URL
    var imageURL: URL?
    var isLabel: Bool
    var location: String?

    var id: Int64 {
        self.bandID
    }

    init(bandID: Int64, name: String, url: URL, imageURL: URL? = nil, isLabel: Bool = false, location: String? = nil) {
        self.bandID = bandID
        self.name = name
        self.url = url
        self.imageURL = imageURL
        self.isLabel = isLabel
        self.location = location
    }

    init?(followedItem item: BandcampItem) {
        guard item.kind == .band || item.kind == .label,
              let key = item.tralbumKey, key.hasPrefix("b"),
              let bandID = Int64(key.dropFirst())
        else { return nil }
        self.init(
            bandID: bandID,
            name: item.title,
            url: item.url,
            imageURL: item.artURL,
            isLabel: item.kind == .label,
            location: item.subtitle
        )
    }

    var kindText: String {
        self.isLabel ? String(localized: "Label") : String(localized: "Artist")
    }

    func updated(with band: BandcampBandDetails) -> BandcampFollowedPage {
        BandcampFollowedPage(
            bandID: self.bandID,
            name: band.name.isEmpty ? self.name : band.name,
            url: self.url,
            imageURL: self.imageURL ?? band.imageURL,
            isLabel: band.isLabel,
            location: band.location ?? self.location
        )
    }
}

struct BandcampInfluenceRelease: Identifiable, Hashable, Sendable {
    let details: BandcampReleaseDetails
    let source: BandcampFollowedPage
    let releaseDate: Date?
    let order: Int

    var id: String {
        self.details.key
    }

    var ref: BandcampReleaseRef {
        BandcampReleaseRef(key: self.details.key, url: self.details.url)
    }

    func isUpcoming(now: Date) -> Bool {
        self.details.isPreorder || (self.releaseDate.map { $0 > now } ?? false)
    }

    func item(now: Date = .now) -> BandcampItem {
        let parts: [String?] = [
            self.isUpcoming(now: now) ? String(localized: "Pre-order") : nil,
            self.releaseDate.map(BandcampParser.dayText),
            self.source.name != self.details.artist ? String(localized: "via \(self.source.name)") : nil,
        ]
        let subtitle = parts.compactMap(\.self).joined(separator: " · ")
        return BandcampItem(
            id: "influence-\(self.details.key)",
            kind: self.details.isTrack ? .track : .album,
            title: self.details.title,
            artist: self.details.artist,
            url: self.details.url,
            artURL: self.details.artURL,
            subtitle: subtitle.isEmpty ? nil : subtitle,
            physicalFormat: self.details.badgeText,
            tralbumKey: self.details.key
        )
    }
}

enum BandcampInfluenceSeedKind: String, Codable, Hashable, Sendable {
    case purchase
    case wishlist
    case followedRelease
}

struct BandcampInfluenceSeed: Codable, Hashable, Sendable {
    let key: String
    let title: String
    let url: URL
    let kind: BandcampInfluenceSeedKind
}

struct BandcampInfluenceSeedRecommendations: Sendable {
    let seed: BandcampInfluenceSeed
    let recommendations: [BandcampRecommendation]
}

struct BandcampInfluenceRoster: Sendable {
    let labelName: String
    let labelURL: URL
    let artists: [BandcampRosterArtist]
}

struct BandcampInfluenceLabelRef: Hashable, Sendable {
    let name: String
    let url: URL
}

struct BandcampInfluenceLabelCredit: Hashable, Sendable {
    let labelID: Int64
    let labelName: String
    let artistName: String
}

enum BandcampInfluenceEvidence: Codable, Hashable, Sendable {
    case recommendedOn(seed: BandcampInfluenceSeed, supporterCount: Int?)
    case onRoster(labelName: String, labelURL: URL)
    case releasesFollowedArtists(artistNames: [String])
}

struct BandcampInfluenceCandidate: Codable, Identifiable, Hashable, Sendable {
    let bandID: Int64
    var name: String
    var url: URL?
    var imageURL: URL?
    var isLabel: Bool
    var location: String?
    var evidence: [BandcampInfluenceEvidence]
    var score: Double
    var firstSeen: Int
    var previewTrack: BandcampTrack?

    var id: Int64 {
        self.bandID
    }

    private enum CodingKeys: String, CodingKey {
        case bandID
        case name
        case url
        case imageURL
        case isLabel
        case location
        case evidence
        case score
        case firstSeen
    }

    init(
        bandID: Int64,
        name: String,
        url: URL? = nil,
        imageURL: URL? = nil,
        isLabel: Bool = false,
        location: String? = nil,
        evidence: [BandcampInfluenceEvidence] = [],
        score: Double = 0,
        firstSeen: Int = 0,
        previewTrack: BandcampTrack? = nil
    ) {
        self.bandID = bandID
        self.name = name
        self.url = url
        self.imageURL = imageURL
        self.isLabel = isLabel
        self.location = location
        self.evidence = evidence
        self.score = score
        self.firstSeen = firstSeen
        self.previewTrack = previewTrack
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            bandID: container.decode(Int64.self, forKey: .bandID),
            name: container.decode(String.self, forKey: .name),
            url: container.decodeIfPresent(URL.self, forKey: .url),
            imageURL: container.decodeIfPresent(URL.self, forKey: .imageURL),
            isLabel: container.decode(Bool.self, forKey: .isLabel),
            location: container.decodeIfPresent(String.self, forKey: .location),
            evidence: container.decode([BandcampInfluenceEvidence].self, forKey: .evidence),
            score: container.decode(Double.self, forKey: .score),
            firstSeen: container.decode(Int.self, forKey: .firstSeen)
        )
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(self.bandID, forKey: .bandID)
        try container.encode(self.name, forKey: .name)
        try container.encodeIfPresent(self.url, forKey: .url)
        try container.encodeIfPresent(self.imageURL, forKey: .imageURL)
        try container.encode(self.isLabel, forKey: .isLabel)
        try container.encodeIfPresent(self.location, forKey: .location)
        try container.encode(self.evidence, forKey: .evidence)
        try container.encode(self.score, forKey: .score)
        try container.encode(self.firstSeen, forKey: .firstSeen)
    }

    var recordSeeds: [BandcampInfluenceSeed] {
        self.seeds.filter { $0.kind != .followedRelease }
    }

    var followedReleaseSeeds: [BandcampInfluenceSeed] {
        self.seeds.filter { $0.kind == .followedRelease }
    }

    var seeds: [BandcampInfluenceSeed] {
        var seen = Set<String>()
        return self.evidence.compactMap { evidence -> BandcampInfluenceSeed? in
            guard case let .recommendedOn(seed, _) = evidence, seen.insert(seed.key).inserted else { return nil }
            return seed
        }
    }

    var strongestSupport: (count: Int, seedTitle: String)? {
        var best: (Int, String)?
        for case let .recommendedOn(seed, count?) in self.evidence where count > (best?.0 ?? 0) {
            best = (count, seed.title)
        }
        return best
    }

    var rosterLabels: [BandcampInfluenceLabelRef] {
        var seen = Set<URL>()
        return self.evidence.compactMap { evidence -> BandcampInfluenceLabelRef? in
            guard case let .onRoster(name, url) = evidence, seen.insert(url).inserted else { return nil }
            return BandcampInfluenceLabelRef(name: name, url: url)
        }
    }

    var creditedArtists: [String] {
        var names: [String] = []
        for case let .releasesFollowedArtists(artistNames) in self.evidence {
            for name in artistNames where !names.contains(name) {
                names.append(name)
            }
        }
        return names
    }
}

enum BandcampInfluencePeriod: String, CaseIterable, Identifiable, Sendable {
    case week
    case month
    case quarter
    case year
    case all

    var id: String {
        self.rawValue
    }

    var days: Int? {
        switch self {
        case .week: 7
        case .month: 30
        case .quarter: 90
        case .year: 365
        case .all: nil
        }
    }

    var label: String {
        switch self {
        case .week: String(localized: "7 days")
        case .month: String(localized: "30 days")
        case .quarter: String(localized: "90 days")
        case .year: String(localized: "1 year")
        case .all: String(localized: "All")
        }
    }
}

enum BandcampInfluenceFormatFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case vinyl
    case cd
    case cassette
    case digitalOnly

    var id: String {
        self.rawValue
    }

    var label: String {
        switch self {
        case .all: BandcampFormat.all.label
        case .vinyl: BandcampFormat.vinyl.label
        case .cd: BandcampFormat.cd.label
        case .cassette: BandcampFormat.cassette.label
        case .digitalOnly: String(localized: "Digital only")
        }
    }
}

enum BandcampInfluenceSourceFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case artists
    case labels

    var id: String {
        self.rawValue
    }

    var label: String {
        switch self {
        case .all: String(localized: "All")
        case .artists: String(localized: "Artists")
        case .labels: String(localized: "Labels")
        }
    }

    func accepts(isLabel: Bool) -> Bool {
        switch self {
        case .all: true
        case .artists: !isLabel
        case .labels: isLabel
        }
    }
}

struct BandcampInfluenceFilter: Hashable, Sendable {
    var format: BandcampInfluenceFormatFilter = .all
    var period: BandcampInfluencePeriod = .quarter
    var source: BandcampInfluenceSourceFilter = .all
    var unheardOnly = false
    var tagSlug: String?
}

enum BandcampInfluenceGroup: String, CaseIterable, Identifiable, Hashable, Sendable {
    case preorders
    case thisWeek
    case thisMonth
    case lastThreeMonths
    case thisYear
    case older

    var id: String {
        self.rawValue
    }

    var title: String {
        switch self {
        case .preorders: String(localized: "Pre-orders")
        case .thisWeek: String(localized: "This week")
        case .thisMonth: String(localized: "This month")
        case .lastThreeMonths: String(localized: "Last 3 months")
        case .thisYear: String(localized: "This year")
        case .older: String(localized: "Older")
        }
    }
}

struct BandcampInfluenceGroupSection: Identifiable, Sendable {
    let group: BandcampInfluenceGroup
    let releases: [BandcampInfluenceRelease]

    var id: BandcampInfluenceGroup {
        self.group
    }
}
