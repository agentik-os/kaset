import Foundation

enum SceneIdentity {
    static func normalize(_ text: String) -> String {
        var value = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        value = value.replacingOccurrences(of: "\u{00A0}", with: " ")
        if let range = value.range(of: #"\s+-\s+topic$"#, options: .regularExpression) {
            value.removeSubrange(range)
        }
        if let range = value.range(of: #"\s*\(\d+\)$"#, options: .regularExpression) {
            value.removeSubrange(range)
        }
        value = value.replacingOccurrences(of: "&", with: " and ")
        value = value.replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
        return value.split(separator: " ").joined(separator: " ")
    }

    static func key(for name: String) -> String {
        self.normalize(name)
    }

    static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        let left = self.normalize(lhs)
        return !left.isEmpty && left == self.normalize(rhs)
    }

    static func countryCode(fromRA code: String?) -> String? {
        guard let code = code?.uppercased(), !code.isEmpty else { return nil }
        return code == "UK" ? "GB" : code
    }

    static func countryCode(fromISO3166_2 codes: [String]) -> String? {
        codes.first.flatMap { $0.split(separator: "-").first.map(String.init) }
    }

    static func split(location: String) -> (city: String?, countryCode: String?) {
        let parts = location.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = parts.first else { return (nil, nil) }
        guard parts.count > 1, let last = parts.last else { return (first, nil) }
        if let code = self.countryCode(forName: last) {
            return (first, code)
        }
        if last.count == 2, last == last.uppercased(), last.allSatisfy(\.isLetter) {
            return (first, self.usStates.contains(last) ? "US" : (self.canadianProvinces.contains(last) ? "CA" : nil))
        }
        return (first, nil)
    }

    static func countryCode(forName name: String) -> String? {
        let key = self.normalize(name)
        if let alias = self.countryAliases[key] {
            return alias
        }
        return self.countryNames[key]
    }

    static func countryName(for code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    private static let countryAliases: [String: String] = [
        "uk": "GB", "england": "GB", "scotland": "GB", "wales": "GB", "northern ireland": "GB",
        "usa": "US", "united states of america": "US", "the netherlands": "NL", "holland": "NL",
        "czech republic": "CZ", "south korea": "KR", "russia": "RU",
    ]

    private static let countryNames: [String: String] = {
        let english = Locale(identifier: "en_US")
        var names: [String: String] = [:]
        for region in Locale.Region.isoRegions where region.identifier.count == 2 {
            if let name = english.localizedString(forRegionCode: region.identifier) {
                names[SceneIdentity.normalize(name)] = region.identifier
            }
        }
        return names
    }()

    private static let usStates: Set<String> = [
        "AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY", "LA",
        "ME", "MD", "MA", "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK",
        "OR", "PA", "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY", "DC",
    ]

    private static let canadianProvinces: Set<String> = ["AB", "BC", "MB", "NB", "NL", "NS", "NT", "NU", "ON", "PE", "QC", "SK", "YT"]
}

struct SceneRACandidate: Hashable, Sendable {
    let name: String
    let bandcamp: String?
    let slug: String
}

struct SceneMusicBrainzCandidate: Hashable, Sendable {
    let mbid: String
    let name: String
    let score: Int
    let countryCode: String?
    let disambiguation: String?
}

enum SceneIdentityResolver {
    enum Decision: Equatable {
        case accept(SceneConfidence)
        case ambiguous
        case reject
    }

    static func decideMusicBrainz(
        seedName: String,
        candidates: [SceneMusicBrainzCandidate],
        knownCountryCode: String?,
        linkedURLs: [String: Set<String>] = [:],
        knownURLs: Set<String> = []
    ) -> (candidate: SceneMusicBrainzCandidate?, decision: Decision) {
        let exact = candidates.filter { SceneIdentity.sameName($0.name, seedName) }
        guard !exact.isEmpty else { return (nil, .reject) }
        let normalizedKnown = Set(knownURLs.map(Self.normalizedURL))
        if !normalizedKnown.isEmpty {
            for candidate in exact {
                let links = Set((linkedURLs[candidate.mbid] ?? []).map(Self.normalizedURL))
                if !links.isDisjoint(with: normalizedKnown) {
                    return (candidate, .accept(.corroborated))
                }
            }
        }
        if exact.count == 1, let only = exact.first, let knownCountryCode, only.countryCode == knownCountryCode,
           only.score == candidates.map(\.score).max()
        {
            return (only, .accept(.corroborated))
        }
        return (exact.first, .ambiguous)
    }

    static func decideResidentAdvisor(
        seedName: String,
        candidate: SceneRACandidate,
        knownBandcamp: URL?,
        linkedSlugs: Set<String>
    ) -> Decision {
        guard SceneIdentity.sameName(seedName, candidate.name) else { return .reject }
        if linkedSlugs.contains(candidate.slug.lowercased()) {
            return .accept(.linked)
        }
        if let knownBandcamp, let bandcamp = candidate.bandcamp,
           normalizedURL(bandcamp) == normalizedURL(knownBandcamp.absoluteString)
        {
            return .accept(.corroborated)
        }
        return .ambiguous
    }

    static func decideDiscogs(seedName: String, artistName: String, artistURLs: [String], knownBandcamp: URL?, nameVariations: [String]) -> Decision {
        let names = [artistName] + nameVariations
        guard names.contains(where: { SceneIdentity.sameName($0, seedName) }) else { return .reject }
        if let knownBandcamp {
            let known = Self.normalizedURL(knownBandcamp.absoluteString)
            if artistURLs.contains(where: { Self.normalizedURL($0) == known }) {
                return .accept(.corroborated)
            }
        }
        return .ambiguous
    }

    static func normalizedURL(_ text: String) -> String {
        var value = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://"] where value.hasPrefix(prefix) {
            value.removeFirst(prefix.count)
        }
        if value.hasPrefix("www.") {
            value.removeFirst(4)
        }
        while value.hasSuffix("/") {
            value.removeLast()
        }
        return value
    }

    static func raSlug(fromURL text: String) -> String? {
        guard let url = URL(string: text), url.host()?.lowercased().hasSuffix("ra.co") == true else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2, parts[0] == "dj" else { return nil }
        return parts[1].lowercased()
    }

    static func discogsArtistID(fromURL text: String) -> Int? {
        guard let url = URL(string: text), url.host()?.lowercased().hasSuffix("discogs.com") == true else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard let index = parts.firstIndex(of: "artist"), index + 1 < parts.count else { return nil }
        let digits = parts[index + 1].prefix { $0.isNumber }
        return Int(digits)
    }

    static func discogsLabelID(fromURL text: String) -> Int? {
        guard let url = URL(string: text), url.host()?.lowercased().hasSuffix("discogs.com") == true else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard let index = parts.firstIndex(of: "label"), index + 1 < parts.count else { return nil }
        let digits = parts[index + 1].prefix { $0.isNumber }
        return Int(digits)
    }
}
