import Foundation

struct MusicBrainzArtistDetail: Hashable, Sendable {
    let mbid: String
    let name: String
    let countryCode: String?
    let disambiguation: String?
    let urls: [String: [String]]
    let personNames: [String]
    let groups: [String]
    let members: [String]
    let aliases: [String]
    let events: [MusicBrainzEventLink]

    var allURLs: [String] {
        self.urls.values.flatMap(\.self)
    }

    var raSlug: String? {
        self.allURLs.lazy.compactMap(SceneIdentityResolver.raSlug(fromURL:)).first
    }

    var discogsID: Int? {
        self.allURLs.lazy.compactMap(SceneIdentityResolver.discogsArtistID(fromURL:)).first
    }

    var bandcampURL: URL? {
        (self.urls["bandcamp"] ?? []).first.flatMap(URL.init(string:))
    }

    var songkickURL: URL? {
        (self.urls["songkick"] ?? []).first.flatMap(URL.init(string:))
    }
}

struct MusicBrainzEventLink: Hashable, Sendable {
    let id: String
    let name: String
    let day: SceneDay?
    let role: String
    let time: String?
}

enum MusicBrainzParser {
    static let mainPerformer = "main performer"
    static let supportAct = "support act"

    static func artistSearch(_ json: Any) -> [SceneMusicBrainzCandidate] {
        guard let root = json as? [String: Any], let artists = root["artists"] as? [[String: Any]] else { return [] }
        return artists.compactMap { row in
            guard let id = row["id"] as? String, let name = row["name"] as? String else { return nil }
            return SceneMusicBrainzCandidate(
                mbid: id,
                name: name,
                score: (row["score"] as? NSNumber)?.intValue ?? 0,
                countryCode: row["country"] as? String,
                disambiguation: Self.nonEmpty(row["disambiguation"] as? String)
            )
        }
    }

    static func urlLookupArtists(_ json: Any) -> [SceneMusicBrainzCandidate] {
        guard let root = json as? [String: Any], root["error"] == nil,
              let relations = root["relations"] as? [[String: Any]]
        else { return [] }
        return relations.compactMap { relation in
            guard let artist = relation["artist"] as? [String: Any],
                  let id = artist["id"] as? String,
                  let name = artist["name"] as? String
            else { return nil }
            return SceneMusicBrainzCandidate(
                mbid: id,
                name: name,
                score: 100,
                countryCode: artist["country"] as? String,
                disambiguation: Self.nonEmpty(artist["disambiguation"] as? String)
            )
        }
    }

    static func artistDetail(_ json: Any) -> MusicBrainzArtistDetail? {
        guard let root = json as? [String: Any],
              let id = root["id"] as? String,
              let name = root["name"] as? String
        else { return nil }
        let relations = root["relations"] as? [[String: Any]] ?? []
        var urls: [String: [String]] = [:]
        var persons: [String] = []
        var groups: [String] = []
        var members: [String] = []
        var events: [MusicBrainzEventLink] = []
        for relation in relations {
            let type = relation["type"] as? String ?? ""
            let direction = relation["direction"] as? String ?? ""
            if let url = (relation["url"] as? [String: Any])?["resource"] as? String {
                urls[type, default: []].append(url)
            } else if let artist = (relation["artist"] as? [String: Any])?["name"] as? String {
                switch (type, direction) {
                case ("is person", _): persons.append(artist)
                case ("member of band", "forward"): groups.append(artist)
                case ("member of band", "backward"): members.append(artist)
                default: break
                }
            } else if let event = relation["event"] as? [String: Any], let eventID = event["id"] as? String,
                      let eventName = event["name"] as? String
            {
                events.append(MusicBrainzEventLink(
                    id: eventID,
                    name: eventName,
                    day: Self.day(event["life-span"]),
                    role: type,
                    time: Self.nonEmpty((relation["attribute-values"] as? [String: Any])?["time"] as? String)
                ))
            }
        }
        let aliases = (root["aliases"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        return MusicBrainzArtistDetail(
            mbid: id,
            name: name,
            countryCode: root["country"] as? String,
            disambiguation: Self.nonEmpty(root["disambiguation"] as? String),
            urls: urls,
            personNames: persons,
            groups: groups,
            members: members,
            aliases: aliases,
            events: events
        )
    }

    static func eventsBrowse(_ json: Any, fetchedAt: Date) -> [SceneEvent] {
        guard let root = json as? [String: Any], let rows = root["events"] as? [[String: Any]] else { return [] }
        return rows.compactMap { Self.event($0, fetchedAt: fetchedAt) }
    }

    static func event(_ json: Any, fetchedAt: Date) -> SceneEvent? {
        guard let row = json as? [String: Any],
              let id = row["id"] as? String,
              let name = row["name"] as? String
        else { return nil }
        let relations = row["relations"] as? [[String: Any]] ?? []
        var lineup: [SceneSlot] = []
        var venue: SceneVenue?
        var parentID: String?
        var parentTitle: String?
        var children: [String] = []
        var official: URL?
        var raEvent: URL?
        for relation in relations {
            let type = relation["type"] as? String ?? ""
            let direction = relation["direction"] as? String ?? ""
            if let artist = relation["artist"] as? [String: Any], let artistName = artist["name"] as? String,
               type == Self.mainPerformer || type == Self.supportAct
            {
                let times = Self.timeRange((relation["attribute-values"] as? [String: Any])?["time"] as? String)
                lineup.append(SceneSlot(
                    artist: SceneArtistRef(name: artistName, mbid: artist["id"] as? String),
                    unlinkedName: nil,
                    stage: nil,
                    start: times.start,
                    end: times.end,
                    isLive: false,
                    b2bGroup: nil,
                    order: lineup.count
                ))
            } else if let place = relation["place"] as? [String: Any], type == "held at" {
                venue = Self.venue(place)
            } else if let event = relation["event"] as? [String: Any], type == "parts", let eventID = event["id"] as? String {
                if direction == "backward" {
                    parentID = "mb:\(eventID)"
                    parentTitle = event["name"] as? String
                } else {
                    children.append("mb:\(eventID)")
                }
            } else if let url = (relation["url"] as? [String: Any])?["resource"] as? String {
                if type == "official homepage" {
                    official = URL(string: url)
                } else if url.contains("ra.co/events/") {
                    raEvent = URL(string: url)
                }
            }
        }
        lineup.sort { ($0.start ?? "99", $0.order) < ($1.start ?? "99", $1.order) }
        lineup = lineup.enumerated().map { index, slot in
            var slot = slot
            slot.order = index
            return slot
        }
        let stageName = Self.stageName(eventName: name, parentTitle: parentTitle)
        if let stageName {
            lineup = lineup.map { slot in
                var slot = slot
                slot.stage = stageName
                return slot
            }
        }
        let isFestival = (row["type"] as? String) == "Festival"
        let pageURL = URL(string: "https://musicbrainz.org/event/\(id)")
        return SceneEvent(
            id: "mb:\(id)",
            title: name,
            day: Self.day(row["life-span"]),
            endDay: Self.endDay(row["life-span"]),
            datePrecision: .localDay,
            startTime: Self.nonEmpty(row["time"] as? String),
            endTime: nil,
            venue: venue,
            promoters: [],
            isFestival: isFestival,
            lineup: lineup,
            hasFullLineup: !lineup.isEmpty,
            artistCount: lineup.isEmpty ? nil : lineup.count,
            parentID: parentID,
            parentTitle: parentTitle,
            childIDs: children,
            stageName: stageName,
            sources: [SceneSourceRecord(source: .musicBrainz, url: pageURL, fetchedAt: fetchedAt)],
            infoURL: raEvent ?? pageURL,
            officialURL: official
        )
    }

    static func venue(_ place: [String: Any]) -> SceneVenue? {
        guard let name = place["name"] as? String else { return nil }
        let area = place["area"] as? [String: Any]
        let coordinates = place["coordinates"] as? [String: Any]
        return SceneVenue(
            name: name,
            city: area?["name"] as? String,
            countryCode: SceneIdentity.countryCode(fromISO3166_2: area?["iso-3166-2-codes"] as? [String] ?? [])
                ?? (area?["iso-3166-1-codes"] as? [String])?.first,
            latitude: Self.double(coordinates?["latitude"]),
            longitude: Self.double(coordinates?["longitude"]),
            raID: nil,
            mbid: place["id"] as? String
        )
    }

    static func stageName(eventName: String, parentTitle: String?) -> String? {
        if let range = eventName.range(of: ": ", options: .backwards) {
            let suffix = String(eventName[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !suffix.isEmpty, parentTitle != nil {
                return suffix
            }
        }
        return nil
    }

    static func timeRange(_ text: String?) -> (start: String?, end: String?) {
        guard let text = nonEmpty(text) else { return (nil, nil) }
        let parts = text.components(separatedBy: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        let start = parts.first.flatMap(Self.nonEmpty)
        let end = parts.count > 1 ? Self.nonEmpty(parts[1]) : nil
        return (start, end)
    }

    static func day(_ lifeSpan: Any?) -> SceneDay? {
        ((lifeSpan as? [String: Any])?["begin"] as? String).flatMap(SceneDay.init(isoPrefix:))
    }

    static func endDay(_ lifeSpan: Any?) -> SceneDay? {
        ((lifeSpan as? [String: Any])?["end"] as? String).flatMap(SceneDay.init(isoPrefix:))
    }

    private static func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let text = value as? String {
            return Double(text)
        }
        return nil
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
