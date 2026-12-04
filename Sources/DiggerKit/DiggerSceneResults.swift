import Foundation

public enum DiggerVersionStatus {
    public static let ready = "ready"
    public static let nothingFound = "nothing_found"
    public static let needsToken = "needs_token"
    public static let rateLimited = "rate_limited"
    public static let failed = "failed"
}

public struct DiggerVersionCandidate: Codable, Hashable, Sendable {
    public var releaseId: Int
    public var masterId: Int?
    public var title: String
    public var year: String?
    public var country: String?
    public var catalogNumber: String?
    public var labels: [String]
    public var formats: [String]
    public var verdict: String
    public var reasons: [String]
    public var trackPosition: String?
    public var url: String?

    public init(
        releaseId: Int,
        masterId: Int? = nil,
        title: String,
        year: String? = nil,
        country: String? = nil,
        catalogNumber: String? = nil,
        labels: [String] = [],
        formats: [String] = [],
        verdict: String,
        reasons: [String] = [],
        trackPosition: String? = nil,
        url: String? = nil
    ) {
        self.releaseId = releaseId
        self.masterId = masterId
        self.title = title
        self.year = year
        self.country = country
        self.catalogNumber = catalogNumber
        self.labels = labels
        self.formats = formats
        self.verdict = verdict
        self.reasons = reasons
        self.trackPosition = trackPosition
        self.url = url
    }
}

public struct DiggerVersionCheck: Codable, Hashable, Sendable {
    public var status: String
    public var artist: String
    public var title: String
    public var version: String?
    public var headline: String?
    public var format: String
    public var candidates: [DiggerVersionCandidate]
    public var ambiguity: [String]
    public var unchecked: Int
    public var pinnedReleaseId: Int?
    public var message: String?

    public init(
        status: String,
        artist: String,
        title: String,
        version: String? = nil,
        headline: String? = nil,
        format: String = DiggerVersionFormat.all.rawValue,
        candidates: [DiggerVersionCandidate] = [],
        ambiguity: [String] = [],
        unchecked: Int = 0,
        pinnedReleaseId: Int? = nil,
        message: String? = nil
    ) {
        self.status = status
        self.artist = artist
        self.title = title
        self.version = version
        self.headline = headline
        self.format = format
        self.candidates = candidates
        self.ambiguity = ambiguity
        self.unchecked = unchecked
        self.pinnedReleaseId = pinnedReleaseId
        self.message = message
    }
}

public struct DiggerSceneRef: Codable, Hashable, Sendable {
    public var name: String
    public var kind: String
    public var source: String?
    public var detail: String?
    public var url: String?
    public var bandcampURL: String?
    public var discogsId: Int?
    public var raSlug: String?
    public var mbid: String?

    public init(
        name: String,
        kind: String,
        source: String? = nil,
        detail: String? = nil,
        url: String? = nil,
        bandcampURL: String? = nil,
        discogsId: Int? = nil,
        raSlug: String? = nil,
        mbid: String? = nil
    ) {
        self.name = name
        self.kind = kind
        self.source = source
        self.detail = detail
        self.url = url
        self.bandcampURL = bandcampURL
        self.discogsId = discogsId
        self.raSlug = raSlug
        self.mbid = mbid
    }
}

public struct DiggerSceneEvent: Codable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var date: String?
    public var endDate: String?
    public var venue: String?
    public var place: String?
    public var isFestival: Bool
    public var lineup: [String]
    public var sources: [String]
    public var url: String?
    public var reason: String?

    public init(
        id: String,
        title: String,
        date: String? = nil,
        endDate: String? = nil,
        venue: String? = nil,
        place: String? = nil,
        isFestival: Bool = false,
        lineup: [String] = [],
        sources: [String] = [],
        url: String? = nil,
        reason: String? = nil
    ) {
        self.id = id
        self.title = title
        self.date = date
        self.endDate = endDate
        self.venue = venue
        self.place = place
        self.isFestival = isFestival
        self.lineup = lineup
        self.sources = sources
        self.url = url
        self.reason = reason
    }
}

public struct DiggerSceneSimilar: Codable, Hashable, Sendable {
    public var name: String
    public var kind: String
    public var reasons: [String]
    public var bandcampURL: String?
    public var discogsId: Int?
    public var raSlug: String?

    public init(name: String, kind: String, reasons: [String], bandcampURL: String? = nil, discogsId: Int? = nil, raSlug: String? = nil) {
        self.name = name
        self.kind = kind
        self.reasons = reasons
        self.bandcampURL = bandcampURL
        self.discogsId = discogsId
        self.raSlug = raSlug
    }
}

public struct DiggerSceneSearch: Codable, Hashable, Sendable {
    public var query: String
    public var artists: [DiggerSceneRef]
    public var labels: [DiggerSceneRef]
    public var venues: [DiggerSceneRef]
    public var promoters: [DiggerSceneRef]

    public init(query: String, artists: [DiggerSceneRef] = [], labels: [DiggerSceneRef] = [], venues: [DiggerSceneRef] = [], promoters: [DiggerSceneRef] = []) {
        self.query = query
        self.artists = artists
        self.labels = labels
        self.venues = venues
        self.promoters = promoters
    }
}

public struct DiggerSceneArtistPage: Codable, Hashable, Sendable {
    public var name: String
    public var confidence: String
    public var labels: [String]
    public var upcoming: [DiggerSceneEvent]
    public var past: [DiggerSceneEvent]
    public var close: [DiggerSceneSimilar]
    public var similarArtists: [DiggerSceneSimilar]
    public var similarLabels: [DiggerSceneSimilar]
    public var sources: [String]
    public var links: [String]

    public init(
        name: String,
        confidence: String,
        labels: [String] = [],
        upcoming: [DiggerSceneEvent] = [],
        past: [DiggerSceneEvent] = [],
        close: [DiggerSceneSimilar] = [],
        similarArtists: [DiggerSceneSimilar] = [],
        similarLabels: [DiggerSceneSimilar] = [],
        sources: [String] = [],
        links: [String] = []
    ) {
        self.name = name
        self.confidence = confidence
        self.labels = labels
        self.upcoming = upcoming
        self.past = past
        self.close = close
        self.similarArtists = similarArtists
        self.similarLabels = similarLabels
        self.sources = sources
        self.links = links
    }
}

public struct DiggerSceneLabelRelease: Codable, Hashable, Sendable {
    public var title: String
    public var artist: String?
    public var year: Int?
    public var catalogNumber: String?

    public init(title: String, artist: String? = nil, year: Int? = nil, catalogNumber: String? = nil) {
        self.title = title
        self.artist = artist
        self.year = year
        self.catalogNumber = catalogNumber
    }
}

public struct DiggerSceneLabelPage: Codable, Hashable, Sendable {
    public var name: String
    public var discogsId: Int?
    public var profile: String?
    public var roster: [DiggerSceneSimilar]
    public var releases: [DiggerSceneLabelRelease]
    public var showcases: [DiggerSceneEvent]
    public var similarLabels: [DiggerSceneSimilar]
    public var similarArtists: [DiggerSceneSimilar]
    public var usesDiscogs: Bool

    public init(
        name: String,
        discogsId: Int? = nil,
        profile: String? = nil,
        roster: [DiggerSceneSimilar] = [],
        releases: [DiggerSceneLabelRelease] = [],
        showcases: [DiggerSceneEvent] = [],
        similarLabels: [DiggerSceneSimilar] = [],
        similarArtists: [DiggerSceneSimilar] = [],
        usesDiscogs: Bool = false
    ) {
        self.name = name
        self.discogsId = discogsId
        self.profile = profile
        self.roster = roster
        self.releases = releases
        self.showcases = showcases
        self.similarLabels = similarLabels
        self.similarArtists = similarArtists
        self.usesDiscogs = usesDiscogs
    }
}

public struct DiggerSceneNights: Codable, Hashable, Sendable {
    public var status: String
    public var updatedAt: String?
    public var places: [String]
    public var seedCount: Int
    public var nights: [DiggerSceneEvent]
    public var festivals: [DiggerSceneEvent]
    public var possibleMatches: Int
    public var sourcesSearched: [String]
    public var residentAdvisorRefused: Bool
    public var note: String?

    public init(
        status: String,
        updatedAt: String? = nil,
        places: [String] = [],
        seedCount: Int = 0,
        nights: [DiggerSceneEvent] = [],
        festivals: [DiggerSceneEvent] = [],
        possibleMatches: Int = 0,
        sourcesSearched: [String] = [],
        residentAdvisorRefused: Bool = false,
        note: String? = nil
    ) {
        self.status = status
        self.updatedAt = updatedAt
        self.places = places
        self.seedCount = seedCount
        self.nights = nights
        self.festivals = festivals
        self.possibleMatches = possibleMatches
        self.sourcesSearched = sourcesSearched
        self.residentAdvisorRefused = residentAdvisorRefused
        self.note = note
    }
}

public enum DiggerFollowStatus {
    public static let followed = "followed"
    public static let alreadyFollowing = "already_following"
    public static let declined = "declined"
    public static let notSignedIn = "not_signed_in"
}
