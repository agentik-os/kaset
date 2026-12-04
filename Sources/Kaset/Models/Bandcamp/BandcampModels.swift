import Foundation

enum BandcampItemKind: String, Hashable, Sendable {
    case album
    case track
    case band
    case label
    case fan

    var isRelease: Bool {
        self == .album || self == .track
    }
}

enum BandcampFormat: Int, CaseIterable, Identifiable, Hashable, Sendable {
    case all = 0
    case vinyl = 2
    case cd = 3
    case cassette = 4

    var id: Int {
        self.rawValue
    }

    var label: String {
        switch self {
        case .all: String(localized: "All formats")
        case .vinyl: String(localized: "Vinyl")
        case .cd: String(localized: "CD")
        case .cassette: String(localized: "Cassette")
        }
    }
}

enum BandcampDiscoverSlice: String, CaseIterable, Identifiable, Hashable, Sendable {
    case top
    case new

    var id: String {
        self.rawValue
    }

    var label: String {
        switch self {
        case .top: String(localized: "Best-selling")
        case .new: String(localized: "New arrivals")
        }
    }
}

struct BandcampItem: Identifiable, Hashable, Sendable {
    let id: String
    let kind: BandcampItemKind
    let title: String
    let artist: String?
    let url: URL
    let artURL: URL?
    let subtitle: String?
    let physicalFormat: String?
    let tralbumKey: String?

    init(
        id: String,
        kind: BandcampItemKind,
        title: String,
        artist: String? = nil,
        url: URL,
        artURL: URL? = nil,
        subtitle: String? = nil,
        physicalFormat: String? = nil,
        tralbumKey: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.artist = artist
        self.url = url
        self.artURL = artURL
        self.subtitle = subtitle
        self.physicalFormat = physicalFormat
        self.tralbumKey = tralbumKey
    }
}

struct BandcampTrack: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
    let trackNumber: Int?
    let duration: TimeInterval
    let streamURL: URL?
    let albumTitle: String?
    let albumURL: URL?
    let artURL: URL?

    var isStreamable: Bool {
        self.streamURL != nil
    }
}

struct BandcampPackage: Identifiable, Hashable, Sendable {
    let id: String
    let typeID: Int?
    let typeName: String
    let title: String?
    let price: Double?
    let currency: String?
    let isSoldOut: Bool

    var isVinyl: Bool {
        if self.typeID == BandcampFormat.vinyl.rawValue {
            return true
        }
        let name = self.typeName.lowercased()
        return name.contains("vinyl") || name.contains(" lp") || name.hasPrefix("lp") || name.contains("12\"")
            || name.contains("7\"") || name.contains("10\"")
    }

    var priceText: String? {
        guard let price, let currency else { return nil }
        return price.formatted(.currency(code: currency))
    }
}

struct BandcampAlbum: Hashable, Sendable {
    let title: String
    let artist: String
    let url: URL
    let artURL: URL?
    let releaseDate: Date?
    let about: String?
    let tags: [String]
    let tracks: [BandcampTrack]
    let packages: [BandcampPackage]
    let bandURL: URL?
    let digitalPriceText: String?
    var itemID: Int64?
    var itemType: String?
    var bandID: Int64?
    var isPurchased = false
    var recommendations: [BandcampRecommendation] = []
    var tagLinks: [BandcampTag] = []
    var crumbs: [String: String] = [:]

    var tralbumKey: String? {
        guard let itemID, let itemType else { return nil }
        return "\(itemType)\(itemID)"
    }
}

struct BandcampFan: Hashable, Sendable {
    let id: Int64
    let username: String?
    let imageID: Int64?

    var profileURL: URL? {
        self.username.flatMap { URL(string: "https://bandcamp.com/\($0)") }
    }
}

enum BandcampLibraryKind: String, CaseIterable, Hashable, Sendable {
    case collection
    case wishlist
    case following
    case followingFans

    var endpoint: String {
        switch self {
        case .collection: "collection_items"
        case .wishlist: "wishlist_items"
        case .following: "following_bands"
        case .followingFans: "following_fans"
        }
    }

    var isFollowList: Bool {
        self == .following || self == .followingFans
    }
}

struct BandcampFanProfile: Hashable, Sendable {
    let fan: BandcampFan
    let name: String
    let url: URL
    let location: String?
    let bio: String?
    let favoriteGenre: String?
    let collectionCount: Int?
    let wishlistCount: Int?
    let followingCount: Int?

    var imageURL: URL? {
        BandcampImage.image(self.fan.imageID, size: 42)
    }
}

struct BandcampLibraryPage: Sendable {
    let items: [BandcampItem]
    let nextToken: String?
}

struct BandcampBand: Hashable, Sendable {
    let name: String
    let url: URL
    let imageURL: URL?
    let location: String?
    let releases: [BandcampItem]
    var bandID: Int64?
    var isLabel = false
}

enum BandcampImage {
    static func art(_ id: Int64?, size: Int = 10) -> URL? {
        guard let id, id > 0 else { return nil }
        return URL(string: "https://f4.bcbits.com/img/a\(String(format: "%010lld", id))_\(size).jpg")
    }

    static func image(_ id: Int64?, size: Int = 10) -> URL? {
        guard let id, id > 0 else { return nil }
        return URL(string: "https://f4.bcbits.com/img/\(String(format: "%010lld", id))_\(size).jpg")
    }
}
