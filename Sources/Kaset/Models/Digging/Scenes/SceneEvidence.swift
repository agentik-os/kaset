import Foundation

enum SceneEvidenceKind: String, Codable, Hashable, Sendable {
    case performs
    case aliasOf
    case memberOf
    case releasedOn
    case relatedOnSource
    case coRelease
    case sharedRoster
    case recommendedTogether
}

struct SceneEvidence: Codable, Hashable, Sendable, Identifiable {
    let kind: SceneEvidenceKind
    let subject: String
    let object: String
    let detail: String?
    let source: SceneSource
    let sourceURL: URL?
    let fetchedAt: Date
    let assertedDay: SceneDay?
    let datePrecision: SceneDatePrecision?

    init(
        kind: SceneEvidenceKind,
        subject: String,
        object: String,
        detail: String? = nil,
        source: SceneSource,
        sourceURL: URL?,
        fetchedAt: Date,
        assertedDay: SceneDay? = nil,
        datePrecision: SceneDatePrecision? = nil
    ) {
        self.kind = kind
        self.subject = subject
        self.object = object
        self.detail = detail
        self.source = source
        self.sourceURL = sourceURL
        self.fetchedAt = fetchedAt
        self.assertedDay = assertedDay
        self.datePrecision = datePrecision
    }

    var id: String {
        [self.kind.rawValue, self.subject, self.object, self.detail ?? "", self.source.rawValue].joined(separator: "|")
    }

    var text: String {
        switch self.kind {
        case .performs:
            if let detail {
                return String(localized: "\(self.subject) plays \(self.object) (\(detail))")
            }
            return String(localized: "\(self.subject) plays \(self.object)")
        case .aliasOf:
            return String(localized: "\(self.subject) also records as \(self.object)")
        case .memberOf:
            return String(localized: "\(self.subject) is part of \(self.object)")
        case .releasedOn:
            return String(localized: "\(self.subject) released on \(self.object)")
        case .relatedOnSource:
            return String(localized: "\(self.source.displayName) lists \(self.object) as related to \(self.subject)")
        case .coRelease:
            return String(localized: "\(self.subject) and \(self.object) share a release")
        case .sharedRoster:
            return String(localized: "\(self.subject) and \(self.object) share artists")
        case .recommendedTogether:
            return String(localized: "Fans of \(self.subject) also buy \(self.object)")
        }
    }
}

enum SceneContextKind: String, Codable, CaseIterable, Hashable, Sendable {
    case b2b
    case adjacentSlot
    case sameRoomNight
    case labelShowcase
    case sharedLabel
    case clubNight
    case festivalStageDay
    case festivalEdition
    case sourceRelated

    var baseWeight: Double {
        switch self {
        case .b2b: 1.0
        case .adjacentSlot: 0.8
        case .sameRoomNight: 0.6
        case .labelShowcase: 0.6
        case .sharedLabel: 0.4
        case .clubNight: 0.5
        case .festivalStageDay: 0.2
        case .festivalEdition: 0.05
        case .sourceRelated: 0.3
        }
    }

    var isFestivalOnly: Bool {
        self == .festivalStageDay || self == .festivalEdition
    }

    var countsAsIndependent: Bool {
        self != .sourceRelated
    }
}

struct SceneContext: Hashable, Sendable, Identifiable {
    let id: String
    let kind: SceneContextKind
    let members: Set<String>
    let refs: [SceneArtistRef]
    let size: Int
    let independenceKey: String
    let day: SceneDay?
    let title: String
    let place: String?
    let source: SceneSource
    let sourceURL: URL?
    let eventID: String?

    var weight: Double {
        self.kind.baseWeight * SceneProximityEngine.sizeFactor(self.size)
    }
}

struct SceneContextHit: Hashable, Sendable {
    let context: SceneContext
    let weight: Double
}

struct SceneProximity: Hashable, Sendable, Identifiable {
    let candidate: SceneArtistRef
    let score: Double
    let independentContexts: Int
    let topContexts: [SceneContextHit]
    let latestDay: SceneDay?
    let seedNames: [String]

    var id: String {
        self.candidate.key
    }
}

enum SceneSeedOrigin: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case bandcampFollowing
    case bandcampPurchases
    case bandcampWishlist
    case diggingMemory
    case ytmLibrary
    case ytmHistory
    case ytSubscriptions

    var id: String {
        self.rawValue
    }

    var weight: Double {
        switch self {
        case .bandcampFollowing, .ytmLibrary: 1.0
        case .bandcampPurchases: 0.9
        case .diggingMemory: 0.8
        case .bandcampWishlist: 0.7
        case .ytSubscriptions: 0.6
        case .ytmHistory: 0.5
        }
    }

    var displayName: String {
        switch self {
        case .bandcampFollowing: String(localized: "Bandcamp following")
        case .bandcampPurchases: String(localized: "Bandcamp purchases")
        case .bandcampWishlist: String(localized: "Bandcamp wishlist")
        case .diggingMemory: String(localized: "Your finds")
        case .ytmLibrary: String(localized: "YouTube Music library")
        case .ytmHistory: String(localized: "YouTube Music history")
        case .ytSubscriptions: String(localized: "YouTube subscriptions")
        }
    }

    func reason(for name: String) -> String {
        switch self {
        case .bandcampFollowing: String(localized: "\(name) (you follow on Bandcamp)")
        case .bandcampPurchases: String(localized: "\(name) (in your Bandcamp purchases)")
        case .bandcampWishlist: String(localized: "\(name) (on your Bandcamp wishlist)")
        case .diggingMemory: String(localized: "\(name) (in your finds)")
        case .ytmLibrary: String(localized: "\(name) (in your YouTube Music library)")
        case .ytmHistory: String(localized: "\(name) (you listened recently)")
        case .ytSubscriptions: String(localized: "\(name) (you subscribe on YouTube)")
        }
    }
}

struct SceneSeed: Codable, Hashable, Sendable, Identifiable {
    var artist: SceneArtistRef
    var origin: SceneSeedOrigin
    var weight: Double
    var bandcampBandID: Int64?
    var plays: Int?

    var id: String {
        self.artist.key
    }
}

struct SceneNightMatch: Hashable, Sendable, Identifiable {
    let event: SceneEvent
    let seeds: [SceneSeed]
    let score: Double
    let fromCityListing: Bool

    var id: String {
        self.event.id
    }

    var reason: String {
        let names = self.seeds.prefix(3).map { $0.origin.reason(for: $0.artist.name) }
        return names.joined(separator: " · ")
    }
}
