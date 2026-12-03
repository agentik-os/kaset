import Foundation

enum DiscogsCatalogParser {
    static func release(from data: Data) -> DiscogsRelease? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return self.release(from: object)
    }

    static func release(from object: [String: Any]) -> DiscogsRelease? {
        guard let id = self.int(object["id"]) else { return nil }
        let labels = (object["labels"] as? [[String: Any]] ?? []).map { label in
            DiscogsLabelCatno(
                name: label["name"] as? String ?? "",
                catno: label["catno"] as? String ?? "",
                id: self.int(label["id"])
            )
        }
        let identifiers = (object["identifiers"] as? [[String: Any]] ?? []).compactMap { entry -> DiscogsIdentifier? in
            guard let type = entry["type"] as? String, let value = entry["value"] as? String else { return nil }
            let detail = (entry["description"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return DiscogsIdentifier(type: type, value: value, detail: detail)
        }
        let year = self.int(object["year"]).flatMap { $0 > 0 ? $0 : nil }
        return DiscogsRelease(
            id: id,
            masterID: self.int(object["master_id"]).flatMap { $0 > 0 ? $0 : nil },
            title: object["title"] as? String ?? "",
            artists: self.credits(object["artists"]),
            labels: labels,
            formats: self.formats(object["formats"]),
            year: year,
            released: (object["released"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            country: (object["country"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            tracks: self.tracks(object["tracklist"]),
            extraArtists: self.credits(object["extraartists"]),
            identifiers: identifiers,
            notes: (object["notes"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            dataQuality: object["data_quality"] as? String,
            pageURL: self.pageURL(object["uri"], fallbackPath: "/release/\(id)")
        )
    }

    static func master(from data: Data) -> DiscogsMaster? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = self.int(object["id"])
        else { return nil }
        return DiscogsMaster(
            id: id,
            title: object["title"] as? String ?? "",
            year: self.int(object["year"]).flatMap { $0 > 0 ? $0 : nil },
            mainReleaseID: self.int(object["main_release"]),
            artists: self.credits(object["artists"]),
            tracks: self.tracks(object["tracklist"]),
            pageURL: self.pageURL(object["uri"], fallbackPath: "/master/\(id)")
        )
    }

    static func masterVersions(from data: Data) -> DiscogsMasterVersionsPage {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return DiscogsMasterVersionsPage(versions: [], pages: 0, totalItems: 0)
        }
        let pagination = object["pagination"] as? [String: Any]
        let versions = (object["versions"] as? [[String: Any]] ?? []).compactMap { entry -> DiscogsMasterVersion? in
            guard let id = self.int(entry["id"]) else { return nil }
            let catnos = (entry["catno"] as? String ?? "")
                .components(separatedBy: ", ")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return DiscogsMasterVersion(
                id: id,
                title: entry["title"] as? String ?? "",
                label: entry["label"] as? String,
                catnos: catnos,
                country: entry["country"] as? String,
                released: (entry["released"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                formatText: entry["format"] as? String ?? "",
                majorFormats: entry["major_formats"] as? [String] ?? [],
                thumbURL: self.displayURL(entry["thumb"])
            )
        }
        return DiscogsMasterVersionsPage(
            versions: versions,
            pages: self.int(pagination?["pages"]) ?? 1,
            totalItems: self.int(pagination?["items"]) ?? versions.count
        )
    }

    static func searchHits(from data: Data) -> [DiscogsSearchHit] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = object["results"] as? [[String: Any]]
        else { return [] }
        return results.compactMap { result -> DiscogsSearchHit? in
            guard let id = self.int(result["id"]) else { return nil }
            if let type = result["type"] as? String, type != "release" {
                return nil
            }
            return DiscogsSearchHit(
                id: id,
                masterID: self.int(result["master_id"]).flatMap { $0 > 0 ? $0 : nil },
                title: result["title"] as? String ?? "",
                year: (result["year"] as? String) ?? self.int(result["year"]).map(String.init),
                country: result["country"] as? String,
                catno: result["catno"] as? String,
                labels: result["label"] as? [String] ?? [],
                formats: self.formats(result["formats"]),
                pageURL: self.pageURL(result["uri"], fallbackPath: "/release/\(id)"),
                thumbURL: self.displayURL(result["thumb"])
            )
        }
    }

    static func duration(from text: String) -> TimeInterval? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").map(String.init)
        guard (2 ... 3).contains(parts.count) else { return nil }
        let numbers = parts.compactMap(Int.init)
        guard numbers.count == parts.count, numbers.dropFirst().allSatisfy({ (0 ..< 60).contains($0) }) else { return nil }
        return TimeInterval(numbers.reduce(0) { $0 * 60 + $1 })
    }

    static func tracks(_ value: Any?, prefix: String? = nil) -> [DiscogsTrack] {
        guard let rows = value as? [[String: Any]] else { return [] }
        var tracks: [DiscogsTrack] = []
        for row in rows {
            let type = row["type_"] as? String ?? "track"
            let title = row["title"] as? String ?? ""
            switch type {
            case "heading":
                continue
            case "index":
                let indexPrefix = [prefix, title].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " - ")
                tracks.append(contentsOf: self.tracks(row["sub_tracks"], prefix: indexPrefix.isEmpty ? nil : indexPrefix))
            default:
                let fullTitle = [prefix, title].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " - ")
                tracks.append(DiscogsTrack(
                    position: row["position"] as? String ?? "",
                    title: fullTitle,
                    durationText: row["duration"] as? String ?? "",
                    artists: self.credits(row["artists"]),
                    extraArtists: self.credits(row["extraartists"])
                ))
            }
        }
        return tracks
    }

    static func credits(_ value: Any?) -> [DiscogsCredit] {
        (value as? [[String: Any]] ?? []).compactMap { entry in
            guard let name = entry["name"] as? String, !name.isEmpty else { return nil }
            return DiscogsCredit(
                name: name,
                anv: entry["anv"] as? String ?? "",
                role: entry["role"] as? String ?? "",
                tracks: entry["tracks"] as? String ?? "",
                id: self.int(entry["id"])
            )
        }
    }

    static func formats(_ value: Any?) -> [DiscogsFormat] {
        (value as? [[String: Any]] ?? []).compactMap { entry in
            guard let name = entry["name"] as? String else { return nil }
            return DiscogsFormat(
                name: name,
                quantity: (entry["qty"] as? String) ?? self.int(entry["qty"]).map(String.init) ?? "1",
                descriptions: entry["descriptions"] as? [String] ?? [],
                text: (entry["text"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            )
        }
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        if let string = value as? String {
            return Int(string)
        }
        return nil
    }

    private static func pageURL(_ value: Any?, fallbackPath: String) -> URL {
        let uri = (value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackPath
        let absolute = uri.hasPrefix("http") ? uri : "https://www.discogs.com\(uri)"
        return URL(string: absolute) ?? URL(string: "https://www.discogs.com\(fallbackPath)") ?? URL(fileURLWithPath: "/")
    }

    private static func displayURL(_ value: Any?) -> URL? {
        guard let string = value as? String, !string.isEmpty, let url = URL(string: string), url.scheme == "https" else { return nil }
        return url
    }
}
