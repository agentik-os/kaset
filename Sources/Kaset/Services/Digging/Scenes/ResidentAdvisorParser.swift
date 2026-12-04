import Foundation

struct ResidentAdvisorArtist: Hashable, Sendable {
    let id: String
    let name: String
    let slug: String
    let aliases: [String]
    let discogs: String?
    let bandcamp: String?
    let imageURL: URL?
    let countryCode: String?

    var ref: SceneArtistRef {
        SceneArtistRef(name: self.name, raID: self.id, raSlug: self.slug, bandcampURL: self.bandcamp.flatMap(URL.init(string:)))
    }

    var pageURL: URL? {
        URL(string: "https://ra.co/dj/\(self.slug)")
    }
}

struct ResidentAdvisorArtistEvents: Hashable, Sendable {
    let artist: ResidentAdvisorArtist
    let events: [SceneEvent]
}

struct ResidentAdvisorProfile: Hashable, Sendable {
    let artist: ResidentAdvisorArtist
    let upcomingCount: Int?
    let related: [SceneArtistRef]
    let labels: [SceneLabelRef]
}

struct ResidentAdvisorSearchHit: Hashable, Sendable {
    let id: String
    let value: String
    let type: String
    let contentURL: String?
    let areaName: String?
    let countryCode: String?

    var slug: String? {
        guard self.type == "ARTIST", let contentURL, contentURL.hasPrefix("/dj/") else { return nil }
        return String(contentURL.dropFirst(4)).lowercased()
    }
}

struct ResidentAdvisorEventList: Hashable, Sendable {
    let promoter: ScenePromoter?
    let venue: SceneVenue?
    let website: URL?
    let upcoming: [SceneEvent]
    let past: [SceneEvent]
    let topArtists: [SceneArtistRef]
}

enum ResidentAdvisorParser {
    static let festivalArtistThreshold = 40

    static func artistEvents(_ json: Any, count: Int, fetchedAt: Date) -> [Int: ResidentAdvisorArtistEvents] {
        guard let data = Self.data(json) else { return [:] }
        var results: [Int: ResidentAdvisorArtistEvents] = [:]
        for index in 0 ..< count {
            guard let row = data["a\(index)"] as? [String: Any], let artist = Self.artist(row) else { continue }
            let events = (row["events"] as? [[String: Any]] ?? []).compactMap { Self.event($0, fetchedAt: fetchedAt) }
            results[index] = ResidentAdvisorArtistEvents(artist: artist, events: events)
        }
        return results
    }

    static func profile(_ json: Any) -> ResidentAdvisorProfile? {
        guard let row = data(json)?["artist"] as? [String: Any], let artist = Self.artist(row) else { return nil }
        let related = (row["relatedArtists"] as? [[String: Any]] ?? []).compactMap(Self.artistRef)
        let labels = (row["labels"] as? [[String: Any]] ?? []).compactMap { label -> SceneLabelRef? in
            guard let name = label["name"] as? String else { return nil }
            return SceneLabelRef(name: name, raID: Self.string(label["id"]))
        }
        return ResidentAdvisorProfile(
            artist: artist,
            upcomingCount: (row["upcomingEventsCount"] as? NSNumber)?.intValue,
            related: related,
            labels: labels
        )
    }

    static func eventDetail(_ json: Any, fetchedAt: Date) -> SceneEvent? {
        guard let row = data(json)?["event"] as? [String: Any] else { return nil }
        return Self.event(row, fetchedAt: fetchedAt)
    }

    static func search(_ json: Any, count: Int) -> [Int: [ResidentAdvisorSearchHit]] {
        guard let data = Self.data(json) else { return [:] }
        var results: [Int: [ResidentAdvisorSearchHit]] = [:]
        for index in 0 ..< count {
            let rows = data["r\(index)"] as? [[String: Any]] ?? []
            results[index] = rows.compactMap { row in
                guard let id = Self.string(row["id"]), let value = row["value"] as? String,
                      let type = row["searchType"] as? String
                else { return nil }
                return ResidentAdvisorSearchHit(
                    id: id,
                    value: value,
                    type: type,
                    contentURL: row["contentUrl"] as? String,
                    areaName: row["areaName"] as? String,
                    countryCode: row["countryCode"] as? String
                )
            }
        }
        return results
    }

    static func promoter(_ json: Any, fetchedAt: Date) -> ResidentAdvisorEventList? {
        guard let row = data(json)?["promoter"] as? [String: Any], let id = string(row["id"]),
              let name = row["name"] as? String
        else { return nil }
        return ResidentAdvisorEventList(
            promoter: ScenePromoter(
                id: "ra:\(id)",
                name: name,
                isFestival: row["isFestival"] as? Bool == true,
                source: .residentAdvisor,
                url: URL(string: "https://ra.co/promoters/\(id)")
            ),
            venue: nil,
            website: (row["website"] as? String).flatMap(URL.init(string:)),
            upcoming: (row["upcoming"] as? [[String: Any]] ?? []).compactMap { Self.event($0, fetchedAt: fetchedAt) },
            past: (row["past"] as? [[String: Any]] ?? []).compactMap { Self.event($0, fetchedAt: fetchedAt) },
            topArtists: []
        )
    }

    static func venue(_ json: Any, fetchedAt: Date) -> ResidentAdvisorEventList? {
        guard let row = data(json)?["venue"] as? [String: Any], let venue = Self.venue(row) else { return nil }
        return ResidentAdvisorEventList(
            promoter: nil,
            venue: venue,
            website: nil,
            upcoming: (row["upcoming"] as? [[String: Any]] ?? []).compactMap { Self.event($0, fetchedAt: fetchedAt) },
            past: (row["past"] as? [[String: Any]] ?? []).compactMap { Self.event($0, fetchedAt: fetchedAt) },
            topArtists: (row["topArtists"] as? [[String: Any]] ?? []).compactMap(Self.artistRef)
        )
    }

    static func listings(_ json: Any, fetchedAt: Date) -> (total: Int, events: [SceneEvent]) {
        guard let listing = data(json)?["eventListings"] as? [String: Any] else { return (0, []) }
        let rows = listing["data"] as? [[String: Any]] ?? []
        let events = rows.compactMap { ($0["event"] as? [String: Any]).flatMap { Self.event($0, fetchedAt: fetchedAt) } }
        return ((listing["totalResults"] as? NSNumber)?.intValue ?? events.count, events)
    }

    static func areas(_ json: Any) -> [SceneHomePlace] {
        let rows = Self.data(json)?["areas"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let name = row["name"] as? String, let id = Self.string(row["id"]).flatMap(Int.init) else { return nil }
            let country = row["country"] as? [String: Any]
            return SceneHomePlace(
                name: name,
                countryCode: SceneIdentity.countryCode(fromRA: country?["urlCode"] as? String),
                raAreaID: id
            )
        }
    }

    static func event(_ row: [String: Any], fetchedAt: Date) -> SceneEvent? {
        guard let id = string(row["id"]), let title = row["title"] as? String else { return nil }
        let venue = (row["venue"] as? [String: Any]).flatMap(Self.venue)
        let promoters = (row["promoters"] as? [[String: Any]] ?? []).compactMap { promoter -> ScenePromoter? in
            guard let promoterID = Self.string(promoter["id"]), let name = promoter["name"] as? String else { return nil }
            return ScenePromoter(
                id: "ra:\(promoterID)",
                name: name,
                isFestival: promoter["isFestival"] as? Bool == true,
                source: .residentAdvisor,
                url: URL(string: "https://ra.co/promoters/\(promoterID)")
            )
        }
        var lineup: [SceneSlot] = []
        let artists = (row["artists"] as? [[String: Any]] ?? []).compactMap(Self.artistRef)
        if let markup = row["lineup"] as? String, !markup.isEmpty {
            lineup = ResidentAdvisorLineupParser.slots(markup, artists: artists)
        } else if !artists.isEmpty {
            lineup = artists.enumerated().map { SceneSlot(artist: $1, order: $0) }
        }
        let start = (row["date"] as? String).flatMap(SceneDay.init(isoPrefix:))
        let end = (row["endTime"] as? String).flatMap(SceneDay.init(isoPrefix:))
        let isFestival = row["isFestival"] as? Bool == true
            || row["isMultiDayEvent"] as? Bool == true
            || promoters.contains(where: \.isFestival)
            || artists.count >= Self.festivalArtistThreshold
        let contentURL = (row["contentUrl"] as? String).flatMap { URL(string: "https://ra.co" + $0) }
        let children = (row["childEvents"] as? [[String: Any]] ?? []).compactMap { Self.string($0["id"]).map { "ra:\($0)" } }
        let hasDetail = row["lineup"] != nil || row["artists"] != nil
        return SceneEvent(
            id: "ra:\(id)",
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            day: start,
            endDay: end.flatMap { end in start.map { end > $0 ? end : $0 } },
            datePrecision: .localDay,
            startTime: Self.clock(row["startTime"] as? String),
            endTime: Self.clock(row["endTime"] as? String),
            venue: venue,
            promoters: promoters,
            isFestival: isFestival,
            lineup: lineup,
            hasFullLineup: hasDetail,
            artistCount: hasDetail ? max(artists.count, lineup.count) : nil,
            parentID: nil,
            parentTitle: nil,
            childIDs: children,
            stageName: nil,
            sources: [SceneSourceRecord(source: .residentAdvisor, url: contentURL, fetchedAt: fetchedAt)],
            infoURL: contentURL,
            officialURL: nil,
            flyerURL: (row["flyerFront"] as? String).flatMap(URL.init(string:))
        )
    }

    static func venue(_ row: [String: Any]) -> SceneVenue? {
        guard let name = row["name"] as? String else { return nil }
        let area = row["area"] as? [String: Any]
        let location = row["location"] as? [String: Any]
        var latitude = (location?["latitude"] as? NSNumber)?.doubleValue
        var longitude = (location?["longitude"] as? NSNumber)?.doubleValue
        if let lat = latitude, let lon = longitude, (abs(lat) < 0.0001 && abs(lon) < 0.0001) || lat.rounded() == lat && lon.rounded() == lon {
            latitude = nil
            longitude = nil
        }
        return SceneVenue(
            name: name,
            city: area?["name"] as? String,
            countryCode: SceneIdentity.countryCode(fromRA: (area?["country"] as? [String: Any])?["urlCode"] as? String),
            latitude: latitude,
            longitude: longitude,
            raID: Self.string(row["id"]),
            mbid: nil
        )
    }

    static func artist(_ row: [String: Any]) -> ResidentAdvisorArtist? {
        guard let id = string(row["id"]), let name = row["name"] as? String,
              let slug = row["urlSafeName"] as? String
        else { return nil }
        let aliases = (row["aliases"] as? String ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var seen = Set<String>()
        return ResidentAdvisorArtist(
            id: id,
            name: name,
            slug: slug.lowercased(),
            aliases: aliases.filter { seen.insert(SceneIdentity.key(for: $0)).inserted },
            discogs: row["discogs"] as? String,
            bandcamp: row["bandcamp"] as? String,
            imageURL: (row["image"] as? String).flatMap(URL.init(string:)),
            countryCode: SceneIdentity.countryCode(fromRA: (row["country"] as? [String: Any])?["urlCode"] as? String)
        )
    }

    static func artistRef(_ row: [String: Any]) -> SceneArtistRef? {
        guard let name = row["name"] as? String else { return nil }
        return SceneArtistRef(name: name, raID: Self.string(row["id"]), raSlug: (row["urlSafeName"] as? String)?.lowercased())
    }

    static func clock(_ text: String?) -> String? {
        guard let text, let tIndex = text.firstIndex(of: "T") else { return nil }
        let time = text[text.index(after: tIndex)...].prefix(5)
        return time.count == 5 ? String(time) : nil
    }

    private static func data(_ json: Any) -> [String: Any]? {
        (json as? [String: Any])?["data"] as? [String: Any]
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String {
            return text
        }
        return (value as? NSNumber)?.stringValue
    }
}

enum ResidentAdvisorLineupParser {
    private static let tagPattern = #"<artist id="(\d+)">(.*?)</artist>"#
    private static let b2bPattern = #"\s+(?:&|b2b|B2B|b3b|B3B|vs\.?|VS\.?)\s+"#
    private static let listPattern = #"\s*,\s*"#

    static func slots(_ markup: String, artists: [SceneArtistRef] = []) -> [SceneSlot] {
        let byID = Dictionary(artists.compactMap { ref in ref.raID.map { ($0, ref) } }, uniquingKeysWith: { first, _ in first })
        var slots: [SceneSlot] = []
        var stage: String?
        let lines = Self.decode(markup).components(separatedBy: .newlines)
        for (lineIndex, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let plain = Self.stripTags(line).trimmingCharacters(in: .whitespaces)
            if !line.contains("<artist"), plain.hasSuffix(":"), plain.count <= 60 {
                stage = String(plain.dropLast()).trimmingCharacters(in: .whitespaces)
                continue
            }
            for (partIndex, part) in Self.split(line, pattern: Self.listPattern).enumerated() {
                let plainPart = Self.stripTags(part).trimmingCharacters(in: .whitespaces)
                let isLive = plainPart.range(of: #"(?i)\(live\)|\blive$"#, options: .regularExpression) != nil
                let entries = Self.split(part, pattern: Self.b2bPattern).compactMap { Self.entry(from: $0, byID: byID) }
                let group = entries.count > 1 ? lineIndex * 100 + partIndex : nil
                for entry in entries {
                    slots.append(SceneSlot(
                        artist: entry.artist,
                        unlinkedName: entry.artist == nil ? entry.name : nil,
                        stage: stage,
                        start: nil,
                        end: nil,
                        isLive: isLive,
                        b2bGroup: group,
                        order: slots.count
                    ))
                }
            }
        }
        return slots
    }

    private static func split(_ line: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [line] }
        var protected = line
        var tags: [String] = []
        if let tagRegex = try? NSRegularExpression(pattern: Self.tagPattern) {
            let matches = tagRegex.matches(in: line, range: NSRange(line.startIndex..., in: line)).reversed()
            for match in matches {
                guard let range = Range(match.range, in: protected) else { continue }
                tags.insert(String(protected[range]), at: 0)
                protected.replaceSubrange(range, with: "\u{1}\(matches.count - tags.count)\u{1}")
            }
        }
        let nsRange = NSRange(protected.startIndex..., in: protected)
        var pieces: [String] = []
        var cursor = protected.startIndex
        for match in regex.matches(in: protected, range: nsRange) {
            guard let range = Range(match.range, in: protected) else { continue }
            pieces.append(String(protected[cursor ..< range.lowerBound]))
            cursor = range.upperBound
        }
        pieces.append(String(protected[cursor...]))
        return pieces.map { piece in
            var restored = piece
            for (index, tag) in tags.enumerated() {
                restored = restored.replacingOccurrences(of: "\u{1}\(index)\u{1}", with: tag)
            }
            return restored
        }
    }

    private static func entry(from segment: String, byID: [String: SceneArtistRef]) -> (artist: SceneArtistRef?, name: String)? {
        if let regex = try? NSRegularExpression(pattern: tagPattern),
           let match = regex.firstMatch(in: segment, range: NSRange(segment.startIndex..., in: segment)),
           let idRange = Range(match.range(at: 1), in: segment),
           let nameRange = Range(match.range(at: 2), in: segment)
        {
            let id = String(segment[idRange])
            let name = Self.stripTags(String(segment[nameRange])).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            let known = byID[id]
            return (SceneArtistRef(name: name, raID: id, raSlug: known?.raSlug), name)
        }
        var text = Self.stripTags(segment)
        for pattern in [#"(?i)\s+pres\..*$"#, #"(?i)\s*\(live\)"#, #"(?i)\s+live$"#, #"[()\[\]]"#] {
            text = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !text.isEmpty, text.count <= 60 else { return nil }
        return (nil, text)
    }

    private static func stripTags(_ text: String) -> String {
        text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
    }

    private static func decode(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
    }
}
