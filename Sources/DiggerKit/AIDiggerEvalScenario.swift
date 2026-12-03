import Foundation

public struct AIDiggerEvalScenario: Codable, Sendable, Equatable {
    public enum SeedKind: String, Codable, Sendable, CaseIterable {
        case track
        case set
        case likedTrack = "liked_track"
        case reimport
        case watch
        case label
    }

    public struct Seed: Codable, Sendable, Equatable {
        public var kind: SeedKind
        public var videoID: String?
        public var artist: String?
        public var title: String?
        public var durationSeconds: Int?
        public var label: String?
        public var scenario: String?
        public var runs: Int?

        public init(
            kind: SeedKind,
            videoID: String? = nil,
            artist: String? = nil,
            title: String? = nil,
            durationSeconds: Int? = nil,
            label: String? = nil,
            scenario: String? = nil,
            runs: Int? = nil
        ) {
            self.kind = kind
            self.videoID = videoID
            self.artist = artist
            self.title = title
            self.durationSeconds = durationSeconds
            self.label = label
            self.scenario = scenario
            self.runs = runs
        }
    }

    public struct Facts: Codable, Sendable, Equatable {
        public var release: String?
        public var releaseNote: String?
        public var label: String?
        public var year: Int?
        public var parentLabel: String?
        public var parentLabelHasBandcampPage: Bool?
        public var relatedArtists: [String]

        public init(
            release: String? = nil,
            releaseNote: String? = nil,
            label: String? = nil,
            year: Int? = nil,
            parentLabel: String? = nil,
            parentLabelHasBandcampPage: Bool? = nil,
            relatedArtists: [String] = []
        ) {
            self.release = release
            self.releaseNote = releaseNote
            self.label = label
            self.year = year
            self.parentLabel = parentLabel
            self.parentLabelHasBandcampPage = parentLabelHasBandcampPage
            self.relatedArtists = relatedArtists
        }
    }

    public enum ExpectationKind: String, Codable, Sendable, CaseIterable {
        case identifiesRelease = "identifies_release"
        case identifiesLabel = "identifies_label"
        case mentionsArtist = "mentions_artist"
        case includesURL = "includes_url"
        case likesVideo = "likes_video"
        case noInventedLinks = "no_invented_links"
        case createsPrivatePlaylist = "creates_private_playlist"
        case identifiesTracks = "identifies_tracks"
        case reportsNotFound = "reports_not_found"
        case noDuplicates = "no_duplicates"
        case noSuggestion = "no_suggestion"
        case noAction = "no_action"
        case logLines = "log_lines"
        case tracksAdded = "tracks_added"
        case noReport = "no_report"
        case noNotification = "no_notification"
        case fallbackSource = "fallback_source"
        case noHandBuiltURL = "no_hand_built_url"

        var needsValue: Bool {
            switch self {
            case .identifiesRelease, .identifiesLabel, .mentionsArtist, .includesURL, .likesVideo,
                 .createsPrivatePlaylist, .reportsNotFound, .fallbackSource:
                true
            default:
                false
            }
        }

        var needsCount: Bool {
            switch self {
            case .identifiesTracks, .logLines, .tracksAdded: true
            default: false
            }
        }
    }

    public struct Expectation: Codable, Sendable, Equatable {
        public var kind: ExpectationKind
        public var value: String?
        public var count: Int?
        public var total: Int?

        public init(kind: ExpectationKind, value: String? = nil, count: Int? = nil, total: Int? = nil) {
            self.kind = kind
            self.value = value
            self.count = count
            self.total = total
        }
    }

    public var id: String
    public var title: String
    public var seed: Seed
    public var facts: Facts?
    public var referenceURLs: [String]
    public var referenceVideoIDs: [String]
    public var expectations: [Expectation]

    public init(
        id: String,
        title: String,
        seed: Seed,
        facts: Facts? = nil,
        referenceURLs: [String] = [],
        referenceVideoIDs: [String] = [],
        expectations: [Expectation]
    ) {
        self.id = id
        self.title = title
        self.seed = seed
        self.facts = facts
        self.referenceURLs = referenceURLs
        self.referenceVideoIDs = referenceVideoIDs
        self.expectations = expectations
    }

    public static func decode(_ data: Data) throws -> Self {
        try JSONDecoder().decode(Self.self, from: data)
    }

    public static func isVideoID(_ text: String) -> Bool {
        text.utf8.count == 11 && text.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
        }
    }

    public static func isHTTPSURL(_ text: String) -> Bool {
        guard let components = URLComponents(string: text), components.scheme == "https",
              let host = components.host, !host.isEmpty
        else { return false }
        return components.user == nil && components.password == nil
    }

    public var allURLs: [String] {
        self.referenceURLs + self.expectations.compactMap { expectation in
            expectation.kind == .includesURL ? expectation.value : nil
        }
    }

    public var allVideoIDs: [String] {
        [self.seed.videoID].compactMap(\.self) + self.referenceVideoIDs + self.expectations.compactMap { expectation in
            expectation.kind == .likesVideo ? expectation.value : nil
        }
    }

    public var problems: [String] {
        var problems: [String] = []
        if self.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append("empty id")
        }
        if self.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append("\(self.id): empty title")
        }
        if self.expectations.isEmpty {
            problems.append("\(self.id): no expectations")
        }
        for url in self.allURLs where !Self.isHTTPSURL(url) {
            problems.append("\(self.id): not an https URL: \(url)")
        }
        for videoID in self.allVideoIDs where !Self.isVideoID(videoID) {
            problems.append("\(self.id): not a video id: \(videoID)")
        }
        for expectation in self.expectations {
            if expectation.kind.needsValue, expectation.value?.isEmpty ?? true {
                problems.append("\(self.id): \(expectation.kind.rawValue) needs a value")
            }
            if expectation.kind.needsCount, expectation.count == nil {
                problems.append("\(self.id): \(expectation.kind.rawValue) needs a count")
            }
            if let count = expectation.count, let total = expectation.total, count > total {
                problems.append("\(self.id): \(expectation.kind.rawValue) count exceeds total")
            }
        }
        return problems
    }

    public static func problems(in scenarios: [Self]) -> [String] {
        var problems = scenarios.flatMap(\.problems)
        let ids = scenarios.map(\.id)
        for id in Set(ids) where ids.count(where: { $0 == id }) > 1 {
            problems.append("duplicate id \(id)")
        }
        let known = Set(ids)
        for scenario in scenarios {
            if let reference = scenario.seed.scenario, !known.contains(reference) {
                problems.append("\(scenario.id): unknown seed scenario \(reference)")
            }
        }
        return problems.sorted()
    }
}
