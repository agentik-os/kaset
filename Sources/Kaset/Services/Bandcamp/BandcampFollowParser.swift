import Foundation

enum BandcampFollowParser {
    static func discography(_ json: [String: Any]) -> [BandcampDiscographyEntry] {
        let rows = json["discography"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let itemID = (row["item_id"] as? NSNumber)?.int64Value,
                  let title = row["title"] as? String,
                  let bandID = (row["band_id"] as? NSNumber)?.int64Value
            else { return nil }
            let artist = (row["artist_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? row["band_name"] as? String
                ?? ""
            return BandcampDiscographyEntry(
                itemID: itemID,
                isTrack: row["item_type"] as? String == "track",
                title: title,
                artist: artist,
                bandID: bandID,
                artID: (row["art_id"] as? NSNumber)?.int64Value,
                releaseDate: (row["release_date"] as? String).flatMap(BandcampParser.pageDate)
            )
        }
    }

    static func newest(_ entries: [BandcampDiscographyEntry], limit: Int) -> [BandcampDiscographyEntry] {
        Array(Self.sortedNewestFirst(entries, date: \.releaseDate).prefix(max(limit, 0)))
    }

    static func tralbumSummary(_ json: [String: Any]) -> BandcampTralbumSummary? {
        guard json["error"] as? Bool != true,
              let urlString = json["bandcamp_url"] as? String,
              let url = URL(string: urlString),
              url.host() != nil
        else { return nil }
        return BandcampTralbumSummary(
            url: BandcampClient.stripTracking(url),
            title: (json["title"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            releaseDate: (json["release_date"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) },
            isPreorder: json["is_preorder"] as? Bool == true
        )
    }

    static func release(
        entry: BandcampDiscographyEntry,
        summary: BandcampTralbumSummary,
        sourceName: String,
        now: Date = .now
    ) -> BandcampFollowRelease {
        let date = entry.releaseDate ?? summary.releaseDate
        let isPreorder = summary.isPreorder || (date.map { $0 > now } ?? false)
        let parts: [String?] = [
            isPreorder ? String(localized: "Pre-order") : nil,
            date?.formatted(date: .abbreviated, time: .omitted),
            sourceName != entry.artist ? sourceName : nil,
        ]
        let subtitle = parts.compactMap(\.self).joined(separator: " · ")
        let item = BandcampItem(
            id: "follow-\(entry.key)",
            kind: entry.isTrack ? .track : .album,
            title: summary.title ?? entry.title,
            artist: entry.artist,
            url: summary.url,
            artURL: BandcampImage.art(entry.artID, size: 5),
            subtitle: subtitle.isEmpty ? nil : subtitle,
            tralbumKey: entry.key
        )
        return BandcampFollowRelease(item: item, releaseDate: date, isPreorder: isPreorder, sourceName: sourceName)
    }

    static func merge(_ lists: [[BandcampFollowRelease]]) -> [BandcampFollowRelease] {
        var seen = Set<String>()
        var merged: [BandcampFollowRelease] = []
        for list in lists {
            for release in list where seen.insert(release.id).inserted {
                merged.append(release)
            }
        }
        return Self.sortedNewestFirst(merged, date: \.releaseDate)
    }

    private static func sortedNewestFirst<Element>(_ elements: [Element], date: (Element) -> Date?) -> [Element] {
        elements.enumerated().sorted { lhs, rhs in
            switch (date(lhs.element), date(rhs.element)) {
            case let (left?, right?) where left != right:
                left > right
            case (.some, nil):
                true
            case (nil, .some):
                false
            default:
                lhs.offset < rhs.offset
            }
        }.map(\.element)
    }
}
