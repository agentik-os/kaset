import Foundation

public enum AIDiggerAutonomy: String, Codable, Sendable, CaseIterable {
    case confirm
    case auto
}

public enum AIDiggerQuotaCategory: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable {
    case likes
    case wishlistAdds = "wishlist_adds"
    case follows
    case playlistsCreated = "playlists_created"
}

public enum AIDiggerActionKind: String, Codable, Sendable, CaseIterable {
    case ytmLike = "ytm_like"
    case ytLikeVideo = "yt_like_video"
    case bandcampWishlistAdd = "bandcamp_wishlist_add"
    case bandcampFollow = "bandcamp_follow"
    case ytmSubscribeArtist = "ytm_subscribe_artist"
    case ytmPlaylistCreate = "ytm_playlist_create"
    case ytmPlaylistAdd = "ytm_playlist_add"
    case purchase
    case delete
    case unlike
    case unfollow
    case wishlistRemove = "wishlist_remove"
    case playlistRemove = "playlist_remove"
    case playlistDelete = "playlist_delete"
    case postOrMessage = "post_or_message"
    case newsletterOptIn = "newsletter_opt_in"

    public static let alwaysForbidden: Set<Self> = [
        .purchase,
        .delete,
        .unlike,
        .unfollow,
        .wishlistRemove,
        .playlistRemove,
        .playlistDelete,
        .postOrMessage,
        .newsletterOptIn,
    ]

    public var isAlwaysForbidden: Bool {
        Self.alwaysForbidden.contains(self)
    }

    public var quotaCategory: AIDiggerQuotaCategory? {
        switch self {
        case .ytmLike, .ytLikeVideo: .likes
        case .bandcampWishlistAdd: .wishlistAdds
        case .bandcampFollow, .ytmSubscribeArtist: .follows
        case .ytmPlaylistCreate: .playlistsCreated
        default: nil
        }
    }
}

public struct AIDiggerQuotas: Codable, Sendable, Equatable {
    public var likesPerDay: Int
    public var wishlistAddsPerDay: Int
    public var followsPerDay: Int
    public var playlistsPerDay: Int
    public var playlistTracksPerImport: Int

    public init(
        likesPerDay: Int = 30,
        wishlistAddsPerDay: Int = 15,
        followsPerDay: Int = 10,
        playlistsPerDay: Int = 3,
        playlistTracksPerImport: Int = 60
    ) {
        self.likesPerDay = likesPerDay
        self.wishlistAddsPerDay = wishlistAddsPerDay
        self.followsPerDay = followsPerDay
        self.playlistsPerDay = playlistsPerDay
        self.playlistTracksPerImport = playlistTracksPerImport
    }

    public static let `default` = Self()

    public func limit(for category: AIDiggerQuotaCategory) -> Int {
        switch category {
        case .likes: self.likesPerDay
        case .wishlistAdds: self.wishlistAddsPerDay
        case .follows: self.followsPerDay
        case .playlistsCreated: self.playlistsPerDay
        }
    }
}

public struct AIDiggerSubject: Codable, Sendable, Hashable {
    public var artists: [String]
    public var title: String?
    public var tags: [String]

    public init(artists: [String] = [], title: String? = nil, tags: [String] = []) {
        self.artists = artists
        self.title = title
        self.tags = tags
    }
}

public struct AIDiggerBlocklist: Codable, Sendable, Equatable {
    public var artists: [String]
    public var tags: [String]

    public init(artists: [String] = ["David Guetta"], tags: [String] = ["big room", "edm", "commercial"]) {
        self.artists = artists
        self.tags = tags
    }

    public static let `default` = Self()

    public func blockedArtist(in credit: String) -> String? {
        let haystack = " \(Self.normalize(credit)) "
        return self.artists.first { artist in
            let needle = Self.normalize(artist)
            return !needle.isEmpty && haystack.contains(" \(needle) ")
        }
    }

    public func blockedTag(in tag: String) -> String? {
        let normalized = Self.normalize(tag)
        guard !normalized.isEmpty else { return nil }
        return self.tags.first { Self.normalize($0) == normalized }
    }

    public func denial(for subject: AIDiggerSubject) -> AIDiggerDenial? {
        let credits = subject.artists + [subject.title].compactMap(\.self)
        for credit in credits {
            if let artist = self.blockedArtist(in: credit) {
                return .blockedArtist(artist)
            }
        }
        for tag in subject.tags {
            if let blocked = self.blockedTag(in: tag) {
                return .blockedTag(blocked)
            }
        }
        return nil
    }

    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let scalars = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(scalars).split(separator: " ").joined(separator: " ")
    }
}

public struct AIDiggerActionRequest: Codable, Sendable, Equatable {
    public var kind: AIDiggerActionKind
    public var target: String
    public var playlistID: String?
    public var subject: AIDiggerSubject

    public init(kind: AIDiggerActionKind, target: String, playlistID: String? = nil, subject: AIDiggerSubject = AIDiggerSubject()) {
        self.kind = kind
        self.target = target
        self.playlistID = playlistID
        self.subject = subject
    }

    public var trimmedTarget: String {
        self.target.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var trimmedPlaylistID: String? {
        guard let trimmed = self.playlistID?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    public var idempotencyKey: String {
        "\(self.kind.rawValue)|\(self.trimmedPlaylistID ?? "")|\(self.trimmedTarget)"
    }
}

public enum AIDiggerDenial: Codable, Sendable, Hashable {
    case forbidden(AIDiggerActionKind)
    case confirmationRequired
    case quotaExceeded(AIDiggerQuotaCategory, limit: Int)
    case playlistImportCapReached(limit: Int)
    case alreadyDoneToday
    case alreadyInPlaylist
    case blockedArtist(String)
    case blockedTag(String)
    case missingTarget
    case paused
    case userVetoed

    public var logLine: String {
        switch self {
        case let .forbidden(kind): "forbidden action \(kind.rawValue)"
        case .confirmationRequired: "confirm mode: the user must confirm this action"
        case let .quotaExceeded(category, limit): "daily quota reached for \(category.rawValue) (\(limit))"
        case let .playlistImportCapReached(limit): "playlist import cap reached (\(limit) tracks)"
        case .alreadyDoneToday: "already done today, skipped"
        case .alreadyInPlaylist: "track already added to this playlist, skipped"
        case let .blockedArtist(artist): "blocked artist \(artist)"
        case let .blockedTag(tag): "blocked tag \(tag)"
        case .missingTarget: "missing target"
        case .paused: "AI Digger is paused"
        case .userVetoed: "the user reverted this before, skipped"
        }
    }
}

public enum AIDiggerDecision: Sendable, Equatable {
    case allow
    case deny(AIDiggerDenial)

    public var isAllowed: Bool {
        self == .allow
    }
}

public struct AIDiggerActionLedger: Codable, Sendable, Equatable {
    public private(set) var day: String
    public private(set) var counts: [AIDiggerQuotaCategory: Int]
    public private(set) var keys: Set<String>
    public private(set) var playlistTracks: [String: Set<String>]

    public init() {
        self.day = ""
        self.counts = [:]
        self.keys = []
        self.playlistTracks = [:]
    }

    public static func dayKey(for date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public func count(_ category: AIDiggerQuotaCategory, on day: String) -> Int {
        day == self.day ? self.counts[category] ?? 0 : 0
    }

    public func contains(_ request: AIDiggerActionRequest, on day: String) -> Bool {
        day == self.day && self.keys.contains(request.idempotencyKey)
    }

    public func tracksAdded(toPlaylist playlistID: String) -> Int {
        self.playlistTracks[playlistID]?.count ?? 0
    }

    public func playlist(_ playlistID: String, contains track: String) -> Bool {
        self.playlistTracks[playlistID]?.contains(track) ?? false
    }

    public mutating func record(_ request: AIDiggerActionRequest, on day: String) {
        if day != self.day {
            self.day = day
            self.counts = [:]
            self.keys = []
        }
        guard self.keys.insert(request.idempotencyKey).inserted else { return }
        if let category = request.kind.quotaCategory {
            self.counts[category, default: 0] += 1
        }
        if request.kind == .ytmPlaylistAdd, let playlistID = request.trimmedPlaylistID {
            self.playlistTracks[playlistID, default: []].insert(request.trimmedTarget)
        }
    }
}

public struct AIDiggerPolicyConfiguration: Codable, Sendable, Equatable {
    public static let defaultTimeZoneIdentifier = "Europe/Madrid"

    public var autonomy: AIDiggerAutonomy
    public var quotas: AIDiggerQuotas
    public var blocklist: AIDiggerBlocklist
    public var timeZoneIdentifier: String
    public var isPaused: Bool

    private enum CodingKeys: String, CodingKey {
        case autonomy
        case quotas
        case blocklist
        case timeZoneIdentifier
        case isPaused
    }

    public init(
        autonomy: AIDiggerAutonomy = .auto,
        quotas: AIDiggerQuotas = .default,
        blocklist: AIDiggerBlocklist = .default,
        timeZoneIdentifier: String = Self.defaultTimeZoneIdentifier,
        isPaused: Bool = false
    ) {
        self.autonomy = autonomy
        self.quotas = quotas
        self.blocklist = blocklist
        self.timeZoneIdentifier = timeZoneIdentifier
        self.isPaused = isPaused
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.autonomy = try container.decodeIfPresent(AIDiggerAutonomy.self, forKey: .autonomy) ?? .auto
        self.quotas = try container.decodeIfPresent(AIDiggerQuotas.self, forKey: .quotas) ?? .default
        self.blocklist = try container.decodeIfPresent(AIDiggerBlocklist.self, forKey: .blocklist) ?? .default
        self.timeZoneIdentifier = try container.decodeIfPresent(String.self, forKey: .timeZoneIdentifier) ?? Self.defaultTimeZoneIdentifier
        self.isPaused = try container.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
    }

    public static let `default` = Self()

    public var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: self.timeZoneIdentifier)
            ?? TimeZone(identifier: Self.defaultTimeZoneIdentifier)
            ?? .current
        return calendar
    }
}

public struct AIDiggerPolicy: Sendable {
    public var configuration: AIDiggerPolicyConfiguration
    public var calendar: Calendar
    public var now: @Sendable () -> Date

    public init(
        configuration: AIDiggerPolicyConfiguration = .default,
        calendar: Calendar? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.configuration = configuration
        self.calendar = calendar ?? configuration.calendar
        self.now = now
    }

    public var today: String {
        AIDiggerActionLedger.dayKey(for: self.now(), calendar: self.calendar)
    }

    public func evaluateSuggestion(_ subject: AIDiggerSubject) -> AIDiggerDecision {
        if let denial = self.configuration.blocklist.denial(for: subject) {
            return .deny(denial)
        }
        return .allow
    }

    public func evaluate(
        _ request: AIDiggerActionRequest,
        ledger: AIDiggerActionLedger,
        vetoes: AIDiggerVetoList = AIDiggerVetoList(),
        confirmedByUser: Bool = false
    ) -> AIDiggerDecision {
        if request.kind.isAlwaysForbidden {
            return .deny(.forbidden(request.kind))
        }
        if self.configuration.isPaused {
            return .deny(.paused)
        }
        if request.trimmedTarget.isEmpty {
            return .deny(.missingTarget)
        }
        if request.kind == .ytmPlaylistAdd, request.trimmedPlaylistID == nil {
            return .deny(.missingTarget)
        }
        if let denial = self.configuration.blocklist.denial(for: request.subject) {
            return .deny(denial)
        }
        if vetoes.vetoes(request) {
            return .deny(.userVetoed)
        }
        let day = self.today
        if ledger.contains(request, on: day) {
            return .deny(.alreadyDoneToday)
        }
        if let category = request.kind.quotaCategory {
            let limit = self.configuration.quotas.limit(for: category)
            if ledger.count(category, on: day) >= limit {
                return .deny(.quotaExceeded(category, limit: limit))
            }
        }
        if request.kind == .ytmPlaylistAdd, let playlistID = request.trimmedPlaylistID {
            if ledger.playlist(playlistID, contains: request.trimmedTarget) {
                return .deny(.alreadyInPlaylist)
            }
            let limit = self.configuration.quotas.playlistTracksPerImport
            if ledger.tracksAdded(toPlaylist: playlistID) >= limit {
                return .deny(.playlistImportCapReached(limit: limit))
            }
        }
        if self.configuration.autonomy == .confirm, !confirmedByUser {
            return .deny(.confirmationRequired)
        }
        return .allow
    }

    public func authorize(
        _ request: AIDiggerActionRequest,
        ledger: inout AIDiggerActionLedger,
        vetoes: AIDiggerVetoList = AIDiggerVetoList(),
        confirmedByUser: Bool = false
    ) -> AIDiggerDecision {
        let decision = self.evaluate(request, ledger: ledger, vetoes: vetoes, confirmedByUser: confirmedByUser)
        if decision.isAllowed {
            ledger.record(request, on: self.today)
        }
        return decision
    }
}
