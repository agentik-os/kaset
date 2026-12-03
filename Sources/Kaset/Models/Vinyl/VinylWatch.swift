import Foundation

struct VinylWatch: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case label
        case artist

        var id: String {
            self.rawValue
        }

        var displayName: String {
            switch self {
            case .label: String(localized: "Label")
            case .artist: String(localized: "Artist")
            }
        }

        var systemImage: String {
            switch self {
            case .label: "building.columns"
            case .artist: "person"
            }
        }
    }

    let kind: Kind
    let discogsID: Int
    var name: String
    var thumbURL: URL?
    var addedAt: Date
    var lastCheckedAt: Date?
    var seenReleaseIDs: Set<Int> = []

    var id: String {
        "\(self.kind.rawValue)-\(self.discogsID)"
    }
}

struct DiscogsEntity: Identifiable, Hashable, Sendable {
    let id: Int
    let kind: VinylWatch.Kind
    let name: String
    let thumbURL: URL?
}

struct WatchedRelease: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let artist: String?
    let label: String?
    let catalogNumber: String?
    let year: Int?
    let format: String?
    let thumbURL: URL?
    let isMaster: Bool
    var isRepress = false
    var isNew = false
    var watchID: String = ""
    var watchName: String = ""

    var pageURL: URL? {
        URL(string: "https://www.discogs.com/\(self.isMaster ? "master" : "release")/\(self.id)")
    }

    var isVinyl: Bool {
        guard let format else { return true }
        let lowered = format.lowercased()
        return ["vinyl", "12\"", "10\"", "7\"", "lp", "ep"].contains { lowered.contains($0) }
            && !lowered.hasPrefix("cd")
            && !lowered.contains("file")
    }

    var normalizedTitle: String {
        self.title
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

enum WatchedReleaseFeed {
    static func mark(_ releases: [WatchedRelease], seen: Set<Int>, isFirstCheck: Bool) -> [WatchedRelease] {
        var earliestYear: [String: Int] = [:]
        for release in releases {
            guard let year = release.year, year > 0 else { continue }
            let key = release.normalizedTitle
            earliestYear[key] = min(earliestYear[key] ?? year, year)
        }
        return releases.map { release in
            var release = release
            if let year = release.year, let first = earliestYear[release.normalizedTitle], year > first {
                release.isRepress = true
            }
            release.isNew = !isFirstCheck && !seen.contains(release.id)
            return release
        }
    }

    static func sorted(_ releases: [WatchedRelease]) -> [WatchedRelease] {
        releases.sorted { lhs, rhs in
            if lhs.isNew != rhs.isNew { return lhs.isNew }
            if (lhs.year ?? 0) != (rhs.year ?? 0) { return (lhs.year ?? 0) > (rhs.year ?? 0) }
            return lhs.id > rhs.id
        }
    }
}
