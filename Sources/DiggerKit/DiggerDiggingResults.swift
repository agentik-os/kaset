import Foundation

public struct DiggerMemoryFind: Codable, Hashable, Sendable {
    public var id: String
    public var kind: String
    public var title: String
    public var artist: String?
    public var version: String?
    public var label: String?
    public var catalogNumber: String?
    public var liked: Bool
    public var verdict: String
    public var acquisition: String
    public var uses: [String]
    public var tags: [String]
    public var revisitAfter: String?
    public var heardOn: String?
    public var heardURL: String?
    public var heardIn: String?
    public var position: Double?
    public var bandcampURL: String?
    public var ytmVideoId: String?
    public var youtubeVideoId: String?
    public var discogsReleaseId: Int?
    public var why: String?
    public var diggerNotes: [String]

    public init(
        id: String,
        kind: String,
        title: String,
        artist: String? = nil,
        version: String? = nil,
        label: String? = nil,
        catalogNumber: String? = nil,
        liked: Bool = false,
        verdict: String = "toRelisten",
        acquisition: String = "none",
        uses: [String] = [],
        tags: [String] = [],
        revisitAfter: String? = nil,
        heardOn: String? = nil,
        heardURL: String? = nil,
        heardIn: String? = nil,
        position: Double? = nil,
        bandcampURL: String? = nil,
        ytmVideoId: String? = nil,
        youtubeVideoId: String? = nil,
        discogsReleaseId: Int? = nil,
        why: String? = nil,
        diggerNotes: [String] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.artist = artist
        self.version = version
        self.label = label
        self.catalogNumber = catalogNumber
        self.liked = liked
        self.verdict = verdict
        self.acquisition = acquisition
        self.uses = uses
        self.tags = tags
        self.revisitAfter = revisitAfter
        self.heardOn = heardOn
        self.heardURL = heardURL
        self.heardIn = heardIn
        self.position = position
        self.bandcampURL = bandcampURL
        self.ytmVideoId = ytmVideoId
        self.youtubeVideoId = youtubeVideoId
        self.discogsReleaseId = discogsReleaseId
        self.why = why
        self.diggerNotes = diggerNotes
    }
}

public struct DiggerMemoryCrate: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var purpose: String?
    public var gigDate: String?
    public var entryCount: Int
    public var pendingSuggestions: Int
    public var budget: String?
    public var remaining: String?

    public init(
        id: String,
        name: String,
        purpose: String? = nil,
        gigDate: String? = nil,
        entryCount: Int,
        pendingSuggestions: Int,
        budget: String? = nil,
        remaining: String? = nil
    ) {
        self.id = id
        self.name = name
        self.purpose = purpose
        self.gigDate = gigDate
        self.entryCount = entryCount
        self.pendingSuggestions = pendingSuggestions
        self.budget = budget
        self.remaining = remaining
    }
}

public struct DiggerMemoryResults: Codable, Hashable, Sendable {
    public var query: String?
    public var status: String
    public var notesIncluded: Bool
    public var finds: [DiggerMemoryFind]
    public var crates: [DiggerMemoryCrate]

    public init(query: String?, status: String, notesIncluded: Bool, finds: [DiggerMemoryFind], crates: [DiggerMemoryCrate]) {
        self.query = query
        self.status = status
        self.notesIncluded = notesIncluded
        self.finds = finds
        self.crates = crates
    }
}

public struct DiggerMemoryWrite: Codable, Hashable, Sendable {
    public var status: String
    public var findID: String?
    public var crateID: String?
    public var count: Int?
    public var title: String?
    public var artist: String?
    public var message: String?

    public init(
        status: String,
        findID: String? = nil,
        crateID: String? = nil,
        count: Int? = nil,
        title: String? = nil,
        artist: String? = nil,
        message: String? = nil
    ) {
        self.status = status
        self.findID = findID
        self.crateID = crateID
        self.count = count
        self.title = title
        self.artist = artist
        self.message = message
    }

    public enum Status {
        public static let added = "added"
        public static let alreadyInMemory = "already_in_memory"
        public static let noteAdded = "note_added"
        public static let suggested = "suggested"
    }
}

public struct DiggerInfluenceRelease: Codable, Hashable, Sendable {
    public var title: String
    public var artist: String
    public var url: String
    public var artURL: String?
    public var via: String
    public var releaseDate: String?
    public var upcoming: Bool
    public var heard: Bool
    public var owned: Bool
    public var format: String?

    public init(
        title: String,
        artist: String,
        url: String,
        artURL: String? = nil,
        via: String,
        releaseDate: String? = nil,
        upcoming: Bool = false,
        heard: Bool = false,
        owned: Bool = false,
        format: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.url = url
        self.artURL = artURL
        self.via = via
        self.releaseDate = releaseDate
        self.upcoming = upcoming
        self.heard = heard
        self.owned = owned
        self.format = format
    }
}

public struct DiggerInfluenceCandidate: Codable, Hashable, Sendable {
    public var name: String
    public var url: String?
    public var kind: DiggerReleaseKind
    public var location: String?
    public var reasons: [String]
    public var score: Double

    public init(name: String, url: String?, kind: DiggerReleaseKind, location: String? = nil, reasons: [String], score: Double) {
        self.name = name
        self.url = url
        self.kind = kind
        self.location = location
        self.reasons = reasons
        self.score = score
    }
}

public struct DiggerInfluenceList: Codable, Hashable, Sendable {
    public var status: String
    public var updatedAt: String?
    public var followedCount: Int
    public var releases: [DiggerInfluenceRelease]
    public var influences: [DiggerInfluenceCandidate]
    public var note: String?

    public init(
        status: String,
        updatedAt: String? = nil,
        followedCount: Int,
        releases: [DiggerInfluenceRelease],
        influences: [DiggerInfluenceCandidate],
        note: String? = nil
    ) {
        self.status = status
        self.updatedAt = updatedAt
        self.followedCount = followedCount
        self.releases = releases
        self.influences = influences
        self.note = note
    }
}

public struct DiggerForYouPick: Codable, Hashable, Sendable {
    public var title: String
    public var artist: String?
    public var url: String
    public var artURL: String?
    public var reason: String?
    public var source: String?
    public var section: String?
    public var label: String?
    public var tags: [String]
    public var vinyl: Bool
    public var preorder: Bool
    public var releaseDate: String?

    public init(
        title: String,
        artist: String? = nil,
        url: String,
        artURL: String? = nil,
        reason: String? = nil,
        source: String? = nil,
        section: String? = nil,
        label: String? = nil,
        tags: [String] = [],
        vinyl: Bool = false,
        preorder: Bool = false,
        releaseDate: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.url = url
        self.artURL = artURL
        self.reason = reason
        self.source = source
        self.section = section
        self.label = label
        self.tags = tags
        self.vinyl = vinyl
        self.preorder = preorder
        self.releaseDate = releaseDate
    }
}

public struct DiggerForYouList: Codable, Hashable, Sendable {
    public var status: String
    public var updatedAt: String?
    public var picks: [DiggerForYouPick]
    public var note: String?

    public init(status: String, updatedAt: String? = nil, picks: [DiggerForYouPick], note: String? = nil) {
        self.status = status
        self.updatedAt = updatedAt
        self.picks = picks
        self.note = note
    }
}

public enum DiggerListStatus {
    public static let ready = "ready"
    public static let loading = "loading"
    public static let notSignedIn = "not_signed_in"
    public static let empty = "empty"
}

public enum DiggerLikeStatus {
    public static let liked = "liked"
    public static let alreadyLiked = "already_liked"
    public static let declined = "declined"
    public static let savedToMemory = "saved_to_memory"
    public static let pending = "pending"
}
