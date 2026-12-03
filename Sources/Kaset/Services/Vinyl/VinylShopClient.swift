import Foundation

final class VinylShopClient: Sendable {
    static let shared = VinylShopClient()

    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private static let maxOffers = 8

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    static func supports(_ shop: VinylShop) -> Bool {
        switch shop {
        case .hardwax, .rushhour, .clone: true
        case .juno, .deejay, .hhv, .decks, .phonica: false
        }
    }

    func offers(from shop: VinylShop, for query: VinylQuery) async -> [VinylShopOffer]? {
        do {
            switch shop {
            case .hardwax:
                guard let url = VinylShop.hardwax.searchURL(for: query.searchText) else { return nil }
                let html = try await self.text(at: url)
                return VinylShopParser.offers(VinylShopParser.hardwax(html), for: query, limit: Self.maxOffers)
            case .rushhour:
                guard let url = VinylShopParser.rushHourSearchURL(query.searchText) else { return nil }
                let html = try await self.text(at: url)
                let items = Array(VinylShopParser.rushHour(html).prefix(24))
                var seenURLs = Set<URL>()
                let matching = VinylShopParser.match(items, for: query, limit: Self.maxOffers * 2)
                    .filter { seenURLs.insert($0.offer.url).inserted }
                    .prefix(Self.maxOffers)
                guard !matching.isEmpty else { return [] }
                let nids = matching.compactMap(\.nid)
                guard let cartURL = VinylShopParser.rushHourCartURL(nids: nids) else { return matching.map(\.offer) }
                let fragments = await (try? self.data(at: cartURL)).map(VinylShopParser.rushHourCart) ?? [:]
                return matching.map { item in
                    guard let nid = item.nid, let fragment = fragments[nid] else { return item.offer }
                    return item.offer.with(priceText: fragment.priceText, isInStock: fragment.isInStock)
                }
            case .clone:
                guard !query.artist.isEmpty, let url = VinylShopParser.cloneArtistURL(query.artist) else { return nil }
                let html = try await self.text(at: url)
                let items = VinylShopParser.clone(html)
                return VinylShopParser.offers(items, for: query, limit: Self.maxOffers, requireTitle: true)
            case .juno, .deejay, .hhv, .decks, .phonica:
                return nil
            }
        } catch {
            return nil
        }
    }

    private func text(at url: URL) async throws -> String {
        let data = try await self.data(at: url)
        return String(decoding: data, as: UTF8.self)
    }

    private func data(at url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await self.session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

struct VinylShopItem: Sendable, Hashable {
    let offer: VinylShopOffer
    var nid: String?
}

extension VinylShopOffer {
    func with(priceText: String?, isInStock: Bool?) -> VinylShopOffer {
        VinylShopOffer(
            shop: self.shop,
            title: self.title,
            artist: self.artist,
            label: self.label,
            catalogNumber: self.catalogNumber,
            format: self.format,
            priceText: priceText ?? self.priceText,
            isInStock: isInStock ?? self.isInStock,
            url: self.url,
            artURL: self.artURL
        )
    }
}

enum VinylShopParser {
    struct CartFragment: Equatable {
        let priceText: String?
        let isInStock: Bool?
    }

    static func hardwax(_ html: String) -> [VinylShopItem] {
        let blocks = Self.split(html, on: #"<div[^>]*id="record-(\d+)""#)
        return blocks.compactMap { id, body in
            guard let path = Self.first(#"href="(/\#(id)/[^"]+/)""#, in: body),
                  let url = URL(string: "https://hardwax.com\(path)")
            else { return nil }
            let artist = Self.first(#"<a[^>]*title="([^"]+)"[^>]*href="/act/"#, in: body)
            let title = Self.first(#"href="/act/[^"]*"[^>]*>.*?</a>\s*</span>\s*<span[^>]*>\s*<span class="rp">(.*?)</span>\s*</span>"#, in: body)
                ?? Self.first(#"href="/act/[^"]*"[^>]*>.*?</a>\s*</span>\s*<span[^>]*>\s*<span[^>]*>(.*?)</span>"#, in: body)
            let label = Self.first(#"<a[^>]*title="([^"]+)"[^>]*href="/label/"#, in: body)
            let catalog = Self.first(#"href="/label/[^"]*"[^>]*>[^<]*</a>\s*<a[^>]*href="/\#(id)/[^"]*"[^>]*>([^<]+)</a>"#, in: body)
            let format = Self.first(#"<nav[^>]*>.*?<span[^>]*>\s*<span[^>]*>([^<]+)</span>"#, in: body)
            let price = Self.first(##"href="#add/\##(id)"[^>]*>.*?(€\s*[\d.,]+)"##, in: body)
            let soldOut = body.contains("#notify/\(id)") || body.localizedCaseInsensitiveContains("out of stock")
            return VinylShopItem(offer: VinylShopOffer(
                shop: .hardwax,
                title: title.map(Self.clean) ?? "",
                artist: artist.map(Self.clean),
                label: label.map(Self.clean),
                catalogNumber: catalog.map(Self.clean),
                format: format.map(Self.clean),
                priceText: price.map(Self.clean),
                isInStock: price != nil ? true : (soldOut ? false : nil),
                url: url,
                artURL: URL(string: "https://media.hardwax.com/images/\(id)a.jpg")
            ))
        }
    }

    static func rushHourSearchURL(_ text: String) -> URL? {
        var components = URLComponents(string: "https://www.rushhour.nl/search")
        components?.queryItems = [URLQueryItem(name: "query", value: text)]
        return components?.url
    }

    static func rushHourCartURL(nids: [String]) -> URL? {
        guard !nids.isEmpty else { return nil }
        var components = URLComponents(string: "https://www.rushhour.nl/rushhour/record/multiple/add-to-cart")
        components?.queryItems = [
            URLQueryItem(name: "nids", value: nids.joined(separator: " ")),
            URLQueryItem(name: "short_titles", value: "0"),
            URLQueryItem(name: "show_quantity", value: "0"),
        ]
        return components?.url
    }

    static func rushHour(_ html: String) -> [VinylShopItem] {
        let blocks = Self.split(html, on: #"<div id="node-(\d+)" class="[^"]*view-mode-search_index"#)
        return blocks.compactMap { nid, body in
            guard let path = Self.first(#"<a class="link-overlay" href="([^"]+)""#, in: body)
                ?? Self.first(#"about="([^"]+)""#, in: body),
                let url = URL(string: path, relativeTo: URL(string: "https://www.rushhour.nl"))?.absoluteURL
            else { return nil }
            let formatCatalog = Self.first(#"group-format-catalog">([^<]+)<"#, in: body).map(Self.clean)
            var format = formatCatalog
            var catalog: String?
            if let formatCatalog, let range = formatCatalog.range(of: " (") {
                format = String(formatCatalog[..<range.lowerBound])
                catalog = String(formatCatalog[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: ") "))
            }
            return VinylShopItem(
                offer: VinylShopOffer(
                    shop: .rushhour,
                    title: Self.first(#"field-name-title">([^<]+)<"#, in: body).map(Self.clean).map(Self.titleCase) ?? "",
                    artist: Self.first(#"field-name-field-artist">([^<]+)<"#, in: body).map(Self.clean).map(Self.titleCase),
                    label: Self.first(#"field-name-field-label">([^<]+)<"#, in: body).map(Self.clean).map(Self.titleCase),
                    catalogNumber: catalog,
                    format: format,
                    priceText: nil,
                    isInStock: nil,
                    url: url,
                    artURL: Self.first(#"group-left">\s*<img[^>]*src="([^"]+)""#, in: body).flatMap(URL.init(string:))
                ),
                nid: nid
            )
        }
    }

    static func rushHourCart(_ data: Data) -> [String: CartFragment] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
        return object.mapValues { fragment in
            let price = Self.first(#"class="price">\s*([^<]+?)\s*<"#, in: fragment).map(Self.clean)
            let inStock: Bool? = if fragment.contains("button-out-of-stock") {
                false
            } else if fragment.contains("button-cart") || fragment.contains("button-preorder") {
                true
            } else {
                nil
            }
            return CartFragment(priceText: price, isInStock: inStock)
        }
    }

    static func cloneArtistURL(_ artist: String) -> URL? {
        let slug = artist.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .compactMap { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) }
            .joined(separator: "+")
        guard !slug.isEmpty else { return nil }
        return URL(string: "https://clone.nl/all/artist/\(slug)")
    }

    static func clone(_ html: String) -> [VinylShopItem] {
        let blocks = Self.split(html, on: #"<div class="release row[^"]*"()"#)
        return blocks.compactMap { _, body in
            guard let href = Self.first(#"<h3>\s*<a[^>]*href="([^"]*item\d+\.html)""#, in: body),
                  let url = URL(string: href, relativeTo: URL(string: "https://clone.nl"))?.absoluteURL
            else { return nil }
            let status = Self.first(#"class="[^"]*status">\s*<span class="hidden-xs">([^<]+)<"#, in: body).map(Self.clean)
            let price = Self.first(#"addtocart[^>]*>.*?</i>\s*([^<]+?)\s*</button>"#, in: body).map(Self.clean)
            return VinylShopItem(offer: VinylShopOffer(
                shop: .clone,
                title: Self.first(#"<h3>\s*<a[^>]*>([^<]+)</a>"#, in: body).map(Self.clean) ?? "",
                artist: Self.first(#"<h2>\s*<a[^>]*>([^<]+)</a>"#, in: body).map(Self.clean),
                label: Self.first(#"itemprop="recordLabel">([^<]+)<"#, in: body).map(Self.clean),
                catalogNumber: Self.first(#"itemprop="catalogNumber"><a[^>]*>([^<]+)<"#, in: body).map(Self.clean),
                format: Self.first(#"itemprop="material">([^<]+)<"#, in: body).map(Self.clean),
                priceText: price,
                isInStock: status.map { $0.lowercased() == "in stock" },
                url: url,
                artURL: Self.first(#"<img[^>]*class="cover[^"]*"[^>]*src="([^"]+)""#, in: body).flatMap(URL.init(string:))
            ))
        }
    }

    static func match(
        _ items: [VinylShopItem],
        for query: VinylQuery,
        limit: Int,
        requireTitle: Bool = false
    ) -> [VinylShopItem] {
        let artistWords = Self.words(query.artist)
        let titleWords = Self.words(query.title)
        let scored = items.compactMap { item -> (Int, VinylShopItem)? in
            let artist = Self.words(item.offer.artist ?? "")
            let title = Self.words(item.offer.title)
            let artistHits = artistWords.filter(artist.contains).count
            let titleHits = titleWords.filter(title.contains).count
            if requireTitle, !titleWords.isEmpty, titleHits == 0 { return nil }
            let artistOK = artistWords.isEmpty || artistHits * 2 >= artistWords.count
            let titleOK = titleWords.isEmpty || titleHits > 0
            guard artistOK || titleHits * 2 > titleWords.count else { return nil }
            guard artistOK || titleOK else { return nil }
            return (artistHits * 2 + titleHits * 3, item)
        }
        return scored.sorted { $0.0 > $1.0 }.prefix(limit).map(\.1)
    }

    static func offers(_ items: [VinylShopItem], for query: VinylQuery, limit: Int, requireTitle: Bool = false) -> [VinylShopOffer] {
        var seen = Set<URL>()
        return Self.match(items, for: query, limit: limit, requireTitle: requireTitle)
            .map(\.offer)
            .filter { seen.insert($0.url).inserted }
    }

    private static func words(_ text: String) -> Set<String> {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let parts = folded.components(separatedBy: CharacterSet.alphanumerics.inverted)
        return Set(parts.filter { $0.count > 1 && !["the", "and", "feat", "ft", "remix", "mix", "original", "ep", "lp"].contains($0) })
    }

    private static func titleCase(_ text: String) -> String {
        guard text == text.uppercased() else { return text }
        return text.lowercased().capitalized
    }

    static func clean(_ text: String) -> String {
        var result = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let entities = ["&quot;": "\"", "&#039;": "'", "&#39;": "'", "&amp;": "&", "&euro;": "€", "&nbsp;": " ", "&lt;": "<", "&gt;": ">"]
        for (entity, value) in entities {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        result = result.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return result.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":")))
    }

    private static func split(_ html: String, on pattern: String) -> [(String, String)] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        return matches.enumerated().map { index, match in
            let end = index + 1 < matches.count ? matches[index + 1].range.location : nsHTML.length
            let body = nsHTML.substring(with: NSRange(location: match.range.location, length: end - match.range.location))
            let id = match.numberOfRanges > 1 && match.range(at: 1).location != NSNotFound
                ? nsHTML.substring(with: match.range(at: 1))
                : ""
            return (id, body)
        }
    }

    private static func first(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return nil }
        let nsText = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: nsText.length)) else { return nil }
        let group = match.numberOfRanges - 1
        guard group >= 1, match.range(at: group).location != NSNotFound else { return nil }
        return nsText.substring(with: match.range(at: group))
    }
}
