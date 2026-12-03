import Foundation

enum DigPinConfidence: String, DigFallbackEnum {
    case exact
    case likely
    case chosenByUser

    static let fallback = Self.chosenByUser

    var displayName: String {
        switch self {
        case .exact: String(localized: "Exact")
        case .likely: String(localized: "Likely")
        case .chosenByUser: String(localized: "Chosen by you")
        }
    }
}

struct DigPinnedRelease: Codable, Hashable, Sendable {
    var releaseID: Int
    var masterID: Int?
    var title: String
    var artistsDisplay: String
    var label: String?
    var catno: String?
    var year: String?
    var country: String?
    var formatSummary: String
    var matchedPosition: String?
    var matchedTrackTitle: String?
    var matchedDuration: Double?
    var versionDisplay: String?
    var confidence: DigPinConfidence
    var alternativesRemaining: [Int]
    var pinnedAt: Date
    var verifiedAt: Date

    init(
        releaseID: Int,
        masterID: Int? = nil,
        title: String,
        artistsDisplay: String,
        label: String? = nil,
        catno: String? = nil,
        year: String? = nil,
        country: String? = nil,
        formatSummary: String = "",
        matchedPosition: String? = nil,
        matchedTrackTitle: String? = nil,
        matchedDuration: Double? = nil,
        versionDisplay: String? = nil,
        confidence: DigPinConfidence,
        alternativesRemaining: [Int] = [],
        pinnedAt: Date,
        verifiedAt: Date? = nil
    ) {
        self.releaseID = releaseID
        self.masterID = masterID
        self.title = title
        self.artistsDisplay = artistsDisplay
        self.label = label
        self.catno = catno
        self.year = year
        self.country = country
        self.formatSummary = formatSummary
        self.matchedPosition = matchedPosition
        self.matchedTrackTitle = matchedTrackTitle
        self.matchedDuration = matchedDuration
        self.versionDisplay = versionDisplay
        self.confidence = confidence
        self.alternativesRemaining = alternativesRemaining
        self.pinnedAt = pinnedAt
        self.verifiedAt = verifiedAt ?? pinnedAt
    }

    init(
        release: DiscogsRelease,
        track: DiscogsTrack?,
        versionDisplay: String?,
        confidence: DigPinConfidence,
        alternatives: [Int],
        at date: Date
    ) {
        self.init(
            releaseID: release.id,
            masterID: release.masterID,
            title: release.title,
            artistsDisplay: release.artistsDisplay,
            label: release.labelName,
            catno: release.catalogNumbers.first,
            year: release.yearText,
            country: release.country,
            formatSummary: release.formatSummary,
            matchedPosition: track?.position,
            matchedTrackTitle: track?.title,
            matchedDuration: track?.duration,
            versionDisplay: versionDisplay,
            confidence: confidence,
            alternativesRemaining: alternatives.filter { $0 != release.id },
            pinnedAt: date
        )
    }

    init(pressing: DiscogsPressing, at date: Date) {
        let parts = pressing.title.components(separatedBy: " - ")
        self.init(
            releaseID: pressing.id,
            title: parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : pressing.title,
            artistsDisplay: parts.count > 1 ? TitleNormalizer.strippedArtistName(parts[0]) : "",
            label: pressing.labels.first,
            catno: pressing.catalogNumber,
            year: pressing.year,
            country: pressing.country,
            formatSummary: pressing.formats.joined(separator: ", "),
            confidence: .chosenByUser,
            pinnedAt: date
        )
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.releaseID = try container.decode(Int.self, forKey: .releaseID)
        self.masterID = container.digOptional(.masterID)
        self.title = container.digValue(.title, default: "")
        self.artistsDisplay = container.digValue(.artistsDisplay, default: "")
        self.label = container.digOptional(.label)
        self.catno = container.digOptional(.catno)
        self.year = container.digOptional(.year)
        self.country = container.digOptional(.country)
        self.formatSummary = container.digValue(.formatSummary, default: "")
        self.matchedPosition = container.digOptional(.matchedPosition)
        self.matchedTrackTitle = container.digOptional(.matchedTrackTitle)
        self.matchedDuration = container.digOptional(.matchedDuration)
        self.versionDisplay = container.digOptional(.versionDisplay)
        self.confidence = container.digValue(.confidence, default: .chosenByUser)
        self.alternativesRemaining = container.digValue(.alternativesRemaining, default: [])
        let epoch = Date(timeIntervalSince1970: 0)
        self.pinnedAt = container.digValue(.pinnedAt, default: epoch)
        self.verifiedAt = container.digValue(.verifiedAt, default: self.pinnedAt)
    }

    var discogsURL: URL? {
        URL(string: "https://www.discogs.com/release/\(self.releaseID)")
    }

    var shortLine: String {
        let line = [self.catno, self.year].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
        return line.isEmpty ? "#\(self.releaseID)" : line
    }

    var detailLine: String {
        [self.label, self.catno, self.year, self.country]
            .compactMap(\.self)
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    var displayLine: String {
        let name = [self.artistsDisplay, self.title].filter { !$0.isEmpty }.joined(separator: " – ")
        let detail = self.detailLine
        return detail.isEmpty ? name : "\(name) (\(detail))"
    }

    func needsRefresh(at now: Date) -> Bool {
        now.timeIntervalSince(self.verifiedAt) > 6 * 60 * 60
    }

    func refreshed(from release: DiscogsRelease, at date: Date) -> DigPinnedRelease {
        var pin = self
        pin.masterID = release.masterID
        pin.title = release.title
        pin.artistsDisplay = release.artistsDisplay
        pin.label = release.labelName
        pin.catno = release.catalogNumbers.first
        pin.year = release.yearText
        pin.country = release.country
        pin.formatSummary = release.formatSummary
        pin.verifiedAt = date
        return pin
    }
}

extension DigFind {
    mutating func pin(_ release: DigPinnedRelease) {
        let previous = self.pinnedRelease
        let keepsMaster = previous == nil || previous?.releaseID == release.releaseID
        self.pinnedRelease = release
        self.subject.ids.discogsReleaseId = release.releaseID
        self.subject.ids.discogsMasterId = release.masterID ?? (keepsMaster ? self.subject.ids.discogsMasterId : nil)
    }

    mutating func unpin() {
        if let pinned = self.pinnedRelease, self.subject.ids.discogsReleaseId == pinned.releaseID {
            self.subject.ids.discogsReleaseId = nil
            self.subject.ids.discogsMasterId = nil
        }
        self.pinnedRelease = nil
    }
}
