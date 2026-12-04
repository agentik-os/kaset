import Foundation

enum BandcampCatalogParser {
    static let labelShareThreshold = 0.5
    static let labelMinimumRows = 4

    static func bandDetails(_ json: [String: Any], now: Date = .now) -> BandcampBandDetails? {
        guard json["error"] as? Bool != true,
              let bandID = (json["id"] as? NSNumber)?.int64Value,
              let name = json["name"] as? String,
              let urlString = json["bandcamp_url"] as? String,
              let url = URL(string: urlString),
              url.host() != nil
        else { return nil }
        let roster = (json["artists"] as? [[String: Any]] ?? []).compactMap { row -> BandcampRosterArtist? in
            guard let id = (row["id"] as? NSNumber)?.int64Value,
                  let artistName = row["name"] as? String,
                  !artistName.isEmpty
            else { return nil }
            return BandcampRosterArtist(
                bandID: id,
                name: artistName,
                imageID: (row["image_id"] as? NSNumber)?.int64Value,
                location: Self.nonEmpty(row["location"] as? String)
            )
        }
        let rows = json["discography"] as? [[String: Any]] ?? []
        return BandcampBandDetails(
            bandID: bandID,
            name: name,
            url: BandcampClient.bandRoot(of: url),
            imageID: (json["bio_image_id"] as? NSNumber)?.int64Value,
            location: Self.nonEmpty(json["location"] as? String),
            isLabel: Self.isLabel(roster: roster, rows: rows),
            roster: roster,
            entries: BandcampFollowParser.discography(json),
            merchFormats: Self.merchFormats(json["merch"] as? [[String: Any]] ?? []),
            fetchedAt: now,
            shows: BandcampShowsParser.shows(json: json)
        )
    }

    static func isLabel(roster: [BandcampRosterArtist], rows: [[String: Any]]) -> Bool {
        if !roster.isEmpty {
            return true
        }
        guard rows.count >= Self.labelMinimumRows else { return false }
        let byOthers = rows.count(where: { row in
            guard let artist = Self.nonEmpty(row["artist_name"] as? String) else { return false }
            return artist != row["band_name"] as? String
        })
        return Double(byOthers) / Double(rows.count) >= Self.labelShareThreshold
    }

    static func merchFormats(_ rows: [[String: Any]]) -> [Int64: Set<BandcampPhysicalFormat>] {
        var formats: [Int64: Set<BandcampPhysicalFormat>] = [:]
        for row in rows {
            guard let type = row["download_type"] as? String, type == "a" || type == "t",
                  let downloadID = (row["download_id"] as? NSNumber)?.int64Value, downloadID > 0,
                  let typeName = row["type_name"] as? String,
                  let format = Self.format(ofMerchTypeName: typeName)
            else { continue }
            formats[downloadID, default: []].insert(format)
        }
        return formats
    }

    static func format(ofMerchTypeName typeName: String) -> BandcampPhysicalFormat? {
        let found = Self.formats(inText: typeName)
        for format in [BandcampPhysicalFormat.vinyl, .cassette, .cd] where found.contains(format) {
            return format
        }
        let lowered = typeName.lowercased()
        if ["usb", "flash drive", "box set", "minidisc", "8-track"].contains(where: lowered.contains) {
            return .other
        }
        return nil
    }

    static func releaseDetails(
        _ json: [String: Any],
        merchFormats: Set<BandcampPhysicalFormat> = [],
        fallbackBandID: Int64? = nil,
        now: Date = .now
    ) -> BandcampReleaseDetails? {
        guard json["error"] as? Bool != true,
              let itemID = (json["id"] as? NSNumber)?.int64Value,
              let urlString = json["bandcamp_url"] as? String,
              let url = URL(string: urlString),
              url.host() != nil,
              let title = Self.nonEmpty(json["title"] as? String)
        else { return nil }
        let band = json["band"] as? [String: Any]
        guard let bandID = (band?["band_id"] as? NSNumber)?.int64Value ?? fallbackBandID else { return nil }
        let isTrack = json["type"] as? String == "t"
        let packages = (json["package_details_lite"] as? [String: Any] ?? [:])
            .sorted { $0.key < $1.key }
            .compactMap { ($0.value as? [String: Any])?["title"] as? String }
        let rawTags = json["tags"] as? [[String: Any]] ?? []
        let tags = rawTags.compactMap { row -> (BandcampTag, Bool)? in
            guard let name = Self.nonEmpty(row["name"] as? String),
                  let slug = Self.nonEmpty(row["norm_name"] as? String)
            else { return nil }
            return (BandcampTag(name: name, slug: slug), row["isloc"] as? Bool == true)
        }
        let sellerName = Self.nonEmpty(band?["name"] as? String)
        return BandcampReleaseDetails(
            key: "\(isTrack ? "t" : "a")\(itemID)",
            itemID: itemID,
            isTrack: isTrack,
            url: BandcampClient.stripTracking(url),
            title: title,
            artist: Self.nonEmpty(json["tralbum_artist"] as? String) ?? sellerName ?? "",
            sellerName: sellerName,
            bandID: bandID,
            artID: (json["art_id"] as? NSNumber)?.int64Value,
            releaseDate: (json["release_date"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) },
            isPreorder: json["is_preorder"] as? Bool == true,
            formats: Self.formats(fromPackageTitles: packages).union(merchFormats),
            packageTitles: packages,
            tags: tags.filter { !$0.1 }.map(\.0),
            locationTags: tags.filter(\.1).map(\.0),
            labelName: Self.nonEmpty(json["label"] as? String),
            labelID: (json["label_id"] as? NSNumber)?.int64Value,
            merchSoldOut: json["merch_sold_out"] as? Bool == true,
            featuredTrackID: (json["featured_track_id"] as? NSNumber)?.int64Value,
            fetchedAt: now
        )
    }

    static func streamableTracks(_ json: [String: Any]) -> [BandcampTrack] {
        guard let albumURL = (json["bandcamp_url"] as? String).flatMap(URL.init(string:)).map(BandcampClient.stripTracking)
        else { return [] }
        let albumTitle = Self.nonEmpty(json["title"] as? String)
        let albumArtist = Self.nonEmpty(json["tralbum_artist"] as? String)
        let artURL = BandcampImage.art((json["art_id"] as? NSNumber)?.int64Value, size: 5)
        return (json["tracks"] as? [[String: Any]] ?? []).compactMap { row -> BandcampTrack? in
            guard row["is_streamable"] as? Bool == true,
                  let trackID = (row["track_id"] as? NSNumber)?.stringValue,
                  let stream = ((row["streaming_url"] as? [String: Any])?["mp3-128"] as? String).flatMap(URL.init(string:))
            else { return nil }
            return BandcampTrack(
                id: trackID,
                title: Self.nonEmpty(row["title"] as? String) ?? String(localized: "Untitled"),
                artist: Self.nonEmpty(row["artist"] as? String) ?? albumArtist ?? row["band_name"] as? String ?? "",
                trackNumber: (row["track_num"] as? NSNumber)?.intValue,
                duration: (row["duration"] as? NSNumber)?.doubleValue ?? 0,
                streamURL: stream,
                albumTitle: albumTitle,
                albumURL: albumURL,
                artURL: artURL
            )
        }
    }

    static func formats(fromPackageTitles titles: [String]) -> Set<BandcampPhysicalFormat> {
        titles.reduce(into: Set<BandcampPhysicalFormat>()) { result, title in
            let found = Self.formats(inText: title)
            result.formUnion(found.isEmpty ? [.other] : found)
        }
    }

    static func isVinylPackageTitle(_ title: String) -> Bool {
        Self.formats(inText: title).contains(.vinyl)
    }

    static func formats(inText text: String) -> Set<BandcampPhysicalFormat> {
        var found = Set<BandcampPhysicalFormat>()
        if Self.vinylPatterns.contains(where: { Self.matches($0, in: text) }) {
            found.insert(.vinyl)
        }
        if Self.cassettePatterns.contains(where: { Self.matches($0, in: text) }) {
            found.insert(.cassette)
        }
        if Self.cdPatterns.contains(where: { Self.matches($0, in: text) }) {
            found.insert(.cd)
        }
        return found
    }

    static func supportersCount(_ text: String?) -> Int? {
        guard let text, !text.isEmpty else { return nil }
        var stripped = text
        for pattern in Self.quotedPatterns {
            stripped = stripped.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        guard let range = stripped.range(of: Self.countPattern, options: .regularExpression) else { return nil }
        let digits = stripped[range].filter(\.isASCII).filter(\.isNumber)
        return Int(digits)
    }

    private static let vinylPatterns = [
        #"(?i)vinyl"#,
        #"(?i)(?<![a-z])(?:\d+\s*x\s*)?lps?(?![a-z])"#,
        #"(?i)(?<!\d)(?:12|10|7)\s*(?:"|''|”|″|inch)"#,
        #"(?i)\dx\s*12(?!\d)"#,
        #"(?i)\d\s+x\s+12(?!\d)"#,
        #"(?i)dubplate"#,
    ]

    private static let cassettePatterns = [
        #"(?i)cassette"#,
        #"(?i)(?<![a-z])tapes?(?![a-z])"#,
    ]

    private static let cdPatterns = [
        #"(?i)(?<![a-z])(?:\d+\s*x\s*)?cd(?:s|r|rs)?(?![a-z])"#,
        #"(?i)compact\s+disc"#,
    ]

    private static let quotedPatterns = [
        #"“[^”]*(?:”|$)"#,
        #"«[^»]*(?:»|$)"#,
        #"「[^」]*(?:」|$)"#,
        #"『[^』]*(?:』|$)"#,
        #"„[^“”]*(?:[“”]|$)"#,
        #"‘[^’]*(?:’|$)"#,
        #""[^"]*(?:"|$)"#,
    ]

    private static let countPattern = "\\d{1,3}(?:[,.\u{00A0}\u{202F}\u{2009} ']\\d{3})+(?!\\d)|\\d+"

    private static func matches(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
