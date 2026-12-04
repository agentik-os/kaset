import Foundation

enum SceneSimilarKind: String, Hashable, Sendable {
    case artist
    case label
}

enum SceneSimilarReason: Hashable, Sendable {
    case sharedRoster(count: Int, names: [String])
    case coRelease(title: String)
    case recommendationOverlap(count: Int)
    case sharedScene(text: String)
    case labelMate(label: String)
    case relatedOn(source: SceneSource)
    case sharedLabels(names: [String])

    var weight: Double {
        switch self {
        case let .sharedRoster(count, _): Double(count)
        case .coRelease: 1.2
        case let .recommendationOverlap(count): 0.5 * Double(count)
        case .sharedScene: 1.0
        case .labelMate: 0.4
        case .relatedOn: 0.5
        case let .sharedLabels(names): 0.6 * Double(names.count)
        }
    }

    var text: String {
        switch self {
        case let .sharedRoster(count, names):
            let list = names.prefix(3).joined(separator: ", ")
            return String(localized: "Shared roster: \(count) artists (\(list))")
        case let .coRelease(title):
            return String(localized: "Co-release: \(title)")
        case let .recommendationOverlap(count):
            return String(localized: "Fans also bought it in \(count) Bandcamp recommendations")
        case let .sharedScene(text):
            return text
        case let .labelMate(label):
            return String(localized: "Label mate on \(label)")
        case let .relatedOn(source):
            return String(localized: "\(source.displayName) lists as related")
        case let .sharedLabels(names):
            return String(localized: "Also released on \(names.prefix(3).joined(separator: ", "))")
        }
    }
}

struct SceneSimilarItem: Hashable, Sendable, Identifiable {
    let kind: SceneSimilarKind
    var name: String
    var bandcampURL: URL?
    var artworkURL: URL?
    var discogsID: Int?
    var raSlug: String?
    var reasons: [SceneSimilarReason]
    var upcoming: [SceneEvent] = []

    var id: String {
        "\(self.kind.rawValue):\(SceneIdentity.key(for: self.name))"
    }

    var score: Double {
        self.reasons.reduce(0) { $0 + $1.weight }
    }

    var oneLine: String {
        guard let first = self.reasons.max(by: { $0.weight < $1.weight }) else { return "" }
        let extra = self.reasons.count - 1
        return extra > 0 ? String(localized: "\(first.text) · +\(extra) more") : first.text
    }

    var artistRef: SceneArtistRef {
        SceneArtistRef(name: self.name, raSlug: self.raSlug, discogsID: self.kind == .artist ? self.discogsID : nil, bandcampURL: self.bandcampURL)
    }

    var labelRef: SceneLabelRef {
        SceneLabelRef(name: self.name, discogsID: self.kind == .label ? self.discogsID : nil, bandcampURL: self.bandcampURL)
    }
}

struct SceneSimilarInput: Sendable {
    var subjectName: String
    var subjectIsLabel: Bool
    var recommendations: [BandcampSimilarSeller] = []
    var roster: [String] = []
    var rosterLabels: [String: [String]] = [:]
    var subjectReleases: [DiscogsSceneRelease] = []
    var labelmates: [String: [String]] = [:]
    var proximities: [SceneProximity] = []
    var related: [SceneArtistRef] = []
    var relatedSource: SceneSource = .residentAdvisor
    var neighbourLabels: [String: [String]] = [:]
}

struct SceneSimilarResult: Hashable, Sendable {
    var labels: [SceneSimilarItem]
    var artists: [SceneSimilarItem]
    var usesDiscogs = false
}

enum SceneSimilarityEngine {
    static let limit = 12

    static func similar(_ input: SceneSimilarInput) -> SceneSimilarResult {
        var builder = SceneSimilarBuilder(input: input)
        builder.addRecommendations()
        builder.addSharedRosters(input.rosterLabels, excluding: [])
        let ownLabels = Set(input.subjectReleases.flatMap(\.labels).map(SceneIdentity.key(for:)))
        builder.addSharedRosters(input.neighbourLabels, excluding: ownLabels)
        builder.addCoReleases()
        for (label, mates) in input.labelmates {
            for mate in Set(mates) {
                builder.addArtist(SceneArtistRef(name: mate), .labelMate(label: label))
            }
        }
        for proximity in input.proximities {
            builder.addArtist(proximity.candidate, .sharedScene(text: SceneProximityEngine.reason(for: proximity)))
        }
        for ref in input.related {
            builder.addArtist(ref, .relatedOn(source: input.relatedSource))
        }
        let rankedLabels = builder.labels.values.sorted(by: Self.order)
        let rankedArtists = builder.artists.values.filter(Self.hasStrongReason).sorted(by: Self.order)
        return SceneSimilarResult(
            labels: Array(rankedLabels.prefix(Self.limit)),
            artists: Array(rankedArtists.prefix(Self.limit))
        )
    }

    static func hasStrongReason(_ item: SceneSimilarItem) -> Bool {
        item.reasons.count > 1 || item.reasons.contains { reason in
            if case .labelMate = reason {
                return false
            }
            return true
        }
    }

    static func labelShowcases(label: String, events: [SceneEvent], today: SceneDay) -> [SceneEvent] {
        let key = SceneIdentity.key(for: label)
        guard key.count >= 3 else { return [] }
        return events.filter { event in
            guard event.isUpcoming(today: today) else { return false }
            let title = SceneIdentity.normalize(event.title)
            let inTitle = " \(title) ".contains(" \(key) ")
            return inTitle || event.promoters.contains { SceneIdentity.sameName($0.name, label) }
        }.sorted { ($0.day ?? today) < ($1.day ?? today) }
    }

    private static func order(_ lhs: SceneSimilarItem, _ rhs: SceneSimilarItem) -> Bool {
        lhs.score != rhs.score ? lhs.score > rhs.score : lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}

struct SceneSimilarBuilder {
    let input: SceneSimilarInput
    let subjectKey: String
    let rosterKeys: Set<String>
    var labels: [String: SceneSimilarItem] = [:]
    var artists: [String: SceneSimilarItem] = [:]

    init(input: SceneSimilarInput) {
        self.input = input
        self.subjectKey = SceneIdentity.key(for: input.subjectName)
        self.rosterKeys = Set(input.roster.map(SceneIdentity.key(for:)))
    }

    mutating func addLabel(_ name: String, _ reason: SceneSimilarReason, url: URL? = nil, art: URL? = nil) {
        let key = SceneIdentity.key(for: name)
        guard !key.isEmpty, key != self.subjectKey, !DiscogsSceneParser.isVarious(name) else { return }
        var item = self.labels[key] ?? SceneSimilarItem(kind: .label, name: name, bandcampURL: url, artworkURL: art, reasons: [])
        item.bandcampURL = item.bandcampURL ?? url
        item.artworkURL = item.artworkURL ?? art
        if !item.reasons.contains(reason) {
            item.reasons.append(reason)
        }
        self.labels[key] = item
    }

    mutating func addArtist(_ ref: SceneArtistRef, _ reason: SceneSimilarReason, art: URL? = nil) {
        let key = ref.key
        let isOwnRoster = self.input.subjectIsLabel && self.rosterKeys.contains(key)
        guard !key.isEmpty, key != self.subjectKey, !isOwnRoster, !DiscogsSceneParser.isVarious(ref.name) else { return }
        var item = self.artists[key] ?? SceneSimilarItem(kind: .artist, name: ref.name, bandcampURL: ref.bandcampURL, artworkURL: art, reasons: [])
        item.bandcampURL = item.bandcampURL ?? ref.bandcampURL
        item.artworkURL = item.artworkURL ?? art
        item.raSlug = item.raSlug ?? ref.raSlug
        item.discogsID = item.discogsID ?? ref.discogsID
        if !item.reasons.contains(reason) {
            item.reasons.append(reason)
        }
        self.artists[key] = item
    }

    mutating func addRecommendations() {
        for seller in self.input.recommendations {
            let reason = SceneSimilarReason.recommendationOverlap(count: max(1, seller.occurrences))
            if seller.item.kind == .label {
                self.addLabel(seller.item.title, reason, url: seller.item.url, art: seller.item.artURL)
            } else {
                self.addArtist(SceneArtistRef(name: seller.item.title, bandcampURL: seller.item.url), reason, art: seller.item.artURL)
            }
        }
    }

    mutating func addSharedRosters(_ labelsByArtist: [String: [String]], excluding excluded: Set<String>) {
        var tally: [String: SceneLabelTally] = [:]
        for (artist, artistLabels) in labelsByArtist {
            for label in Set(artistLabels.map(DiscogsSceneParser.cleanName)) {
                let key = SceneIdentity.key(for: label)
                guard !key.isEmpty, !excluded.contains(key) else { continue }
                tally[key, default: SceneLabelTally(name: label)].artists.insert(artist)
            }
        }
        for entry in tally.values where entry.artists.count >= 2 {
            self.addLabel(entry.name, .sharedRoster(count: entry.artists.count, names: entry.artists.sorted()))
        }
    }

    mutating func addCoReleases() {
        let subject = self.input.subjectName
        for release in self.input.subjectReleases {
            let credited = release.creditedArtists
            guard credited.count >= 2, credited.contains(where: { SceneIdentity.sameName($0, subject) }) else { continue }
            for name in credited where !SceneIdentity.sameName(name, subject) {
                self.addArtist(SceneArtistRef(name: name), .coRelease(title: release.title))
            }
        }
    }
}

struct SceneLabelTally {
    let name: String
    var artists: Set<String> = []
}
