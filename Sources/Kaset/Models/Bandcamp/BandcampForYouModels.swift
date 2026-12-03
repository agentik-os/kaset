import Foundation

enum BandcampForYouKey {
    static func url(_ url: URL) -> String {
        let host = url.host()?.lowercased() ?? ""
        let path = url.path().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return path.isEmpty ? host : "\(host)/\(path)"
    }

    static func heardAlias(_ url: URL) -> String {
        let host = url.host()?.lowercased() ?? ""
        let path = url.path().trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        return "u:\(host)/\(path)"
    }
}

enum BandcampForYouSeedSource: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case purchases
    case wishlist
    case followed

    var id: String {
        self.rawValue
    }

    var label: String {
        switch self {
        case .purchases: String(localized: "Purchases")
        case .wishlist: String(localized: "Wishlist")
        case .followed: String(localized: "Artists & labels you follow")
        }
    }

    var libraryKind: BandcampLibraryKind {
        switch self {
        case .purchases: .collection
        case .wishlist: .wishlist
        case .followed: .following
        }
    }
}

struct BandcampForYouRecordSeed: Codable, Hashable, Sendable {
    var url: URL
    var title: String
    var artist: String?
    var artURL: URL?
    var tralbumKey: String?

    init(url: URL, title: String, artist: String? = nil, artURL: URL? = nil, tralbumKey: String? = nil) {
        self.url = url
        self.title = title
        self.artist = artist
        self.artURL = artURL
        self.tralbumKey = tralbumKey
    }

    init(item: BandcampItem) {
        self.init(url: item.url, title: item.title, artist: item.artist, artURL: item.artURL, tralbumKey: item.tralbumKey)
    }

    var item: BandcampItem {
        BandcampItem(
            id: "seed-\(self.tralbumKey ?? self.url.absoluteString)",
            kind: self.tralbumKey?.hasPrefix("t") == true ? .track : .album,
            title: self.title,
            artist: self.artist,
            url: self.url,
            artURL: self.artURL,
            tralbumKey: self.tralbumKey
        )
    }
}

enum BandcampForYouMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case mix
    case deepen
    case backInTime
    case detour

    var id: String {
        self.rawValue
    }

    var label: String {
        switch self {
        case .mix: String(localized: "Mix")
        case .deepen: String(localized: "Deepen")
        case .backInTime: String(localized: "Back in time")
        case .detour: String(localized: "Detour")
        }
    }

    var symbol: String {
        switch self {
        case .mix: "sparkles"
        case .deepen: "arrow.down.circle"
        case .backInTime: "clock.arrow.circlepath"
        case .detour: "arrow.triangle.turn.up.right.diamond"
        }
    }
}

enum BandcampForYouRange: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case latest
    case mixed
    case wholeCollection

    var id: String {
        self.rawValue
    }

    var label: String {
        switch self {
        case .latest: String(localized: "Latest records")
        case .mixed: String(localized: "Mixed")
        case .wholeCollection: String(localized: "Whole collection")
        }
    }

    var libraryCount: Int {
        self == .wholeCollection ? 200 : 40
    }
}

enum BandcampForYouFreshness: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case any
    case lastYear
    case last3Months

    var id: String {
        self.rawValue
    }

    var label: String {
        switch self {
        case .any: String(localized: "Any time")
        case .lastYear: String(localized: "Last year")
        case .last3Months: String(localized: "Last 3 months")
        }
    }

    func cutoff(now: Date) -> Date? {
        switch self {
        case .any: nil
        case .lastYear: now.addingTimeInterval(-365 * 86400)
        case .last3Months: now.addingTimeInterval(-92 * 86400)
        }
    }
}

enum BandcampForYouFilterChip: String, CaseIterable, Identifiable, Hashable, Sendable {
    case vinylOnly
    case hideHeard
    case newNamesOnly
    case freshness
    case range
    case showOwned
    case showWishlisted

    var id: String {
        self.rawValue
    }
}

struct BandcampForYouOptions: Codable, Equatable, Sendable {
    var sources: [BandcampForYouSeedSource] = [.purchases, .wishlist]
    var record: BandcampForYouRecordSeed?
    var mode: BandcampForYouMode = .mix
    var range: BandcampForYouRange = .latest
    var vinylOnly = false
    var hideOwned = true
    var hideWishlisted = true
    var hideHeard = false
    var newNamesOnly = false
    var freshness: BandcampForYouFreshness = .any
    var showsFanComments = true
    var shuffleSeed: UInt64 = 0

    init() {}

    private enum CodingKeys: String, CodingKey {
        case sources
        case record
        case mode
        case range
        case vinylOnly
        case hideOwned
        case hideWishlisted
        case hideHeard
        case newNamesOnly
        case freshness
        case showsFanComments
        case shuffleSeed
    }

    init(from decoder: Decoder) throws {
        let defaults = BandcampForYouOptions()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let raw = try? container.decodeIfPresent([String].self, forKey: .sources) {
            var seen = Set<BandcampForYouSeedSource>()
            self.sources = raw.compactMap(BandcampForYouSeedSource.init(rawValue:)).filter { seen.insert($0).inserted }
        } else {
            self.sources = defaults.sources
        }
        self.record = try? container.decodeIfPresent(BandcampForYouRecordSeed.self, forKey: .record)
        self.mode = Self.decodeEnum(container, .mode) ?? defaults.mode
        self.range = Self.decodeEnum(container, .range) ?? defaults.range
        self.freshness = Self.decodeEnum(container, .freshness) ?? defaults.freshness
        self.vinylOnly = (try? container.decodeIfPresent(Bool.self, forKey: .vinylOnly)) ?? defaults.vinylOnly
        self.hideOwned = (try? container.decodeIfPresent(Bool.self, forKey: .hideOwned)) ?? defaults.hideOwned
        self.hideWishlisted = (try? container.decodeIfPresent(Bool.self, forKey: .hideWishlisted)) ?? defaults.hideWishlisted
        self.hideHeard = (try? container.decodeIfPresent(Bool.self, forKey: .hideHeard)) ?? defaults.hideHeard
        self.newNamesOnly = (try? container.decodeIfPresent(Bool.self, forKey: .newNamesOnly)) ?? defaults.newNamesOnly
        self.showsFanComments = (try? container.decodeIfPresent(Bool.self, forKey: .showsFanComments))
            ?? defaults.showsFanComments
        self.shuffleSeed = (try? container.decodeIfPresent(UInt64.self, forKey: .shuffleSeed)) ?? defaults.shuffleSeed
    }

    private static func decodeEnum<Value: RawRepresentable>(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Value? where Value.RawValue == String {
        (try? container.decodeIfPresent(String.self, forKey: key)).flatMap { $0 }.flatMap(Value.init(rawValue:))
    }

    var isDefault: Bool {
        var copy = self
        copy.shuffleSeed = 0
        return copy == BandcampForYouOptions()
    }

    var seedKey: String {
        let sources = self.sources.map(\.rawValue).sorted().joined(separator: "+")
        return "\(sources)|\(self.range.rawValue)|\(self.record?.url.absoluteString ?? "")"
    }

    var activeFilterChips: [BandcampForYouFilterChip] {
        var chips: [BandcampForYouFilterChip] = []
        if self.vinylOnly {
            chips.append(.vinylOnly)
        }
        if self.hideHeard {
            chips.append(.hideHeard)
        }
        if self.newNamesOnly {
            chips.append(.newNamesOnly)
        }
        if self.freshness != .any {
            chips.append(.freshness)
        }
        if self.range != .latest {
            chips.append(.range)
        }
        if !self.hideOwned {
            chips.append(.showOwned)
        }
        if !self.hideWishlisted {
            chips.append(.showWishlisted)
        }
        return chips
    }

    func label(for chip: BandcampForYouFilterChip) -> String {
        switch chip {
        case .vinylOnly: String(localized: "Vinyl only")
        case .hideHeard: String(localized: "Hide what I've heard")
        case .newNamesOnly: String(localized: "New names only")
        case .freshness: self.freshness.label
        case .range: self.range.label
        case .showOwned: String(localized: "Showing what I own")
        case .showWishlisted: String(localized: "Showing my wishlist")
        }
    }

    mutating func clear(_ chip: BandcampForYouFilterChip) {
        let defaults = BandcampForYouOptions()
        switch chip {
        case .vinylOnly: self.vinylOnly = defaults.vinylOnly
        case .hideHeard: self.hideHeard = defaults.hideHeard
        case .newNamesOnly: self.newNamesOnly = defaults.newNamesOnly
        case .freshness: self.freshness = defaults.freshness
        case .range: self.range = defaults.range
        case .showOwned: self.hideOwned = defaults.hideOwned
        case .showWishlisted: self.hideWishlisted = defaults.hideWishlisted
        }
    }

    var sourcesSummary: String {
        if let record {
            return record.title
        }
        let names = BandcampForYouSeedSource.allCases.filter(self.sources.contains).map(\.label)
        return names.isEmpty ? BandcampForYouSeedSource.purchases.label : names.joined(separator: " + ")
    }

    var effectiveSources: [BandcampForYouSeedSource] {
        self.sources.isEmpty ? [.purchases] : self.sources
    }
}

struct BandcampForYouTag: Identifiable, Hashable, Codable, Sendable {
    let name: String
    let slug: String
    let isLocation: Bool

    var id: String {
        self.slug
    }

    var bandcampTag: BandcampTag {
        BandcampTag(name: self.name, slug: self.slug)
    }
}

struct BandcampTralbumDetails: Hashable, Sendable {
    let key: String
    let url: URL
    let title: String
    let artist: String
    let sellerName: String?
    let bandID: Int64
    let label: String?
    let releaseDate: Date?
    let isPreorder: Bool
    let tags: [BandcampForYouTag]
    let vinylTitles: [String]
    let merchSoldOut: Bool
    var featured: BandcampTrack?
    let artURL: URL?
    var fetchedAt: Date

    var isVinyl: Bool {
        !self.vinylTitles.isEmpty
    }
}

enum BandcampForYouSourceKind: Hashable, Codable, Sendable {
    case alsoBought(seedTitle: String, seedURL: URL)
    case discover(tag: BandcampForYouTag?, slice: String)
    case discography(artist: String, bandURL: URL?)

    var text: String {
        switch self {
        case let .alsoBought(seedTitle, _):
            String(localized: "Bandcamp “If you like” on \(seedTitle)")
        case let .discover(tag, _):
            Self.discoverText(tag?.name ?? String(localized: "Discover"))
        case let .discography(artist, _):
            String(localized: "Bandcamp discography of \(artist)")
        }
    }

    private static func discoverText(_ name: String) -> String {
        String(localized: "Bandcamp Discover · \(name)")
    }

    var route: BandcampRoute? {
        switch self {
        case let .alsoBought(_, seedURL):
            .album(seedURL)
        case let .discover(tag, _):
            tag.map { .tag($0.bandcampTag) }
        case let .discography(_, bandURL):
            bandURL.map { .band($0) }
        }
    }

    var url: URL? {
        switch self {
        case let .alsoBought(_, seedURL):
            seedURL
        case let .discover(tag, _):
            URL(string: "https://bandcamp.com/discover/\(tag?.slug ?? "")")
        case let .discography(_, bandURL):
            bandURL
        }
    }
}

enum BandcampForYouReason: Hashable, Codable, Sendable {
    case alsoBought(seedTitle: String, fans: Int?)
    case consensus(count: Int, seedTitles: [String])
    case deeper(viaTitle: String, fans: Int?)
    case backCatalogue(artist: String, year: String, nextTo: String)
    case detour(tag: String, nextToTag: String)
    case newRelease(tag: String, date: Date?)
    case fanQuote(text: String, author: String?)

    var symbol: String {
        switch self {
        case .alsoBought: "person.2.fill"
        case .consensus: "checkmark.seal.fill"
        case .deeper: "arrow.down.circle.fill"
        case .backCatalogue: "clock.arrow.circlepath"
        case .detour: "arrow.triangle.turn.up.right.diamond.fill"
        case .newRelease: "sparkles"
        case .fanQuote: "quote.opening"
        }
    }

    var short: String {
        switch self {
        case let .alsoBought(seedTitle, fans):
            if let fans {
                return String(localized: "\(fans) fans who own \(seedTitle) also bought this")
            }
            return String(localized: "Fans who own \(seedTitle) also bought this")
        case let .consensus(count, _):
            return String(localized: "Recommended by \(count) of your records")
        case let .deeper(viaTitle, _):
            return String(localized: "Fans of \(viaTitle) also bought this, a less-known pick")
        case let .backCatalogue(artist, year, nextTo):
            return String(localized: "Earlier work by \(artist) (\(year)), next to \(nextTo) in your picks")
        case let .detour(tag, nextToTag):
            return String(localized: "Tagged \(tag), a tag that keeps coming up next to your \(nextToTag) records")
        case let .newRelease(tag, date):
            if let date {
                let relative = date.formatted(.relative(presentation: .named))
                return String(localized: "New in \(tag) on Bandcamp, released \(relative)")
            }
            return String(localized: "New in \(tag) on Bandcamp")
        case let .fanQuote(text, author):
            return author.map { "“\(text)” — \($0)" } ?? "“\(text)”"
        }
    }

    var full: String {
        switch self {
        case let .consensus(count, seedTitles) where !seedTitles.isEmpty:
            let titles = seedTitles.formatted(.list(type: .and))
            return String(localized: "Recommended by \(count) of your records: \(titles)")
        case let .deeper(viaTitle, fans?):
            return String(localized: "Fans of \(viaTitle) also bought this, a less-known pick (\(fans) fans)")
        default:
            return self.short
        }
    }

    var isQuote: Bool {
        if case .fanQuote = self {
            return true
        }
        return false
    }
}

enum BandcampForYouSeedOrigin: String, Codable, Hashable, Sendable {
    case purchases
    case wishlist
    case followed
    case record
}

struct BandcampForYouSeed: Identifiable, Hashable, Sendable {
    let item: BandcampItem
    let origin: BandcampForYouSeedOrigin
    var followedName: String?

    var id: String {
        self.key
    }

    var key: String {
        self.item.tralbumKey ?? BandcampForYouKey.url(self.item.url)
    }

    var sectionTitle: String {
        switch self.origin {
        case .purchases, .record:
            String(localized: "Because you bought \(self.item.title)")
        case .wishlist:
            String(localized: "Because you wishlisted \(self.item.title)")
        case .followed:
            String(localized: "Because you follow \(self.followedName ?? self.item.artist ?? self.item.title)")
        }
    }
}

struct BandcampForYouPick: Identifiable, Hashable, Sendable {
    static let previewLifetime: TimeInterval = 6 * 3600

    let id: String
    var item: BandcampItem
    var artistID: String?
    var preview: BandcampTrack?
    var supportersCount: Int?
    var seedKeys: [String] = []
    var reasons: [BandcampForYouReason]
    var source: BandcampForYouSourceKind
    var score: Double = 0
    var previewFetchedAt: Date
    var occurrences = 1
    var averagePosition: Double = 0
    var hop = 0
    var releaseDate: Date?
    var isPreorder = false
    var isVinyl = false
    var label: String?
    var tags: [BandcampForYouTag] = []
    var hasDetails = false
    var resolvedURL: URL?
    var sellerName: String?

    var primaryReason: BandcampForYouReason? {
        self.reasons.first { !$0.isQuote } ?? self.reasons.first
    }

    var quote: BandcampForYouReason? {
        self.reasons.first(where: \.isQuote)
    }

    var bandRoot: URL {
        BandcampClient.bandRoot(of: self.resolvedURL ?? self.item.url)
    }

    var urlKeys: Set<String> {
        Set([self.item.url, self.resolvedURL].compactMap(\.self).map(BandcampForYouKey.url))
    }

    var heardAliases: Set<String> {
        Set([self.item.url, self.resolvedURL].compactMap(\.self).map(BandcampForYouKey.heardAlias))
    }

    var sellerTitle: String {
        if let sellerName, !sellerName.isEmpty {
            return sellerName
        }
        let host = self.bandRoot.host()?.lowercased() ?? ""
        if host.hasSuffix(".bandcamp.com") {
            return BandcampRecommendationsParser.prettySubdomain(host)
        }
        return host.isEmpty ? (self.item.artist ?? self.item.title) : host
    }

    var year: String? {
        self.releaseDate.map { String(Calendar(identifier: .gregorian).component(.year, from: $0)) }
    }

    func playablePreview(now: Date = .now) -> BandcampTrack? {
        guard now.timeIntervalSince(self.previewFetchedAt) < Self.previewLifetime else { return nil }
        return self.preview
    }

    var displayItem: BandcampItem {
        let subtitleParts: [String?] = [
            self.isPreorder ? String(localized: "Pre-order") : nil,
            self.year,
            self.label,
        ]
        let subtitle = subtitleParts.compactMap(\.self).joined(separator: " · ")
        return BandcampItem(
            id: "fy-\(self.id)",
            kind: self.item.kind,
            title: self.item.title,
            artist: self.item.artist,
            url: self.item.url,
            artURL: self.item.artURL,
            subtitle: subtitle.isEmpty ? nil : subtitle,
            physicalFormat: self.isVinyl ? String(localized: "Vinyl") : nil,
            tralbumKey: self.item.tralbumKey
        )
    }

    func applying(_ details: BandcampTralbumDetails) -> BandcampForYouPick {
        var copy = self
        copy.hasDetails = true
        copy.releaseDate = details.releaseDate ?? copy.releaseDate
        copy.isPreorder = details.isPreorder || copy.isPreorder
        copy.isVinyl = details.isVinyl || copy.isVinyl
        copy.label = details.label ?? copy.label
        copy.tags = details.tags.isEmpty ? copy.tags : details.tags
        copy.resolvedURL = details.url
        copy.sellerName = details.sellerName ?? copy.sellerName
        if copy.artistID == nil {
            copy.artistID = String(details.bandID)
        }
        if copy.preview == nil, let featured = details.featured {
            copy.preview = featured
            copy.previewFetchedAt = details.fetchedAt
        }
        return copy
    }
}

enum BandcampForYouSectionKind: Hashable, Sendable {
    case because(seedKey: String)
    case deeper
    case backInTime
    case detour(slug: String)
    case newForYou
    case morePicks

    var isLazy: Bool {
        switch self {
        case .deeper, .backInTime, .detour, .newForYou: true
        case .because, .morePicks: false
        }
    }
}

enum BandcampForYouSectionState: Hashable, Sendable {
    case idle
    case loading
    case ready
    case empty
}

struct BandcampForYouSection: Identifiable, Hashable, Sendable {
    let kind: BandcampForYouSectionKind
    var title: String
    var subtitle: String?
    var picks: [BandcampForYouPick]
    var state: BandcampForYouSectionState
    var seed: BandcampForYouSeed?

    var id: String {
        switch self.kind {
        case let .because(seedKey): "because-\(seedKey)"
        case .deeper: "deeper"
        case .backInTime: "back"
        case let .detour(slug): "detour-\(slug)"
        case .newForYou: "new"
        case .morePicks: "more"
        }
    }
}

enum BandcampForYouHideScope: String, Codable, Hashable, Sendable {
    case release
    case artist
}

struct BandcampForYouHiddenEntry: Hashable, Sendable {
    let scope: BandcampForYouHideScope
    let value: String

    var storageKey: String {
        self.scope == .release ? "r:\(self.value)" : "b:\(self.value)"
    }

    init(scope: BandcampForYouHideScope, value: String) {
        self.scope = scope
        self.value = value
    }

    init?(storageKey: String) {
        if storageKey.hasPrefix("r:") {
            self.init(scope: .release, value: String(storageKey.dropFirst(2)))
        } else if storageKey.hasPrefix("b:") {
            self.init(scope: .artist, value: String(storageKey.dropFirst(2)))
        } else {
            return nil
        }
    }
}
