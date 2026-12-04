import Foundation

enum BandcampParser {
    static func normalizedTag(_ tag: String) -> String {
        tag.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }

    static func searchItem(_ json: [String: Any]) -> BandcampItem? {
        guard let type = json["type"] as? String,
              let name = json["name"] as? String
        else { return nil }
        let urlString = json["item_url_path"] as? String ?? json["item_url_root"] as? String
        guard let urlString, let url = URL(string: urlString) else { return nil }
        let kind: BandcampItemKind
        switch type {
        case "a": kind = .album
        case "t": kind = .track
        case "b": kind = json["is_label"] as? Bool == true ? .label : .band
        case "f": kind = .fan
        default: return nil
        }
        let id = (json["id"] as? NSNumber)?.stringValue ?? urlString
        let subtitle: String? = switch kind {
        case .band, .label: json["location"] as? String ?? json["genre_name"] as? String
        case .track: json["album_name"] as? String
        default: nil
        }
        return BandcampItem(
            id: "\(type)-\(id)",
            kind: kind,
            title: name,
            artist: json["band_name"] as? String,
            url: url,
            artURL: Self.searchArt(json, kind: kind),
            subtitle: subtitle
        )
    }

    private static func searchArt(_ json: [String: Any], kind: BandcampItemKind) -> URL? {
        if kind.isRelease, let artID = (json["art_id"] as? NSNumber)?.int64Value {
            return BandcampImage.art(artID, size: 5)
        }
        if let imageID = (json["img_id"] as? NSNumber)?.int64Value {
            return BandcampImage.image(imageID, size: 5)
        }
        return (json["img"] as? String).flatMap(Self.resizedImage)
    }

    static func discoverItem(_ json: [String: Any]) -> BandcampItem? {
        guard let title = json["title"] as? String,
              let urlString = json["itemUrl"] as? String,
              let url = URL(string: urlString)
        else { return nil }
        let image = json["primaryImage"] as? [String: Any]
        let imageID = (image?["imageId"] as? NSNumber)?.int64Value
        let artURL = image?["isArt"] as? Bool == false
            ? BandcampImage.image(imageID, size: 5)
            : BandcampImage.art(imageID, size: 5)
        let packages = json["packageInfo"] as? [[String: Any]] ?? []
        let format = packages.compactMap { $0["format"] as? String }.first
        let priceInfo = json["price"] as? [String: Any]
        let priceText: String? = {
            guard let amount = (priceInfo?["amount"] as? NSNumber)?.doubleValue,
                  let currency = priceInfo?["currency"] as? String
            else { return nil }
            return (amount / 100).formatted(.currency(code: currency))
        }()
        let date = (json["releaseDate"] as? String).flatMap(Self.discoverDate)
        let subtitle = [date.map(Self.dayText), priceText]
            .compactMap(\.self)
            .joined(separator: " · ")
        let id = (json["itemId"] as? NSNumber)?.stringValue ?? urlString
        return BandcampItem(
            id: "d-\(id)",
            kind: (json["itemType"] as? String) == "t" ? .track : .album,
            title: title,
            artist: json["albumArtist"] as? String ?? json["bandName"] as? String,
            url: BandcampClient.stripTracking(url),
            artURL: artURL,
            subtitle: subtitle.isEmpty ? nil : subtitle,
            physicalFormat: format
        )
    }

    static func album(fromHTML html: String, url: URL) -> BandcampAlbum? {
        guard let tralbum = jsonAttribute("data-tralbum", in: html) else { return nil }
        let current = tralbum["current"] as? [String: Any] ?? [:]
        let artist = tralbum["artist"] as? String ?? current["artist"] as? String ?? ""
        let title = current["title"] as? String ?? ""
        let artURL = BandcampImage.art((tralbum["art_id"] as? NSNumber)?.int64Value, size: 10)
        let albumTitle = (tralbum["item_type"] as? String) == "track"
            ? (Self.albumTitleOfTrackPage(html) ?? title)
            : title

        let tracks: [BandcampTrack] = (tralbum["trackinfo"] as? [[String: Any]] ?? []).enumerated().compactMap { index, info in
            let file = info["file"] as? [String: Any]
            let stream = (file?["mp3-128"] as? String).flatMap(URL.init(string:))
            let trackArtist = (info["artist"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? artist
            let trackID = (info["track_id"] as? NSNumber)?.stringValue
                ?? (info["id"] as? NSNumber)?.stringValue
                ?? "\(url.absoluteString)#\(index)"
            return BandcampTrack(
                id: trackID,
                title: info["title"] as? String ?? String(localized: "Untitled"),
                artist: trackArtist,
                trackNumber: (info["track_num"] as? NSNumber)?.intValue,
                duration: (info["duration"] as? NSNumber)?.doubleValue ?? 0,
                streamURL: stream,
                albumTitle: albumTitle,
                albumURL: url,
                artURL: artURL
            )
        }

        let packages: [BandcampPackage] = (tralbum["packages"] as? [[String: Any]] ?? []).compactMap { package in
            guard let typeName = package["type_name"] as? String else { return nil }
            let available = (package["quantity_available"] as? NSNumber)?.intValue
            return BandcampPackage(
                id: (package["id"] as? NSNumber)?.stringValue ?? UUID().uuidString,
                typeID: (package["type_id"] as? NSNumber)?.intValue,
                typeName: typeName,
                title: package["title"] as? String,
                price: (package["price"] as? NSNumber)?.doubleValue,
                currency: package["currency"] as? String,
                isSoldOut: available == 0
            )
        }

        let currency = Self.firstMatch(#""priceCurrency":"(\w+)""#, in: html)
        let minimum = (current["minimum_price"] as? NSNumber)?.doubleValue
        let digitalPrice: String? = {
            guard let minimum, minimum > 0, let currency else { return nil }
            return minimum.formatted(.currency(code: currency))
        }()

        var album = BandcampAlbum(
            title: albumTitle,
            artist: artist,
            url: url,
            artURL: artURL,
            releaseDate: (tralbum["album_release_date"] as? String).flatMap(Self.pageDate)
                ?? (current["release_date"] as? String).flatMap(Self.pageDate),
            about: (current["about"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            tags: Self.matches(#"<a class="tag"[^>]*>([^<]+)</a>"#, in: html).map(Self.unescape),
            tracks: tracks,
            packages: packages,
            bandURL: BandcampClient.bandRoot(of: url),
            digitalPriceText: digitalPrice
        )
        album.itemID = (current["id"] as? NSNumber)?.int64Value ?? (tralbum["id"] as? NSNumber)?.int64Value
        album.itemType = (current["type"] as? String).flatMap(\.first).map(String.init)
            ?? ((tralbum["item_type"] as? String) == "track" ? "t" : "a")
        album.bandID = (current["band_id"] as? NSNumber)?.int64Value
        album.recommendations = BandcampRecommendationsParser.recommendations(fromAlbumHTML: html)
        album.tagLinks = BandcampLinksParser.tagLinks(fromHTML: html)
        album.crumbs = Self.crumbs(fromHTML: html)
        album.isPurchased = (tralbum["is_purchased"] as? Bool) == true
            || ((tralbum["is_purchased"] as? NSNumber)?.intValue ?? 0) > 0
        return album
    }

    static func crumbs(fromHTML html: String) -> [String: String] {
        let raw = Self.firstMatch(#"id="js-crumbs-data"[^>]*?data-crumbs="([^"]+)""#, in: html)
            ?? Self.firstMatch(#"data-crumbs="([^"]+)"[^>]*?id="js-crumbs-data""#, in: html)
        guard let raw, let data = Self.unescape(raw).data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return [:] }
        return json.compactMapValues { $0 as? String }
    }

    static func fan(fromHomepageHTML html: String) -> BandcampFan? {
        if let blob = jsonAttribute("data-blob", in: html, elementID: "HomepageApp"),
           let identity = (blob["pageContext"] as? [String: Any])?["identity"] as? [String: Any],
           let fanID = (identity["fanId"] as? NSNumber)?.int64Value
        {
            return BandcampFan(
                id: fanID,
                username: identity["fanUsername"] as? String,
                imageID: (identity["fanImageId"] as? NSNumber)?.int64Value
            )
        }
        if let blob = Self.jsonAttribute("data-blob", in: html, elementID: "pagedata"),
           let fan = (blob["identities"] as? [String: Any])?["fan"] as? [String: Any],
           let fanID = (fan["id"] as? NSNumber)?.int64Value
        {
            return BandcampFan(
                id: fanID,
                username: fan["username"] as? String,
                imageID: (fan["photo"] as? NSNumber)?.int64Value
            )
        }
        return nil
    }

    static func libraryPage(_ json: [String: Any], kind: BandcampLibraryKind) -> BandcampLibraryPage {
        let more = (json["more_available"] as? Bool) ?? false
        let token = more ? json["last_token"] as? String : nil
        let rows = json[kind.isFollowList ? "followeers" : "items"] as? [[String: Any]] ?? []
        let items: [BandcampItem] = switch kind {
        case .following: rows.compactMap(Self.followedBand)
        case .followingFans: rows.compactMap(Self.followedFan)
        case .collection, .wishlist: rows.compactMap { Self.collectionItem($0, kind: kind) }
        }
        return BandcampLibraryPage(items: items, nextToken: items.isEmpty ? nil : token)
    }

    static func collectionItem(_ json: [String: Any], kind: BandcampLibraryKind) -> BandcampItem? {
        guard let title = json["item_title"] as? String,
              let urlString = json["item_url"] as? String,
              let url = URL(string: urlString)
        else { return nil }
        let type = json["tralbum_type"] as? String ?? "a"
        let tralbumID = (json["tralbum_id"] as? NSNumber)?.stringValue
        let dateKey = kind == .collection ? "purchased" : "added"
        let date = (json[dateKey] as? String).flatMap(Self.pageDate)?.formatted(date: .abbreviated, time: .omitted)
        let priceText: String? = {
            guard kind == .wishlist,
                  let price = (json["price"] as? NSNumber)?.doubleValue, price > 0,
                  let currency = json["currency"] as? String
            else { return nil }
            return price.formatted(.currency(code: currency))
        }()
        let subtitle = [date, priceText].compactMap(\.self).joined(separator: " · ")
        let artID = (json["item_art_id"] as? NSNumber)?.int64Value
        return BandcampItem(
            id: "\(kind.rawValue)-\(type)\(tralbumID ?? urlString)",
            kind: type == "t" ? .track : .album,
            title: title,
            artist: json["band_name"] as? String,
            url: BandcampClient.stripTracking(url),
            artURL: BandcampImage.art(artID, size: 5),
            subtitle: subtitle.isEmpty ? nil : subtitle,
            physicalFormat: (json["package_details"] as? [String: Any])?["type_name"] as? String
                ?? ((json["package_details"] as? [[String: Any]])?.first?["type_name"] as? String),
            tralbumKey: tralbumID.map { "\(type)\($0)" }
        )
    }

    static func followedFan(_ json: [String: Any]) -> BandcampItem? {
        guard let name = json["name"] as? String,
              let urlString = json["trackpipe_url"] as? String,
              let url = URL(string: urlString)
        else { return nil }
        let fanID = (json["fan_id"] as? NSNumber)?.stringValue ?? urlString
        return BandcampItem(
            id: "fan-\(fanID)",
            kind: .fan,
            title: name,
            url: url,
            artURL: BandcampImage.image((json["image_id"] as? NSNumber)?.int64Value, size: 42),
            subtitle: json["location"] as? String,
            tralbumKey: "f\(fanID)"
        )
    }

    static func fanProfile(fromHTML html: String, url: URL) -> BandcampFanProfile? {
        guard let blob = jsonAttribute("data-blob", in: html, elementID: "pagedata"),
              let data = blob["fan_data"] as? [String: Any],
              let fanID = (data["fan_id"] as? NSNumber)?.int64Value
        else { return nil }
        let username = data["username"] as? String
        let photoID = ((data["photo"] as? [String: Any])?["image_id"] as? NSNumber)?.int64Value
        let count: (String) -> Int? = { key in
            ((blob[key] as? [String: Any])?["item_count"] as? NSNumber)?.intValue
        }
        let nonEmpty: (Any?) -> String? = { value in
            (value as? String).flatMap { $0.isEmpty ? nil : $0 }
        }
        return BandcampFanProfile(
            fan: BandcampFan(id: fanID, username: username, imageID: photoID),
            name: nonEmpty(data["name"]) ?? username ?? String(fanID),
            url: (data["trackpipe_url"] as? String).flatMap(URL.init(string:)) ?? url,
            location: nonEmpty(data["location"]),
            bio: nonEmpty(data["bio"]),
            favoriteGenre: nonEmpty(data["fav_genre"]),
            collectionCount: count("collection_data") ?? (blob["collection_count"] as? NSNumber)?.intValue,
            wishlistCount: count("wishlist_data"),
            followingCount: (data["following_bands_count"] as? NSNumber)?.intValue
        )
    }

    static func followedBand(_ json: [String: Any]) -> BandcampItem? {
        guard let name = json["name"] as? String,
              let hints = json["url_hints"] as? [String: Any]
        else { return nil }
        let host: String? = (hints["custom_domain"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (hints["subdomain"] as? String).map { "\($0).bandcamp.com" }
        guard let host, let url = URL(string: "https://\(host)") else { return nil }
        let bandID = (json["band_id"] as? NSNumber)?.stringValue ?? host
        return BandcampItem(
            id: "following-\(bandID)",
            kind: .band,
            title: name,
            url: url,
            artURL: BandcampImage.image((json["image_id"] as? NSNumber)?.int64Value, size: 5)
                ?? BandcampImage.art((json["art_id"] as? NSNumber)?.int64Value, size: 5),
            subtitle: json["location"] as? String,
            tralbumKey: "b\(bandID)"
        )
    }

    static func band(fromHTML html: String, root: URL) -> BandcampBand? {
        let name = Self.firstMatch(#"<p id="band-name-location">\s*<span class="title">([^<]+)</span>"#, in: html)
            .map(Self.unescape)
            ?? Self.firstMatch(#"<meta property="og:site_name" content="([^"]+)""#, in: html).map(Self.unescape)
        guard let name else { return nil }
        let location = Self.firstMatch(#"<span class="location secondaryText">([^<]+)</span>"#, in: html)
            .map(Self.unescape)
        let image = Self.firstMatch(#"<img class="band-photo" src="([^"]+)""#, in: html)
            .flatMap(URL.init(string:))

        var releases: [BandcampItem] = []
        let pattern = #"<li[^>]*data-item-id="([^"]+)"[^>]*>(.*?)</li>"#
        for groups in Self.allGroups(pattern, in: html) where groups.count == 2 {
            let itemID = groups[0]
            let body = groups[1]
            guard let href = Self.firstMatch(#"<a href="([^"]+)""#, in: body),
                  let url = URL(string: href, relativeTo: root)?.absoluteURL
            else { continue }
            let rawTitle = Self.firstMatch(#"<p class="title">\s*([^<]+)"#, in: body) ?? ""
            let override = Self.firstMatch(#"<span class="artist-override">\s*([^<]+?)\s*</span>"#, in: body)
            let art = Self.firstMatch(#"data-original="([^"]+)""#, in: body)
                ?? Self.firstMatch(#"<img src="([^"]+)""#, in: body)
            releases.append(BandcampItem(
                id: itemID,
                kind: itemID.hasPrefix("track") ? .track : .album,
                title: Self.unescape(rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)),
                artist: override.map(Self.unescape) ?? name,
                url: BandcampClient.stripTracking(url),
                artURL: art.flatMap(Self.resizedImage)
            ))
        }

        if releases.isEmpty, let album = Self.album(fromHTML: html, url: root) {
            releases.append(BandcampItem(
                id: album.url.absoluteString,
                kind: .album,
                title: album.title,
                artist: album.artist,
                url: album.url,
                artURL: album.artURL
            ))
        }

        var band = BandcampBand(name: name, url: root, imageURL: image, location: location, releases: releases)
        let dataBand = Self.jsonAttribute("data-band", in: html)
        band.bandID = (dataBand?["id"] as? NSNumber)?.int64Value
        band.isLabel = (dataBand?["is_label"] as? Bool) == true
        return band
    }

    static func resizedImage(_ string: String) -> URL? {
        let resized = string.replacingOccurrences(of: #"_\d+\.jpg$"#, with: "_5.jpg", options: .regularExpression)
        return URL(string: resized)
    }

    static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = text
        let named = ["&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "]
        for (entity, value) in named {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        for groups in Self.allGroups(#"&#(x?[0-9a-fA-F]+);"#, in: result) {
            guard let code = groups.first else { continue }
            let value = code.hasPrefix("x") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
            if let value, let scalar = Unicode.Scalar(value) {
                result = result.replacingOccurrences(of: "&#\(code);", with: String(Character(scalar)))
            }
        }
        return result.replacingOccurrences(of: "&amp;", with: "&")
    }

    static func jsonAttribute(_ name: String, in html: String, elementID: String) -> [String: Any]? {
        guard let raw = firstMatch(#"id="\#(elementID)"[^>]*?\#(name)="([^"]+)""#, in: html),
              let data = unescape(raw).data(using: .utf8)
        else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func jsonAttribute(_ name: String, in html: String) -> [String: Any]? {
        guard let raw = firstMatch(#"\#(name)="([^"]+)""#, in: html),
              let data = unescape(raw).data(using: .utf8)
        else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func albumTitleOfTrackPage(_ html: String) -> String? {
        self.firstMatch(#"<span class="fromAlbum">([^<]+)</span>"#, in: html).map(self.unescape)
    }

    private static func discoverDate(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss 'UTC'"
        return formatter.date(from: string)
    }

    static func dayText(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: TimeZone(identifier: "GMT") ?? .gmt))
    }

    static func pageDate(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.date(from: string)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        self.allGroups(pattern, in: text, limit: 1).first?.first
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        self.allGroups(pattern, in: text).compactMap(\.first)
    }

    private static func allGroups(_ pattern: String, in text: String, limit: Int = .max) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let range = NSRange(text.startIndex..., in: text)
        var output: [[String]] = []
        for match in regex.matches(in: text, range: range) {
            var groups: [String] = []
            for index in 1 ..< max(match.numberOfRanges, 1) {
                guard let groupRange = Range(match.range(at: index), in: text) else { continue }
                groups.append(String(text[groupRange]))
            }
            output.append(groups)
            if output.count >= limit {
                break
            }
        }
        return output
    }
}
