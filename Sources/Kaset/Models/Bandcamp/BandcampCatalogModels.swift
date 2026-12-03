import Foundation

enum BandcampPhysicalFormat: String, Codable, CaseIterable, Hashable, Sendable {
    case vinyl
    case cd
    case cassette
    case other
}

struct BandcampRosterArtist: Codable, Hashable, Sendable {
    let bandID: Int64
    let name: String
    let imageID: Int64?
    let location: String?

    var imageURL: URL? {
        BandcampImage.image(self.imageID, size: 42)
    }
}

struct BandcampBandDetails: Codable, Hashable, Sendable {
    let bandID: Int64
    let name: String
    let url: URL
    let imageID: Int64?
    let location: String?
    let isLabel: Bool
    let roster: [BandcampRosterArtist]
    let entries: [BandcampDiscographyEntry]
    let merchFormats: [Int64: Set<BandcampPhysicalFormat>]
    let fetchedAt: Date
    var shows: [BandcampShow]?

    var imageURL: URL? {
        BandcampImage.image(self.imageID, size: 42)
    }
}

struct BandcampReleaseDetails: Codable, Hashable, Sendable {
    let key: String
    let itemID: Int64
    let isTrack: Bool
    let url: URL
    let title: String
    let artist: String
    let sellerName: String?
    let bandID: Int64
    let artID: Int64?
    let releaseDate: Date?
    let isPreorder: Bool
    let formats: Set<BandcampPhysicalFormat>
    let packageTitles: [String]
    let tags: [BandcampTag]
    let locationTags: [BandcampTag]
    let labelName: String?
    let labelID: Int64?
    let merchSoldOut: Bool
    let featuredTrackID: Int64?
    let fetchedAt: Date

    var artURL: URL? {
        BandcampImage.art(self.artID, size: 5)
    }

    var isDigitalOnly: Bool {
        self.formats.isEmpty
    }

    var tagSlugs: [String] {
        self.tags.map(\.slug)
    }

    func isUpcoming(now: Date) -> Bool {
        self.isPreorder || (self.releaseDate.map { $0 > now } ?? false)
    }

    var badgeText: String? {
        if self.formats.contains(.vinyl) {
            return BandcampFormat.vinyl.label
        }
        if self.formats.contains(.cassette) {
            return BandcampFormat.cassette.label
        }
        if self.formats.contains(.cd) {
            return BandcampFormat.cd.label
        }
        return nil
    }
}

extension BandcampTag: Codable {
    private enum CodingKeys: String, CodingKey {
        case name
        case slug
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            name: container.decode(String.self, forKey: .name),
            slug: container.decode(String.self, forKey: .slug)
        )
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(self.name, forKey: .name)
        try container.encode(self.slug, forKey: .slug)
    }
}

extension BandcampDiscographyEntry: Codable {
    private enum CodingKeys: String, CodingKey {
        case itemID
        case isTrack
        case title
        case artist
        case bandID
        case artID
        case releaseDate
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            itemID: container.decode(Int64.self, forKey: .itemID),
            isTrack: container.decode(Bool.self, forKey: .isTrack),
            title: container.decode(String.self, forKey: .title),
            artist: container.decode(String.self, forKey: .artist),
            bandID: container.decode(Int64.self, forKey: .bandID),
            artID: container.decodeIfPresent(Int64.self, forKey: .artID),
            releaseDate: container.decodeIfPresent(Date.self, forKey: .releaseDate)
        )
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(self.itemID, forKey: .itemID)
        try container.encode(self.isTrack, forKey: .isTrack)
        try container.encode(self.title, forKey: .title)
        try container.encode(self.artist, forKey: .artist)
        try container.encode(self.bandID, forKey: .bandID)
        try container.encodeIfPresent(self.artID, forKey: .artID)
        try container.encodeIfPresent(self.releaseDate, forKey: .releaseDate)
    }
}
