import Foundation

enum BandcampLinksParser {
    static func tagLinks(fromHTML html: String) -> [BandcampTag] {
        var seen = Set<String>()
        var tags: [BandcampTag] = []
        for groups in Self.groups(#"<a class="tag" href="([^"]*)"\s*>([^<]+)</a>"#, in: html) where groups.count == 2 {
            let name = BandcampParser.unescape(groups[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let slug = Self.tagSlug(href: BandcampParser.unescape(groups[0])) ?? BandcampParser.normalizedTag(name)
            guard !slug.isEmpty, seen.insert(slug).inserted else { continue }
            tags.append(BandcampTag(name: name, slug: slug))
        }
        return tags
    }

    static func labelArtists(fromHTML html: String) -> [BandcampItem] {
        let pattern = #"<li class='artists-grid-item[^']*'[^>]*?data-item-id='(\d+)'>(.*?)</li>"#
        var seen = Set<String>()
        var artists: [BandcampItem] = []
        for groups in Self.groups(pattern, in: html) where groups.count == 2 {
            let id = groups[0]
            let body = groups[1]
            guard let href = Self.first(#"<a href='([^']+)'"#, in: body),
                  let url = URL(string: BandcampParser.unescape(href)),
                  url.host() != nil,
                  let rawName = Self.first(#"<div class="artists-grid-name">([^<]+)</div>"#, in: body)
            else { continue }
            let name = BandcampParser.unescape(rawName).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(id).inserted else { continue }
            let location = Self.first(#"<div class="artists-grid-location secondaryText">([^<]+)</div>"#, in: body)
                .map { BandcampParser.unescape($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .flatMap { $0.isEmpty ? nil : $0 }
            let image = Self.first(#"data-original="([^"]+)""#, in: body)
                ?? Self.first(#"<img src="(https://[^"]+)""#, in: body)
            let imageID = image.flatMap { Self.first(#"/img/(\d{10})_\d+\.jpg"#, in: $0) }.flatMap { Int64($0) }
            artists.append(BandcampItem(
                id: "roster-\(id)",
                kind: .band,
                title: name,
                url: BandcampClient.stripTracking(url),
                artURL: BandcampImage.image(imageID, size: 23),
                subtitle: location,
                tralbumKey: "b\(id)"
            ))
        }
        return artists
    }

    private static func tagSlug(href: String) -> String? {
        let path = URLComponents(string: href)?.path ?? href
        guard path.contains("/discover/") || path.contains("/tag/") else { return nil }
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        let slug = last.split(separator: "?").first.map(String.init) ?? ""
        return slug.isEmpty ? nil : (slug.removingPercentEncoding ?? slug)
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
