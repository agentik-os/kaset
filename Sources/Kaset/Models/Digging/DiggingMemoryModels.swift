import Foundation

protocol DigFallbackEnum: RawRepresentable, Codable, CaseIterable, Hashable, Sendable where RawValue == String {
    static var fallback: Self { get }
}

extension DigFallbackEnum {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        self = Self(rawValue: raw) ?? Self.fallback
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(self.rawValue)
    }
}

extension KeyedDecodingContainer {
    func digValue<T: Decodable>(_ key: Key, default fallback: T) -> T {
        ((try? self.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }

    func digOptional<T: Decodable>(_ key: Key) -> T? {
        (try? self.decodeIfPresent(T.self, forKey: key)) ?? nil
    }

    func digList<T: DigFallbackEnum>(_ key: Key, of _: T.Type) -> [T] {
        let raw: [String] = self.digValue(key, default: [])
        return raw.compactMap(T.init(rawValue:))
    }
}

struct DiggingMemoryFile: Codable, Hashable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var finds: [DigFind]
    var crates: [DigCrate]
    var exportedAt: Date?

    init(schemaVersion: Int = Self.currentSchemaVersion, finds: [DigFind] = [], crates: [DigCrate] = [], exportedAt: Date? = nil) {
        self.schemaVersion = schemaVersion
        self.finds = finds
        self.crates = crates
        self.exportedAt = exportedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = container.digValue(.schemaVersion, default: Self.currentSchemaVersion)
        self.finds = try container.decodeIfPresent([DigFind].self, forKey: .finds) ?? []
        self.crates = try container.decodeIfPresent([DigCrate].self, forKey: .crates) ?? []
        self.exportedAt = container.digOptional(.exportedAt)
    }
}

enum DigSubjectKind: String, DigFallbackEnum {
    case track
    case release
    case mixMoment
    case artist
    case label
    case video

    static let fallback = Self.track

    var displayName: String {
        switch self {
        case .track: String(localized: "Track")
        case .release: String(localized: "Release")
        case .mixMoment: String(localized: "Mix moment")
        case .artist: String(localized: "Artist")
        case .label: String(localized: "Label")
        case .video: String(localized: "Video")
        }
    }
}

enum DigSource: String, DigFallbackEnum {
    case youtubeMusic
    case youtube
    case bandcamp
    case discogs
    case recordShop
    case manual
    case other

    static let fallback = Self.other

    var displayName: String {
        switch self {
        case .youtubeMusic: String(localized: "YouTube Music")
        case .youtube: String(localized: "YouTube")
        case .bandcamp: String(localized: "Bandcamp")
        case .discogs: String(localized: "Discogs")
        case .recordShop: String(localized: "Record shop")
        case .manual: String(localized: "Manual")
        case .other: String(localized: "Other")
        }
    }

    var systemImage: String {
        switch self {
        case .youtubeMusic: "music.note"
        case .youtube: "play.rectangle"
        case .bandcamp: "record.circle"
        case .discogs: "opticaldisc"
        case .recordShop: "storefront"
        case .manual: "pencil"
        case .other: "questionmark.circle"
        }
    }
}

enum DigCaptureVia: String, DigFallbackEnum {
    case playerBar
    case like
    case shortcut
    case contextMenu
    case whereToBuy
    case digger
    case manual
    case importFile

    static let fallback = Self.manual
}

enum DigUse: String, DigFallbackEnum {
    case opening
    case build
    case tension
    case peak
    case breather
    case closing
    case homeListening
    case reference

    static let fallback = Self.reference

    var displayName: String {
        switch self {
        case .opening: String(localized: "Opening")
        case .build: String(localized: "Build")
        case .tension: String(localized: "Tension")
        case .peak: String(localized: "Peak")
        case .breather: String(localized: "Breather")
        case .closing: String(localized: "Closing")
        case .homeListening: String(localized: "Home listening")
        case .reference: String(localized: "Reference")
        }
    }
}

enum DigVerdict: String, DigFallbackEnum {
    case toRelisten
    case kept
    case passed

    static let fallback = Self.toRelisten

    var displayName: String {
        switch self {
        case .toRelisten: String(localized: "To relisten")
        case .kept: String(localized: "Kept")
        case .passed: String(localized: "Passed")
        }
    }
}

enum DigAcquisition: String, DigFallbackEnum {
    case none
    case wanted
    case owned

    static let fallback = Self.none

    var displayName: String {
        switch self {
        case .none: String(localized: "Not wanted")
        case .wanted: String(localized: "Wanted")
        case .owned: String(localized: "Owned")
        }
    }
}

enum DigFormat: String, DigFallbackEnum {
    case vinyl
    case digitalLossless
    case digitalMP3
    case cd
    case cassette

    static let fallback = Self.vinyl

    var displayName: String {
        switch self {
        case .vinyl: String(localized: "Vinyl")
        case .digitalLossless: String(localized: "Digital (lossless)")
        case .digitalMP3: String(localized: "Digital (MP3)")
        case .cd: String(localized: "CD")
        case .cassette: String(localized: "Cassette")
        }
    }
}

enum DigCondition: String, DigFallbackEnum {
    case mint = "M"
    case nearMint = "NM"
    case veryGoodPlus = "VG+"
    case veryGood = "VG"
    case goodPlus = "G+"
    case good = "G"
    case fair = "F"
    case poor = "P"

    static let fallback = Self.veryGoodPlus
}

struct DigMoney: Codable, Hashable, Sendable {
    var amount: Decimal
    var currency: String

    init(amount: Decimal, currency: String) {
        self.amount = amount
        self.currency = currency.uppercased()
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.amount = container.digValue(.amount, default: Decimal.zero)
        self.currency = container.digValue(.currency, default: "EUR").uppercased()
    }

    var formatted: String {
        self.amount.formatted(.currency(code: self.currency))
    }
}

struct DigOfferSnapshot: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var store: String
    var title: String
    var priceText: String
    var price: DigMoney?
    var url: URL?
    var checkedAt: Date

    init(id: UUID = UUID(), store: String, title: String, priceText: String, price: DigMoney?, url: URL?, checkedAt: Date) {
        self.id = id
        self.store = store
        self.title = title
        self.priceText = priceText
        self.price = price
        self.url = url
        self.checkedAt = checkedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = container.digValue(.id, default: UUID())
        self.store = container.digValue(.store, default: "")
        self.title = container.digValue(.title, default: "")
        self.priceText = container.digValue(.priceText, default: "")
        self.price = container.digOptional(.price)
        self.url = container.digOptional(.url)
        self.checkedAt = container.digValue(.checkedAt, default: Date(timeIntervalSince1970: 0))
    }
}

struct DigPurchasePlan: Codable, Hashable, Sendable {
    var formats: Set<DigFormat> = []
    var maxPrice: DigMoney?
    var preferredStores: [String] = []
    var minCondition: DigCondition?
    var note = ""
    var savedOffers: [DigOfferSnapshot] = []

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.formats = Set(container.digList(.formats, of: DigFormat.self))
        self.maxPrice = container.digOptional(.maxPrice)
        self.preferredStores = container.digValue(.preferredStores, default: [])
        let condition: String? = container.digOptional(.minCondition)
        self.minCondition = condition.flatMap(DigCondition.init(rawValue:))
        self.note = container.digValue(.note, default: "")
        self.savedOffers = container.digValue(.savedOffers, default: [])
    }
}

enum DigOriginKind: String, DigFallbackEnum {
    case user
    case digger

    static let fallback = Self.user
}

struct DigOrigin: Codable, Hashable, Sendable {
    var kind: DigOriginKind
    var reason: String?
    var source: String?
    var engine: String?

    static let user = DigOrigin(kind: .user)

    static func digger(reason: String, source: String, engine: String?) -> DigOrigin {
        DigOrigin(kind: .digger, reason: reason, source: source, engine: engine)
    }

    init(kind: DigOriginKind, reason: String? = nil, source: String? = nil, engine: String? = nil) {
        self.kind = kind
        self.reason = reason
        self.source = source
        self.engine = engine
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = container.digValue(.kind, default: .user)
        self.reason = container.digOptional(.reason)
        self.source = container.digOptional(.source)
        self.engine = container.digOptional(.engine)
    }
}

struct DigAgentNote: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var at: Date
    var text: String
    var source: String

    init(id: UUID = UUID(), at: Date, text: String, source: String) {
        self.id = id
        self.at = at
        self.text = text
        self.source = source
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = container.digValue(.id, default: UUID())
        self.at = container.digValue(.at, default: Date(timeIntervalSince1970: 0))
        self.text = container.digValue(.text, default: "")
        self.source = container.digValue(.source, default: "")
    }
}

struct DigIdentifiers: Codable, Hashable, Sendable {
    var ytmVideoId: String?
    var youtubeVideoId: String?
    var bandcampTrackURL: URL?
    var bandcampAlbumURL: URL?
    var bandcampTralbumKey: String?
    var discogsReleaseId: Int?
    var discogsMasterId: Int?

    init(
        ytmVideoId: String? = nil,
        youtubeVideoId: String? = nil,
        bandcampTrackURL: URL? = nil,
        bandcampAlbumURL: URL? = nil,
        bandcampTralbumKey: String? = nil,
        discogsReleaseId: Int? = nil,
        discogsMasterId: Int? = nil
    ) {
        self.ytmVideoId = ytmVideoId
        self.youtubeVideoId = youtubeVideoId
        self.bandcampTrackURL = bandcampTrackURL
        self.bandcampAlbumURL = bandcampAlbumURL
        self.bandcampTralbumKey = bandcampTralbumKey
        self.discogsReleaseId = discogsReleaseId
        self.discogsMasterId = discogsMasterId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.ytmVideoId = container.digOptional(.ytmVideoId)
        self.youtubeVideoId = container.digOptional(.youtubeVideoId)
        self.bandcampTrackURL = container.digOptional(.bandcampTrackURL)
        self.bandcampAlbumURL = container.digOptional(.bandcampAlbumURL)
        self.bandcampTralbumKey = container.digOptional(.bandcampTralbumKey)
        self.discogsReleaseId = container.digOptional(.discogsReleaseId)
        self.discogsMasterId = container.digOptional(.discogsMasterId)
    }
}

struct DigSubject: Codable, Hashable, Sendable {
    var kind: DigSubjectKind
    var title: String
    var artist: String?
    var version: String?
    var release: String?
    var label: String?
    var catalogNumber: String?
    var year: Int?
    var durationSeconds: Double?
    var artworkURL: URL?
    var ids: DigIdentifiers
    var isUnidentified: Bool

    init(
        kind: DigSubjectKind,
        title: String,
        artist: String? = nil,
        version: String? = nil,
        release: String? = nil,
        label: String? = nil,
        catalogNumber: String? = nil,
        year: Int? = nil,
        durationSeconds: Double? = nil,
        artworkURL: URL? = nil,
        ids: DigIdentifiers = DigIdentifiers(),
        isUnidentified: Bool = false
    ) {
        self.kind = kind
        self.title = title
        self.artist = artist
        self.version = version
        self.release = release
        self.label = label
        self.catalogNumber = catalogNumber
        self.year = year
        self.durationSeconds = durationSeconds
        self.artworkURL = Self.storableArtwork(artworkURL)
        self.ids = ids
        self.isUnidentified = isUnidentified
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = container.digValue(.kind, default: .track)
        self.title = container.digValue(.title, default: "")
        self.artist = container.digOptional(.artist)
        self.version = container.digOptional(.version)
        self.release = container.digOptional(.release)
        self.label = container.digOptional(.label)
        self.catalogNumber = container.digOptional(.catalogNumber)
        self.year = container.digOptional(.year)
        self.durationSeconds = container.digOptional(.durationSeconds)
        self.artworkURL = Self.storableArtwork(container.digOptional(.artworkURL))
        self.ids = container.digValue(.ids, default: DigIdentifiers())
        self.isUnidentified = container.digValue(.isUnidentified, default: false)
    }

    static func storableArtwork(_ url: URL?) -> URL? {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return nil }
        let allowed = ["bcbits.com", "ytimg.com", "googleusercontent.com", "ggpht.com"]
        return allowed.contains(where: { host == $0 || host.hasSuffix("." + $0) }) ? url : nil
    }

    var displayTitle: String {
        if let version, !version.isEmpty {
            return "\(self.title) (\(version))"
        }
        return self.title
    }

    var displayLine: String {
        guard let artist, !artist.isEmpty else { return self.displayTitle }
        return "\(artist) - \(self.displayTitle)"
    }
}

struct DigContainer: Codable, Hashable, Sendable {
    var title: String
    var url: URL?
    var channel: String?
    var videoId: String?

    init(title: String, url: URL? = nil, channel: String? = nil, videoId: String? = nil) {
        self.title = title
        self.url = url
        self.channel = channel
        self.videoId = videoId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.title = container.digValue(.title, default: "")
        self.url = container.digOptional(.url)
        self.channel = container.digOptional(.channel)
        self.videoId = container.digOptional(.videoId)
    }
}

struct DigSighting: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var at: Date
    var source: DigSource
    var pageURL: URL?
    var container: DigContainer?
    var positionSeconds: Double?
    var tracklistLine: String?
    var via: DigCaptureVia
    var pageContext: String?

    init(
        id: UUID = UUID(),
        at: Date,
        source: DigSource,
        pageURL: URL? = nil,
        container: DigContainer? = nil,
        positionSeconds: Double? = nil,
        tracklistLine: String? = nil,
        via: DigCaptureVia,
        pageContext: String? = nil
    ) {
        self.id = id
        self.at = at
        self.source = source
        self.pageURL = pageURL
        self.container = container
        self.positionSeconds = positionSeconds
        self.tracklistLine = tracklistLine
        self.via = via
        self.pageContext = pageContext
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = container.digValue(.id, default: UUID())
        self.at = container.digValue(.at, default: Date(timeIntervalSince1970: 0))
        self.source = container.digValue(.source, default: .other)
        self.pageURL = container.digOptional(.pageURL)
        self.container = container.digOptional(.container)
        self.positionSeconds = container.digOptional(.positionSeconds)
        self.tracklistLine = container.digOptional(.tracklistLine)
        self.via = container.digValue(.via, default: .manual)
        self.pageContext = container.digOptional(.pageContext)
    }
}

struct DigFind: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var subject: DigSubject
    var sightings: [DigSighting]
    var why: String
    var tags: [String]
    var uses: Set<DigUse>
    var liked: Bool
    var verdict: DigVerdict
    var acquisition: DigAcquisition
    var rating: Int?
    var revisitAfter: Date?
    var lastPlayedAt: Date?
    var purchase: DigPurchasePlan
    var origin: DigOrigin
    var diggerNotes: [DigAgentNote]
    var bpm: Double?
    var musicalKey: String?
    var pinnedRelease: DigPinnedRelease?

    init(
        id: UUID = UUID(),
        createdAt: Date,
        subject: DigSubject,
        sightings: [DigSighting] = [],
        why: String = "",
        tags: [String] = [],
        uses: Set<DigUse> = [],
        liked: Bool = false,
        verdict: DigVerdict = .toRelisten,
        acquisition: DigAcquisition = .none,
        origin: DigOrigin = .user
    ) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.subject = subject
        self.sightings = sightings
        self.why = why
        self.tags = tags
        self.uses = uses
        self.liked = liked
        self.verdict = verdict
        self.acquisition = acquisition
        self.rating = nil
        self.revisitAfter = nil
        self.lastPlayedAt = nil
        self.purchase = DigPurchasePlan()
        self.origin = origin
        self.diggerNotes = []
        self.bpm = nil
        self.musicalKey = nil
        self.pinnedRelease = nil
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        let epoch = Date(timeIntervalSince1970: 0)
        self.createdAt = container.digValue(.createdAt, default: epoch)
        self.updatedAt = container.digValue(.updatedAt, default: self.createdAt)
        self.subject = container.digValue(.subject, default: DigSubject(kind: .track, title: ""))
        self.sightings = container.digValue(.sightings, default: [])
        self.why = container.digValue(.why, default: "")
        self.tags = container.digValue(.tags, default: [])
        self.uses = Set(container.digList(.uses, of: DigUse.self))
        self.liked = container.digValue(.liked, default: false)
        self.verdict = container.digValue(.verdict, default: .toRelisten)
        self.acquisition = container.digValue(.acquisition, default: .none)
        let rating: Int? = container.digOptional(.rating)
        self.rating = rating.map { min(max($0, 1), 5) }
        self.revisitAfter = container.digOptional(.revisitAfter)
        self.lastPlayedAt = container.digOptional(.lastPlayedAt)
        self.purchase = container.digValue(.purchase, default: DigPurchasePlan())
        self.origin = container.digValue(.origin, default: .user)
        self.diggerNotes = container.digValue(.diggerNotes, default: [])
        self.bpm = container.digOptional(.bpm)
        self.musicalKey = container.digOptional(.musicalKey)
        self.pinnedRelease = container.digOptional(.pinnedRelease)
    }

    var firstSighting: DigSighting? {
        self.sightings.first
    }

    var lastSighting: DigSighting? {
        self.sightings.last
    }

    var lastHeardAt: Date {
        self.sightings.last?.at ?? self.createdAt
    }

    var isSuggestedByDigger: Bool {
        self.origin.kind == .digger
    }

    func isDue(at now: Date) -> Bool {
        guard let revisitAfter else { return false }
        return revisitAfter <= now
    }

    func isInInbox(at now: Date) -> Bool {
        self.verdict == .toRelisten || self.isDue(at: now)
    }
}

struct DigSuggestion: Codable, Hashable, Sendable {
    var reason: String
    var source: String
    var at: Date

    init(reason: String, source: String, at: Date) {
        self.reason = reason
        self.source = source
        self.at = at
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.reason = container.digValue(.reason, default: "")
        self.source = container.digValue(.source, default: "")
        self.at = container.digValue(.at, default: Date(timeIntervalSince1970: 0))
    }
}

struct DigCrateEntry: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var findID: UUID
    var role: DigUse?
    var plannedPrice: DigMoney?
    var note: String
    var suggestion: DigSuggestion?

    init(id: UUID = UUID(), findID: UUID, role: DigUse? = nil, plannedPrice: DigMoney? = nil, note: String = "", suggestion: DigSuggestion? = nil) {
        self.id = id
        self.findID = findID
        self.role = role
        self.plannedPrice = plannedPrice
        self.note = note
        self.suggestion = suggestion
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = container.digValue(.id, default: UUID())
        self.findID = try container.decode(UUID.self, forKey: .findID)
        let role: String? = container.digOptional(.role)
        self.role = role.flatMap(DigUse.init(rawValue:))
        self.plannedPrice = container.digOptional(.plannedPrice)
        self.note = container.digValue(.note, default: "")
        self.suggestion = container.digOptional(.suggestion)
    }

    var isPendingSuggestion: Bool {
        self.suggestion != nil
    }
}

struct DigCrate: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var purpose: String
    var gigDate: Date?
    var budget: DigMoney?
    var entries: [DigCrateEntry]
    var isArchived: Bool
    var createdBy: DigOrigin
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        purpose: String = "",
        gigDate: Date? = nil,
        budget: DigMoney? = nil,
        entries: [DigCrateEntry] = [],
        createdBy: DigOrigin = .user,
        createdAt: Date
    ) {
        self.id = id
        self.name = name
        self.purpose = purpose
        self.gigDate = gigDate
        self.budget = budget
        self.entries = entries
        self.isArchived = false
        self.createdBy = createdBy
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = container.digValue(.name, default: "")
        self.purpose = container.digValue(.purpose, default: "")
        self.gigDate = container.digOptional(.gigDate)
        self.budget = container.digOptional(.budget)
        self.entries = container.digValue(.entries, default: [])
        self.isArchived = container.digValue(.isArchived, default: false)
        self.createdBy = container.digValue(.createdBy, default: .user)
        let epoch = Date(timeIntervalSince1970: 0)
        self.createdAt = container.digValue(.createdAt, default: epoch)
        self.updatedAt = container.digValue(.updatedAt, default: self.createdAt)
    }

    var acceptedEntries: [DigCrateEntry] {
        self.entries.filter { !$0.isPendingSuggestion }
    }

    var pendingSuggestions: [DigCrateEntry] {
        self.entries.filter(\.isPendingSuggestion)
    }
}

struct DigCaptureCandidate: Hashable, Sendable {
    var subject: DigSubject
    var source: DigSource
    var pageURL: URL?
    var container: DigContainer?
    var positionSeconds: Double?
    var tracklistLine: String?
    var pageContext: String?

    init(
        subject: DigSubject,
        source: DigSource,
        pageURL: URL? = nil,
        container: DigContainer? = nil,
        positionSeconds: Double? = nil,
        tracklistLine: String? = nil,
        pageContext: String? = nil
    ) {
        self.subject = subject
        self.source = source
        self.pageURL = pageURL
        self.container = container
        self.positionSeconds = positionSeconds
        self.tracklistLine = tracklistLine
        self.pageContext = pageContext
    }

    func sighting(via: DigCaptureVia, at date: Date) -> DigSighting {
        DigSighting(
            at: date,
            source: self.source,
            pageURL: self.pageURL,
            container: self.container,
            positionSeconds: self.positionSeconds,
            tracklistLine: self.tracklistLine,
            via: via,
            pageContext: self.pageContext
        )
    }
}

enum DigCaptureResult: Hashable, Sendable {
    case created(UUID)
    case heardAgain(UUID)
    case unchanged(UUID)

    var findID: UUID {
        switch self {
        case let .created(id), let .heardAgain(id), let .unchanged(id): id
        }
    }

    var isNew: Bool {
        if case .created = self {
            return true
        }
        return false
    }
}

struct DigBudgetSummary: Hashable, Sendable {
    struct Total: Hashable, Sendable {
        let currency: String
        let amount: Decimal
    }

    let totals: [Total]
    let budget: DigMoney?
    let unpricedCount: Int

    var remaining: DigMoney? {
        guard let budget, self.totals.count <= 1 else { return nil }
        let planned = self.totals.first
        if let planned, planned.currency != budget.currency {
            return nil
        }
        return DigMoney(amount: budget.amount - (planned?.amount ?? 0), currency: budget.currency)
    }

    var isOver: Bool {
        guard let remaining else { return false }
        return remaining.amount < 0
    }
}

struct DigImportPreview: Hashable, Sendable {
    let file: DiggingMemoryFile
    let newFinds: Int
    let updatedFinds: Int
    let unchangedFinds: Int
    var mergedFinds = 0
    let newCrates: Int
    let updatedCrates: Int
    let unchangedCrates: Int

    var hasChanges: Bool {
        self.newFinds + self.updatedFinds + self.mergedFinds + self.newCrates + self.updatedCrates > 0
    }
}

enum DigExportScope: Hashable, Sendable {
    case all
    case crate(UUID)
    case finds(Set<UUID>)
}

enum DigExportFormat: String, Hashable, Sendable {
    case json
    case csv

    var fileExtension: String {
        self.rawValue
    }
}

enum DigFindFilter: String, CaseIterable, Identifiable, Hashable, Sendable {
    case toRelisten
    case due
    case kept
    case wanted
    case owned
    case liked
    case passed
    case all

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .toRelisten: String(localized: "To relisten")
        case .due: String(localized: "Due")
        case .kept: String(localized: "Kept")
        case .wanted: String(localized: "Wanted")
        case .owned: String(localized: "Owned")
        case .liked: String(localized: "Liked")
        case .passed: String(localized: "Passed")
        case .all: String(localized: "All")
        }
    }

    func matches(_ find: DigFind, at now: Date) -> Bool {
        switch self {
        case .toRelisten: find.verdict == .toRelisten
        case .due: find.isDue(at: now)
        case .kept: find.verdict == .kept
        case .wanted: find.acquisition == .wanted
        case .owned: find.acquisition == .owned
        case .liked: find.liked
        case .passed: find.verdict == .passed
        case .all: true
        }
    }
}
