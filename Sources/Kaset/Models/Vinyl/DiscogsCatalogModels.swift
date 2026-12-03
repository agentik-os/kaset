import Foundation

struct DiscogsCredit: Hashable, Sendable {
    let name: String
    let anv: String
    let role: String
    let tracks: String
    let id: Int?

    var displayName: String {
        TitleNormalizer.strippedArtistName(self.anv.isEmpty ? self.name : self.anv)
    }

    var isRemix: Bool {
        self.role.range(of: "remix", options: .caseInsensitive) != nil
    }
}

struct DiscogsTrack: Hashable, Sendable {
    let position: String
    let title: String
    let durationText: String
    let artists: [DiscogsCredit]
    let extraArtists: [DiscogsCredit]

    var duration: TimeInterval? {
        DiscogsCatalogParser.duration(from: self.durationText)
    }
}

struct DiscogsFormat: Hashable, Sendable {
    let name: String
    let quantity: String
    let descriptions: [String]
    let text: String?
}

struct DiscogsIdentifier: Hashable, Sendable {
    let type: String
    let value: String
    let detail: String?
}

struct DiscogsLabelCatno: Hashable, Sendable {
    let name: String
    let catno: String
    let id: Int?
}

struct DiscogsRelease: Identifiable, Hashable, Sendable {
    let id: Int
    let masterID: Int?
    let title: String
    let artists: [DiscogsCredit]
    let labels: [DiscogsLabelCatno]
    let formats: [DiscogsFormat]
    let year: Int?
    let released: String?
    let country: String?
    let tracks: [DiscogsTrack]
    let extraArtists: [DiscogsCredit]
    let identifiers: [DiscogsIdentifier]
    let notes: String?
    let dataQuality: String?
    let pageURL: URL

    var artistsDisplay: String {
        self.artists.map(\.displayName).joined(separator: ", ")
    }

    var labelName: String? {
        self.labels.first.map { TitleNormalizer.strippedArtistName($0.name) }
    }

    var catalogNumbers: [String] {
        var seen = Set<String>()
        return self.labels.map(\.catno).filter { !$0.isEmpty && $0.lowercased() != "none" && seen.insert($0).inserted }
    }

    var barcodes: [String] {
        self.identifiers.filter { $0.type == "Barcode" }.map(\.value)
    }

    var normalizedBarcodes: Set<String> {
        Set(self.barcodes.map { $0.filter(\.isNumber) }.filter { !$0.isEmpty })
    }

    var runouts: [DiscogsIdentifier] {
        self.identifiers.filter { $0.type == "Matrix / Runout" }
    }

    var formatDescriptions: [String] {
        var seen = Set<String>()
        return self.formats.flatMap(\.descriptions).filter { seen.insert($0).inserted }
    }

    var formatNames: Set<String> {
        Set(self.formats.map(\.name))
    }

    var isPhysical: Bool {
        self.formatNames.contains { $0 != "File" }
    }

    var colourText: String? {
        let texts = self.formats.compactMap(\.text).filter { !$0.isEmpty }
        return texts.isEmpty ? nil : texts.joined(separator: ", ")
    }

    var isWhiteLabel: Bool {
        self.hasDescription("White Label")
    }

    var isPromo: Bool {
        self.hasDescription("Promo")
    }

    var isTestPressing: Bool {
        self.hasDescription("Test Pressing")
    }

    var isReissue: Bool {
        self.hasDescription("Reissue")
    }

    var isRemastered: Bool {
        self.hasDescription("Remastered")
    }

    var isUnofficial: Bool {
        self.hasDescription("Unofficial Release")
    }

    var needsVote: Bool {
        self.dataQuality?.caseInsensitiveCompare("Needs Vote") == .orderedSame
    }

    var formatSummary: String {
        self.formats.map { format in
            let quantity = Int(format.quantity).map { $0 > 1 ? "\($0)×" : "" } ?? ""
            return ([quantity + format.name] + format.descriptions + [format.text].compactMap(\.self))
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
        }
        .joined(separator: " + ")
    }

    var yearText: String? {
        self.year.map(String.init) ?? self.released.map { String($0.prefix(4)) }
    }

    var detailLine: String {
        [self.labelName, self.catalogNumbers.first, self.yearText, self.country]
            .compactMap { value in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            .joined(separator: " · ")
    }

    var shortLine: String {
        [self.catalogNumbers.first, self.yearText].compactMap(\.self).joined(separator: " · ")
    }

    var marketplaceURL: URL? {
        URL(string: "https://www.discogs.com/sell/release/\(self.id)")
    }

    private func hasDescription(_ value: String) -> Bool {
        self.formatDescriptions.contains { $0.caseInsensitiveCompare(value) == .orderedSame }
    }
}

struct DiscogsMaster: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let year: Int?
    let mainReleaseID: Int?
    let artists: [DiscogsCredit]
    let tracks: [DiscogsTrack]
    let pageURL: URL
}

struct DiscogsMasterVersion: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let label: String?
    let catnos: [String]
    let country: String?
    let released: String?
    let formatText: String
    let majorFormats: [String]
    let thumbURL: URL?

    var pageURL: URL {
        URL(string: "https://www.discogs.com/release/\(self.id)") ?? URL(fileURLWithPath: "/")
    }

    var detailLine: String {
        [self.label, self.catnos.first, self.released.map { String($0.prefix(4)) }, self.country]
            .compactMap { value in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            .joined(separator: " · ")
    }
}

struct DiscogsSearchHit: Identifiable, Hashable, Sendable {
    let id: Int
    let masterID: Int?
    let title: String
    let year: String?
    let country: String?
    let catno: String?
    let labels: [String]
    let formats: [DiscogsFormat]
    let pageURL: URL
    let thumbURL: URL?
}

struct DiscogsMasterVersionsPage: Hashable, Sendable {
    let versions: [DiscogsMasterVersion]
    let pages: Int
    let totalItems: Int
}
