import Foundation

struct BandcampRecommendation: Identifiable, Hashable, Sendable {
    let item: BandcampItem
    let artistID: String?
    let supportersText: String?
    let comment: String?
    let commentAuthor: String?
    let previewTrack: BandcampTrack?

    var id: String {
        self.item.id
    }
}

struct BandcampSupporter: Identifiable, Hashable, Sendable {
    let fan: BandcampItem
    let review: String?

    var id: String {
        self.fan.id
    }
}

struct BandcampSimilarSeller: Identifiable, Hashable, Sendable {
    let item: BandcampItem
    let occurrences: Int

    var id: String {
        self.item.id
    }
}

enum BandcampRecommendationsParser {
    static func recommendations(fromAlbumHTML html: String) -> [BandcampRecommendation] {
        let pattern = #"<li class="recommended-album[^"]*"(.*?)</li>"#
        return Self.groups(pattern, in: html).compactMap { groups in
            guard let block = groups.first else { return nil }
            return Self.recommendation(from: block)
        }
    }

    static func recommendation(from block: String) -> BandcampRecommendation? {
        guard let albumID = Self.first(#"data-albumid="(\d+)""#, in: block),
              let href = Self.first(#"<a class="album-link" href="([^"]+)""#, in: block),
              let url = URL(string: BandcampParser.unescape(href))
        else { return nil }
        let cleanURL = BandcampClient.stripTracking(url)
        let title = Self.first(#"data-albumtitle="([^"]*)""#, in: block).map(BandcampParser.unescape) ?? ""
        let artist = Self.first(#"data-artist="([^"]*)""#, in: block).map(BandcampParser.unescape)
        let art = Self.first(#"<img class="album-art" src="([^"]+)""#, in: block)
            .map { $0.replacingOccurrences(of: #"_1x1_\d+\.jpg$"#, with: "_5.jpg", options: .regularExpression) }
            .flatMap(URL.init(string:))
        let supporters = Self.first(#"<p class="supporters-text">\s*(.*?)\s*</p>"#, in: block).map(BandcampParser.unescape)
        let comment = Self.first(#"<span class="comment-contents">(.*?)</span>"#, in: block)
            .map { BandcampParser.unescape($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        let author = Self.first(#"<span class="comment-author">(.*?)</span>"#, in: block).map(BandcampParser.unescape)

        let item = BandcampItem(
            id: "rec-a\(albumID)",
            kind: .album,
            title: title,
            artist: artist,
            url: cleanURL,
            artURL: art,
            subtitle: supporters,
            tralbumKey: "a\(albumID)"
        )
        var preview: BandcampTrack?
        if let trackID = Self.first(#"data-trackid="(\d+)""#, in: block),
           let audio = Self.first(#"data-audiourl="([^"]+)""#, in: block),
           let data = BandcampParser.unescape(audio).data(using: .utf8),
           let files = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let stream = (files["mp3-128"] as? String).flatMap(URL.init(string:))
        {
            preview = BandcampTrack(
                id: trackID,
                title: title,
                artist: artist ?? "",
                trackNumber: nil,
                duration: 0,
                streamURL: stream,
                albumTitle: title,
                albumURL: cleanURL,
                artURL: art
            )
        }
        return BandcampRecommendation(
            item: item,
            artistID: Self.first(#"data-artistid="(\d+)""#, in: block),
            supportersText: supporters,
            comment: comment.flatMap { $0.isEmpty ? nil : $0 },
            commentAuthor: author,
            previewTrack: preview
        )
    }

    static func supporters(_ json: [String: Any]) -> [BandcampSupporter] {
        var reviews: [String: String] = [:]
        var ordered: [[String: Any]] = []
        for review in json["reviews"] as? [[String: Any]] ?? [] {
            if let fanID = (review["fan_id"] as? NSNumber)?.stringValue, let why = review["why"] as? String, !why.isEmpty {
                reviews[fanID] = why
            }
            ordered.append(review)
        }
        ordered += json["thumbs"] as? [[String: Any]] ?? []
        var seen = Set<String>()
        return ordered.compactMap { entry in
            guard let fanID = (entry["fan_id"] as? NSNumber)?.stringValue,
                  seen.insert(fanID).inserted,
                  let urlString = entry["url"] as? String,
                  let url = URL(string: urlString)
            else { return nil }
            let name = (entry["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? entry["username"] as? String ?? fanID
            let fan = BandcampItem(
                id: "fan-\(fanID)",
                kind: .fan,
                title: name,
                url: url,
                artURL: BandcampImage.image((entry["image_id"] as? NSNumber)?.int64Value, size: 42),
                tralbumKey: "f\(fanID)"
            )
            let why = reviews[fanID] ?? (entry["why"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return BandcampSupporter(fan: fan, review: why)
        }
    }

    static func similarSellers(
        from recommendations: [BandcampRecommendation],
        excludingHosts excluded: Set<String>,
        limit: Int = 18
    ) -> [BandcampSimilarSeller] {
        var tally: [String: (item: BandcampItem, count: Int, order: Int)] = [:]
        for (order, recommendation) in recommendations.enumerated() {
            guard let host = recommendation.item.url.host()?.lowercased(), !excluded.contains(host) else { continue }
            if let existing = tally[host] {
                tally[host] = (existing.item, existing.count + 1, existing.order)
                continue
            }
            let root = BandcampClient.bandRoot(of: recommendation.item.url)
            let artist = recommendation.item.artist ?? ""
            let isCompilation = artist.isEmpty || artist.lowercased().hasPrefix("various")
            let name = isCompilation ? Self.prettySubdomain(host) : artist
            let item = BandcampItem(
                id: "seller-\(host)",
                kind: isCompilation ? .label : .band,
                title: name,
                url: root,
                artURL: recommendation.item.artURL
            )
            tally[host] = (item, 1, order)
        }
        return tally.values
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.order < $1.order }
            .prefix(limit)
            .map { BandcampSimilarSeller(item: $0.item, occurrences: $0.count) }
    }

    static func prettySubdomain(_ host: String) -> String {
        let sub = host.replacingOccurrences(of: ".bandcamp.com", with: "")
        return sub.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    private static func first(_ pattern: String, in text: String) -> String? {
        Self.groups(pattern, in: text, limit: 1).first?.first
    }

    private static func groups(_ pattern: String, in text: String, limit: Int = .max) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        var output: [[String]] = []
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            var captured: [String] = []
            for index in 1 ..< max(match.numberOfRanges, 1) {
                if let range = Range(match.range(at: index), in: text) {
                    captured.append(String(text[range]))
                }
            }
            output.append(captured)
            if output.count >= limit {
                break
            }
        }
        return output
    }
}
