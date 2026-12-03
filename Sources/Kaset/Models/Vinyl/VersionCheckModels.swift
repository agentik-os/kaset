import Foundation

enum VersionCheckSource: String, Hashable, Sendable {
    case youtubeMusic
    case youtube
    case bandcamp
    case memory
    case manual

    init(_ source: DigSource) {
        switch source {
        case .youtubeMusic: self = .youtubeMusic
        case .youtube: self = .youtube
        case .bandcamp: self = .bandcamp
        default: self = .memory
        }
    }

    var lengthTolerance: (shorter: TimeInterval, longer: TimeInterval) {
        switch self {
        case .youtube: (3, 20)
        case .youtubeMusic, .bandcamp: (3, 3)
        case .memory, .manual: (5, 5)
        }
    }

    var isStream: Bool {
        self == .youtubeMusic || self == .youtube || self == .bandcamp
    }

    var displayName: String {
        switch self {
        case .youtubeMusic: String(localized: "YouTube Music")
        case .youtube: String(localized: "YouTube")
        case .bandcamp: String(localized: "Bandcamp")
        case .memory: String(localized: "Finds")
        case .manual: String(localized: "Manual")
        }
    }

    var digSource: DigSource {
        switch self {
        case .youtubeMusic: .youtubeMusic
        case .youtube: .youtube
        case .bandcamp: .bandcamp
        case .memory, .manual: .manual
        }
    }
}

enum VersionCheckPurpose: String, Hashable, Sendable {
    case check
    case want
}

enum VersionFormatFilter: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all
    case vinyl
    case cd
    case digital

    var id: String {
        self.rawValue
    }

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .vinyl: String(localized: "Vinyl")
        case .cd: String(localized: "CD")
        case .digital: String(localized: "Digital")
        }
    }

    var discogsName: String? {
        switch self {
        case .all: nil
        case .vinyl: "Vinyl"
        case .cd: "CD"
        case .digital: "File"
        }
    }

    func accepts(_ release: DiscogsRelease) -> Bool {
        guard let name = self.discogsName else { return true }
        return release.formatNames.contains(name)
    }

    func accepts(_ version: DiscogsMasterVersion) -> Bool {
        guard let name = self.discogsName else { return true }
        return version.majorFormats.contains(name)
    }
}

enum VersionSortOrder: String, CaseIterable, Identifiable, Hashable, Sendable {
    case year
    case country
    case catalogNumber

    var id: String {
        self.rawValue
    }

    var title: String {
        switch self {
        case .year: String(localized: "Year")
        case .country: String(localized: "Country")
        case .catalogNumber: String(localized: "Catalogue number")
        }
    }
}

struct VersionCheckRequest: Identifiable, Hashable, Sendable {
    var artist: String
    var rawTitle: String
    var duration: TimeInterval?
    var source: VersionCheckSource
    var releaseTitle: String?
    var label: String?
    var findID: UUID?
    var candidate: DigCaptureCandidate?
    var pinnedCandidateID: Int?
    var purpose: VersionCheckPurpose
    var formatFilter: VersionFormatFilter
    var captureVia: DigCaptureVia

    init(
        artist: String,
        rawTitle: String,
        duration: TimeInterval? = nil,
        source: VersionCheckSource,
        releaseTitle: String? = nil,
        label: String? = nil,
        findID: UUID? = nil,
        candidate: DigCaptureCandidate? = nil,
        pinnedCandidateID: Int? = nil,
        purpose: VersionCheckPurpose = .check,
        formatFilter: VersionFormatFilter = .all,
        captureVia: DigCaptureVia = .manual
    ) {
        self.artist = artist
        self.rawTitle = rawTitle
        self.duration = duration
        self.source = source
        self.releaseTitle = releaseTitle
        self.label = label
        self.findID = findID
        self.candidate = candidate
        self.pinnedCandidateID = pinnedCandidateID
        self.purpose = purpose
        self.formatFilter = formatFilter
        self.captureVia = captureVia
    }

    init(vinylQuery: VinylQuery, editedArtist: String, editedTitle: String, pinnedCandidateID: Int? = nil) {
        let originalTitle = vinylQuery.trackTitle ?? vinylQuery.rawTitle ?? vinylQuery.title
        let isUnedited = editedTitle == vinylQuery.title && editedArtist == vinylQuery.artist
        let title = editedTitle == vinylQuery.title ? originalTitle : editedTitle
        self.init(
            artist: editedArtist,
            rawTitle: title,
            duration: vinylQuery.duration,
            source: vinylQuery.versionSource ?? .manual,
            releaseTitle: vinylQuery.trackTitle == nil ? nil : vinylQuery.title,
            label: vinylQuery.label,
            findID: isUnedited ? vinylQuery.findID : nil,
            candidate: isUnedited ? vinylQuery.candidate : nil,
            pinnedCandidateID: pinnedCandidateID,
            formatFilter: .vinyl,
            captureVia: .whereToBuy
        )
    }

    init(find: DigFind, purpose: VersionCheckPurpose = .check) {
        let subject = find.subject
        self.init(
            artist: subject.artist ?? "",
            rawTitle: subject.kind == .release ? subject.title : subject.displayTitle,
            duration: subject.durationSeconds,
            source: find.firstSighting.map { VersionCheckSource($0.source) } ?? .memory,
            releaseTitle: subject.release,
            label: subject.label,
            findID: find.id,
            pinnedCandidateID: find.pinnedRelease?.releaseID,
            purpose: purpose
        )
    }

    init(candidate: DigCaptureCandidate, findID: UUID?, purpose: VersionCheckPurpose = .check) {
        let subject = candidate.subject
        self.init(
            artist: subject.artist ?? candidate.container?.channel ?? "",
            rawTitle: subject.displayTitle,
            duration: subject.durationSeconds,
            source: VersionCheckSource(candidate.source),
            releaseTitle: subject.release,
            label: subject.label,
            findID: findID,
            candidate: candidate,
            purpose: purpose,
            captureVia: .playerBar
        )
    }

    var version: TrackVersion {
        TrackVersionParser.parse(self.rawTitle)
    }

    var id: String {
        let version = self.version
        let key = [TitleNormalizer.artist(self.artist), TitleNormalizer.normalize(version.baseTitle), TitleNormalizer.normalize(version.descriptorText)]
            .joined(separator: "|")
        return "\(key)#\(self.source.rawValue)#\(self.purpose.rawValue)#\(self.findID?.uuidString ?? "")"
    }
}

extension DigSubject {
    var supportsVersionCheck: Bool {
        switch self.kind {
        case .track, .video: true
        case .mixMoment: !self.isUnidentified
        case .release, .artist, .label: false
        }
    }
}

enum VersionMatchVerdict: Hashable, Sendable {
    case exact
    case likely
    case otherVersion(String)
    case notOnRelease
    case unchecked

    var weight: Double {
        switch self {
        case .exact: 3
        case .likely: 2
        case .otherVersion: 1
        case .notOnRelease, .unchecked: 0
        }
    }

    var carriesVersion: Bool {
        self == .exact || self == .likely
    }

    var title: String {
        switch self {
        case .exact: String(localized: "Exact version")
        case .likely: String(localized: "Probably this version")
        case let .otherVersion(name): String(localized: "Other version: \(name)")
        case .notOnRelease: String(localized: "Not on this record")
        case .unchecked: String(localized: "Not checked yet")
        }
    }
}

enum VersionMatchReason: Hashable, Sendable {
    case titleMatches(position: String)
    case remixCreditOnDiscogs(name: String)
    case versionNamedDifferently(here: String, heard: String)
    case noVersionNameMeansOriginal
    case lengthAgrees(discogs: TimeInterval, heard: TimeInterval)
    case lengthDiffers(discogs: TimeInterval, heard: TimeInterval)
    case noLengthOnDiscogs
    case onlyOtherVersions([String])
    case artistNotCredited
    case remastered
    case unofficial
    case needsVote

    var isFromDiscogs: Bool {
        switch self {
        case .versionNamedDifferently, .lengthAgrees, .lengthDiffers, .artistNotCredited: false
        default: true
        }
    }

    var text: String {
        switch self {
        case let .titleMatches(position):
            String(localized: "The title matches track \(position)")
        case let .remixCreditOnDiscogs(name):
            String(localized: "Discogs credits \(name) as remixer")
        case let .versionNamedDifferently(here, heard):
            String(localized: "Named “\(here)” here, “\(heard)” in what you heard")
        case .noVersionNameMeansOriginal:
            String(localized: "No version name on this record, so it is the original")
        case let .lengthAgrees(discogs, heard):
            String(localized: "Lengths agree: \(Self.clock(discogs)) on Discogs, \(Self.clock(heard)) heard")
        case let .lengthDiffers(discogs, heard):
            String(localized: "Lengths differ by \(Self.clock(abs(heard - discogs))): could be an edit or another master")
        case .noLengthOnDiscogs:
            String(localized: "No length on Discogs")
        case let .onlyOtherVersions(names):
            String(localized: "Only other versions here: \(names.joined(separator: ", "))")
        case .artistNotCredited:
            String(localized: "The artist is not credited on this record")
        case .remastered:
            String(localized: "Remastered")
        case .unofficial:
            String(localized: "Unofficial release")
        case .needsVote:
            String(localized: "Marked “Needs Vote” on Discogs")
        }
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct VersionMatch: Identifiable, Hashable, Sendable {
    let id: Int
    let release: DiscogsRelease?
    let stub: DiscogsMasterVersion?
    let track: DiscogsTrack?
    let verdict: VersionMatchVerdict
    let reasons: [VersionMatchReason]
    let score: Double

    static func unchecked(_ stub: DiscogsMasterVersion) -> VersionMatch {
        VersionMatch(id: stub.id, release: nil, stub: stub, track: nil, verdict: .unchecked, reasons: [], score: 0)
    }

    var detailLine: String {
        self.release?.detailLine ?? self.stub?.detailLine ?? ""
    }

    var pageURL: URL? {
        self.release?.pageURL ?? self.stub?.pageURL
    }

    var lengthAgrees: Bool {
        self.reasons.contains { reason in
            if case .lengthAgrees = reason {
                return true
            }
            return false
        }
    }
}

struct VersionCandidateGroup: Identifiable, Hashable, Sendable {
    let masterID: Int?
    var master: DiscogsMaster?
    var totalVersions: Int?
    var matches: [VersionMatch]
    var versionsFormat: String?

    var totalVersionsText: String? {
        guard let total = self.totalVersions else { return nil }
        guard let format = self.versionsFormat, let filter = VersionFormatFilter.allCases.first(where: { $0.discogsName == format }) else {
            return String(localized: "\(total) versions on Discogs")
        }
        return String(localized: "\(total) versions on Discogs (\(filter.title))")
    }

    var id: Int {
        self.masterID ?? 0
    }

    var title: String {
        if let master {
            return master.title
        }
        return self.matches.first?.release?.title ?? self.matches.first?.stub?.title ?? ""
    }

    var uncheckedCount: Int {
        self.matches.count(where: { $0.verdict == .unchecked })
    }
}

struct PressingDifference: Hashable, Sendable {
    enum Kind: Int, CaseIterable, Hashable, Sendable, Comparable {
        case whiteLabel
        case colour
        case catno
        case barcode
        case runout
        case country
        case year
        case formatDescription
        case notes

        var isPhysical: Bool {
            self.rawValue <= Kind.runout.rawValue
        }

        static func < (lhs: Kind, rhs: Kind) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        var title: String {
            switch self {
            case .whiteLabel: String(localized: "Label")
            case .colour: String(localized: "Colour")
            case .catno: String(localized: "Catalogue number")
            case .barcode: String(localized: "Barcode")
            case .runout: String(localized: "Runout")
            case .country: String(localized: "Country")
            case .year: String(localized: "Year")
            case .formatDescription: String(localized: "Format")
            case .notes: String(localized: "Notes")
            }
        }
    }

    let kind: Kind
    let values: [Int: String]
}

struct PressingAmbiguity: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case none
        case single
        case samePressingInfo
        case distinguishable
        case tooMany(Int)
    }

    let candidateIDs: [Int]
    let differences: [PressingDifference]
    let kind: Kind
    let sentences: [String]

    static let empty = PressingAmbiguity(candidateIDs: [], differences: [], kind: .none, sentences: [])

    var topDifference: PressingDifference? {
        self.differences.first { $0.kind.isPhysical }
    }
}
