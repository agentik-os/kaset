import Foundation

struct BandcampTag: Identifiable, Hashable, Sendable {
    let name: String
    let slug: String

    var id: String {
        self.slug
    }
}

struct BandcampDiscographyEntry: Hashable, Sendable {
    let itemID: Int64
    let isTrack: Bool
    let title: String
    let artist: String
    let bandID: Int64
    let artID: Int64?
    let releaseDate: Date?

    var tralbumType: String {
        self.isTrack ? "t" : "a"
    }

    var key: String {
        "\(self.tralbumType)\(self.itemID)"
    }
}

struct BandcampTralbumSummary: Hashable, Sendable {
    let url: URL
    let title: String?
    let releaseDate: Date?
    let isPreorder: Bool
}

struct BandcampFollowRelease: Identifiable, Hashable, Sendable {
    let item: BandcampItem
    let releaseDate: Date?
    let isPreorder: Bool
    let sourceName: String

    var id: String {
        self.item.tralbumKey ?? self.item.id
    }
}
