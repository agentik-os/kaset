import Foundation

enum BandcampReleaseOrder: String, CaseIterable, Identifiable, Hashable, Sendable {
    case newest
    case oldest
    case titleAscending
    case titleDescending
    case shuffle

    var id: String {
        self.rawValue
    }

    var label: String {
        switch self {
        case .newest: String(localized: "Newest first")
        case .oldest: String(localized: "Oldest first")
        case .titleAscending: String(localized: "Title A–Z")
        case .titleDescending: String(localized: "Title Z–A")
        case .shuffle: String(localized: "Shuffle")
        }
    }

    var systemImage: String {
        switch self {
        case .newest: "calendar.badge.clock"
        case .oldest: "calendar"
        case .titleAscending: "textformat.abc"
        case .titleDescending: "textformat.abc"
        case .shuffle: "shuffle"
        }
    }
}

enum BandcampReleaseQueue {
    static func ordered(
        _ albums: [(position: Int, album: BandcampAlbum)],
        by order: BandcampReleaseOrder,
        vinylOnly: Bool
    ) -> [BandcampAlbum] {
        let kept = albums.filter { !vinylOnly || $0.album.packages.contains(where: \.isVinyl) }
        switch order {
        case .newest:
            return kept.sorted { Self.isBefore($0, $1, newestFirst: true) }.map(\.album)
        case .oldest:
            return kept.sorted { Self.isBefore($0, $1, newestFirst: false) }.map(\.album)
        case .titleAscending:
            return kept.map(\.album).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .titleDescending:
            return kept.map(\.album).sorted { $0.title.localizedStandardCompare($1.title) == .orderedDescending }
        case .shuffle:
            return kept.map(\.album).shuffled()
        }
    }

    static func tracks(of albums: [BandcampAlbum]) -> [BandcampTrack] {
        var seen = Set<String>()
        return albums.flatMap(\.tracks).filter { track in
            track.isStreamable && seen.insert(track.id).inserted
        }
    }

    private static func isBefore(
        _ lhs: (position: Int, album: BandcampAlbum),
        _ rhs: (position: Int, album: BandcampAlbum),
        newestFirst: Bool
    ) -> Bool {
        switch (lhs.album.releaseDate, rhs.album.releaseDate) {
        case let (left?, right?) where left != right:
            return newestFirst ? left > right : left < right
        case (nil, _?):
            return false
        case (_?, nil):
            return true
        default:
            return newestFirst ? lhs.position < rhs.position : lhs.position > rhs.position
        }
    }
}
