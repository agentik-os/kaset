import Foundation

struct BandcampShow: Codable, Hashable, Sendable {
    let day: SceneDay?
    let precision: SceneDatePrecision
    let venue: String
    let location: String?
    let infoURL: URL?

    var isFestival: Bool {
        self.infoURL?.path().contains("/festivals/") == true
    }

    var songkickID: String? {
        guard let infoURL, infoURL.host()?.lowercased().hasSuffix("songkick.com") == true else { return nil }
        let parts = infoURL.pathComponents.filter { $0 != "/" }
        if let index = parts.firstIndex(of: "id"), index + 1 < parts.count {
            return parts[index + 1].split(separator: "-").first.map(String.init)
        }
        if let index = parts.firstIndex(of: "concerts"), index + 1 < parts.count {
            return parts[index + 1].split(separator: "-").first.map(String.init)
        }
        return nil
    }
}

enum BandcampShowsParser {
    static func shows(json: [String: Any]) -> [BandcampShow] {
        let rows = json["shows"] as? [[String: Any]] ?? []
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return rows.compactMap { row in
            guard let venue = Self.nonEmpty(row["venue"] as? String) else { return nil }
            let day = (row["utc_date"] as? NSNumber).map { SceneDay(date: Date(timeIntervalSince1970: $0.doubleValue), calendar: calendar) }
            return BandcampShow(
                day: day,
                precision: day == nil ? .inferredYear : .localDay,
                venue: venue,
                location: Self.nonEmpty(row["loc"] as? String),
                infoURL: (row["uri"] as? String).flatMap(URL.init(string:)).map(BandcampClient.stripTracking)
            )
        }
    }

    static func shows(html: String, today: SceneDay) -> [BandcampShow] {
        guard let blockStart = html.range(of: "id=\"showography\"") else { return [] }
        let tail = html[blockStart.upperBound...]
        let block = tail.range(of: "</ul>").map { tail[..<$0.lowerBound] } ?? tail
        var shows: [BandcampShow] = []
        var cursor = today.year
        var previous: (month: Int, day: Int)?
        for item in block.components(separatedBy: "<li").dropFirst() {
            guard let venue = Self.text(in: item, className: "showVenue") else { continue }
            let dateText = Self.text(in: item, className: "showDate")
            var day: SceneDay?
            if let parsed = dateText.flatMap(Self.monthDay) {
                if previous == nil {
                    let candidate = SceneDay(year: cursor, month: parsed.month, day: parsed.day)
                    if let delta = today.days(from: candidate, calendar: Self.utcCalendar), delta > 1 {
                        cursor += 1
                    }
                } else if let previous, (parsed.month, parsed.day) < (previous.month, previous.day) {
                    cursor += 1
                }
                previous = parsed
                day = SceneDay(year: cursor, month: parsed.month, day: parsed.day)
            }
            shows.append(BandcampShow(
                day: day,
                precision: .inferredYear,
                venue: venue,
                location: Self.text(in: item, className: "showLoc"),
                infoURL: Self.href(in: item).flatMap(URL.init(string:)).map(BandcampClient.stripTracking)
            ))
        }
        return shows
    }

    static func events(from shows: [BandcampShow], artist: SceneArtistRef, pageURL: URL, fetchedAt: Date) -> [SceneEvent] {
        shows.map { show in
            let place = show.location.map(SceneIdentity.split(location:))
            let venue = SceneVenue(name: show.venue, city: place?.city, countryCode: place?.countryCode)
            let id = if let songkick = show.songkickID {
                "sk:\(songkick)"
            } else {
                "bc:\(SceneIdentity.normalize(artist.name))|\(show.day?.isoString ?? "")|\(SceneIdentity.normalize(show.venue))"
            }
            return SceneEvent(
                id: id,
                title: show.venue,
                day: show.day,
                endDay: nil,
                datePrecision: show.precision,
                venue: venue,
                isFestival: show.isFestival,
                lineup: [SceneSlot(artist: artist, order: 0)],
                hasFullLineup: false,
                sources: [SceneSourceRecord(source: .bandcamp, url: pageURL, fetchedAt: fetchedAt)],
                infoURL: show.infoURL
            )
        }
    }

    static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    static func monthDay(_ text: String) -> (month: Int, day: Int)? {
        let parts = text.lowercased().split(whereSeparator: { $0 == " " || $0 == "." }).map(String.init)
        guard parts.count >= 2 else { return nil }
        if let month = Self.months.firstIndex(where: { parts[0].hasPrefix($0) }), let day = Int(parts[1]), (1 ... 31).contains(day) {
            return (month + 1, day)
        }
        if let day = Int(parts[0]), let month = Self.months.firstIndex(where: { parts[1].hasPrefix($0) }), (1 ... 31).contains(day) {
            return (month + 1, day)
        }
        return nil
    }

    private static func text(in item: String, className: String) -> String? {
        guard let classRange = item.range(of: "class=\"\(className)") ?? item.range(of: "\(className) ") else { return nil }
        let after = item[classRange.upperBound...]
        guard let open = after.firstIndex(of: ">") else { return nil }
        let rest = after[after.index(after: open)...]
        guard let close = rest.range(of: "</div>") else { return nil }
        let raw = String(rest[..<close.lowerBound])
        let stripped = raw.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        return Self.nonEmpty(Self.decode(stripped))
    }

    private static func href(in item: String) -> String? {
        guard let range = item.range(of: "href=\"") else { return nil }
        let rest = item[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return Self.decode(String(rest[..<end]))
    }

    private static func decode(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
