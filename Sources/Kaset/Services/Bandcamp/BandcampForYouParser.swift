import Foundation

enum BandcampForYouParser {
    static let tagStoplist: Set<String> = ["electronic", "dance", "music", "vinyl", "album", "ep", "lp", "single"]

    private static let quotedTitlePatterns = [
        "“[^”]*”",
        "«[^»]*»",
        "「[^」]*」",
        "『[^』]*』",
        "„[^“”]*[“”]",
        "‘[^’]*’",
        "\"[^\"]*\"",
    ]

    static func supportersCount(from text: String?) -> Int? {
        guard var text, !text.isEmpty else { return nil }
        for pattern in Self.quotedTitlePatterns {
            text = text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        let separators = ",.\u{00A0}\u{202F}\u{2009} '’"
        let pattern = "\\d{1,3}(?:[\(separators)]\\d{3})+(?!\\d)|\\d+"
        guard let range = text.range(of: pattern, options: .regularExpression) else { return nil }
        let digits = text[range].filter(\.isASCII).filter(\.isNumber)
        return Int(digits)
    }

    static func isVinylPackageTitle(_ title: String) -> Bool {
        let lower = title.lowercased()
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "″", with: "\"")
        if lower.contains("vinyl") || lower.contains("dubplate") {
            return true
        }
        let patterns = [
            #"\blp\b"#,
            #"\b(7|10|12)\s?(\"|inch|in\b)"#,
            #"\bx\s?12\b"#,
            #"\b\d+\s?x\s?(7|10|12)\b"#,
        ]
        return patterns.contains { lower.range(of: $0, options: .regularExpression) != nil }
    }

    static func tralbumDetails(_ json: [String: Any], now: Date = .now) -> BandcampTralbumDetails? {
        guard json["error"] as? Bool != true,
              let itemID = (json["id"] as? NSNumber)?.int64Value,
              let urlString = json["bandcamp_url"] as? String,
              let rawURL = URL(string: urlString),
              rawURL.host() != nil
        else { return nil }
        let url = BandcampClient.stripTracking(rawURL)
        let type = (json["type"] as? String).flatMap(\.first).map(String.init) ?? "a"
        let band = json["band"] as? [String: Any]
        guard let bandID = (band?["band_id"] as? NSNumber)?.int64Value else { return nil }
        let title = (json["title"] as? String) ?? ""
        let sellerName = (band?["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let artist = (json["tralbum_artist"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? sellerName ?? ""
        let artURL = BandcampImage.art((json["art_id"] as? NSNumber)?.int64Value, size: 5)
        let tags: [BandcampForYouTag] = (json["tags"] as? [[String: Any]] ?? []).compactMap { tag in
            guard let name = tag["name"] as? String, !name.isEmpty else { return nil }
            let slug = (tag["norm_name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? BandcampParser.normalizedTag(name)
            return BandcampForYouTag(name: name, slug: slug, isLocation: tag["isloc"] as? Bool == true)
        }
        let packages = json["package_details_lite"] as? [String: Any] ?? [:]
        let vinylTitles = packages.keys.sorted().compactMap { key -> String? in
            guard let title = (packages[key] as? [String: Any])?["title"] as? String,
                  Self.isVinylPackageTitle(title)
            else { return nil }
            return title
        }
        let featuredID = (json["featured_track_id"] as? NSNumber)?.int64Value
        let tracks = json["tracks"] as? [[String: Any]] ?? []
        let streamable = tracks.filter { Self.streamURL(of: $0) != nil }
        let featuredRow = streamable.first { ($0["track_id"] as? NSNumber)?.int64Value == featuredID } ?? streamable.first
        let featured = featuredRow.flatMap { row -> BandcampTrack? in
            guard let stream = Self.streamURL(of: row), let trackID = (row["track_id"] as? NSNumber)?.stringValue else {
                return nil
            }
            let trackArtist = (row["band_name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? artist
            return BandcampTrack(
                id: trackID,
                title: row["title"] as? String ?? title,
                artist: trackArtist,
                trackNumber: (row["track_num"] as? NSNumber)?.intValue,
                duration: (row["duration"] as? NSNumber)?.doubleValue ?? 0,
                streamURL: stream,
                albumTitle: title,
                albumURL: url,
                artURL: artURL
            )
        }
        return BandcampTralbumDetails(
            key: "\(type)\(itemID)",
            url: url,
            title: title,
            artist: artist,
            sellerName: sellerName,
            bandID: bandID,
            label: (json["label"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            releaseDate: (json["release_date"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) },
            isPreorder: json["is_preorder"] as? Bool == true,
            tags: tags,
            vinylTitles: vinylTitles,
            merchSoldOut: json["merch_sold_out"] as? Bool == true,
            featured: featured,
            artURL: artURL,
            fetchedAt: now
        )
    }

    private static func streamURL(of row: [String: Any]) -> URL? {
        ((row["streaming_url"] as? [String: Any])?["mp3-128"] as? String).flatMap(URL.init(string:))
    }

    static func discoverPick(
        _ json: [String: Any],
        tag: BandcampForYouTag?,
        slice: String,
        now: Date = .now
    ) -> BandcampForYouPick? {
        guard let itemID = (json["itemId"] as? NSNumber)?.int64Value,
              let title = json["title"] as? String,
              let urlString = json["itemUrl"] as? String,
              let rawURL = URL(string: urlString)
        else { return nil }
        let url = BandcampClient.stripTracking(rawURL)
        let type = (json["itemType"] as? String) == "t" ? "t" : "a"
        let key = "\(type)\(itemID)"
        let image = json["primaryImage"] as? [String: Any]
        let imageID = (image?["imageId"] as? NSNumber)?.int64Value
        let artURL = image?["isArt"] as? Bool == false
            ? BandcampImage.image(imageID, size: 5)
            : BandcampImage.art(imageID, size: 5)
        let artist = (json["albumArtist"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? json["bandName"] as? String
        let packages = json["packageInfo"] as? [[String: Any]] ?? []
        let isVinyl = packages.contains { package in
            (package["format"] as? String)?.lowercased() == "vinyl"
                || (package["typeId"] as? NSNumber)?.intValue == BandcampFormat.vinyl.rawValue
        }
        let releaseDate = (json["releaseDate"] as? String).flatMap(Self.discoverDate)
        let player = json["playerData"] as? [String: Any]
        var preview: BandcampTrack?
        if let player, player["isStreamingDisabled"] as? Bool != true,
           let stream = (player["streamUrl"] as? String).flatMap(URL.init(string:))
        {
            preview = BandcampTrack(
                id: (player["id"] as? NSNumber)?.stringValue ?? key,
                title: player["title"] as? String ?? title,
                artist: (player["artistName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? artist ?? "",
                trackNumber: nil,
                duration: (player["duration"] as? NSNumber)?.doubleValue ?? 0,
                streamURL: stream,
                albumTitle: title,
                albumURL: url,
                artURL: artURL
            )
        }
        let item = BandcampItem(
            id: "fy-d-\(key)",
            kind: type == "t" ? .track : .album,
            title: title,
            artist: artist,
            url: url,
            artURL: artURL,
            tralbumKey: key
        )
        var pick = BandcampForYouPick(
            id: key,
            item: item,
            artistID: (json["bandId"] as? NSNumber)?.stringValue,
            preview: preview,
            reasons: [],
            source: .discover(tag: tag, slice: slice),
            previewFetchedAt: now
        )
        pick.releaseDate = releaseDate
        pick.isVinyl = isVinyl
        pick.isPreorder = json["isAlbumPreorder"] as? Bool == true
        return pick
    }

    static func discoverDate(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss 'UTC'"
        return formatter.date(from: string)
    }

    static func seedTags(_ tags: [BandcampTag], sellerName: String?, host: String? = nil) -> [BandcampForYouTag] {
        var sellers = Set<String>()
        if let sellerName {
            sellers.insert(Self.compact(sellerName))
        }
        if let host, host.hasSuffix(".bandcamp.com") {
            sellers.insert(Self.compact(String(host.dropLast(".bandcamp.com".count))))
        }
        sellers.remove("")
        var seen = Set<String>()
        return tags.compactMap { tag in
            let slug = tag.slug.isEmpty ? BandcampParser.normalizedTag(tag.name) : tag.slug
            guard !slug.isEmpty,
                  !Self.tagStoplist.contains(slug),
                  !sellers.contains(Self.compact(slug)),
                  !Self.looksLikeLocation(tag.name),
                  seen.insert(slug).inserted
            else { return nil }
            return BandcampForYouTag(name: tag.name, slug: slug, isLocation: false)
        }
    }

    private static func compact(_ text: String) -> String {
        BandcampParser.normalizedTag(text).replacingOccurrences(of: "-", with: "")
    }

    static func looksLikeLocation(_ name: String) -> Bool {
        guard let first = name.first else { return false }
        return first.isUppercase
    }

    static func recommendationPicks(
        _ recommendations: [BandcampRecommendation],
        now: Date = .now
    ) -> [(pick: BandcampForYouPick, position: Int)] {
        recommendations.enumerated().compactMap { position, recommendation in
            guard let key = recommendation.item.tralbumKey else { return nil }
            var pick = BandcampForYouPick(
                id: key,
                item: recommendation.item,
                artistID: recommendation.artistID,
                preview: recommendation.previewTrack,
                supportersCount: Self.supportersCount(from: recommendation.supportersText),
                reasons: [],
                source: .discover(tag: nil, slice: "top"),
                previewFetchedAt: now
            )
            if let comment = recommendation.comment {
                pick.reasons = [.fanQuote(text: comment, author: recommendation.commentAuthor)]
            }
            return (pick, position)
        }
    }
}
