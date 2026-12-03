import Foundation

enum DigCSVExporter {
    static let findColumns = [
        "id", "created_at", "kind", "artist", "title", "version", "release", "label", "catalog_number", "year",
        "liked", "verdict", "acquisition", "uses", "tags", "why", "rating", "revisit_after",
        "first_heard_at", "first_heard_source", "first_heard_url", "first_heard_container", "first_heard_position",
        "tracklist_line", "times_heard", "bandcamp_url", "ytm_video_id", "youtube_video_id", "discogs_release_id",
        "formats_wanted", "max_price", "currency", "min_condition", "preferred_stores", "crates",
    ]

    static let crateColumns = ["crate", "position", "role", "planned_price", "currency"] + Self.findColumns

    static func finds(_ finds: [DigFind], crates: [DigCrate]) -> Data {
        var rows = [Self.findColumns]
        for find in finds {
            rows.append(Self.findCells(find, crates: crates))
        }
        return Self.encode(rows)
    }

    static func crate(_ crate: DigCrate, finds: [DigFind], crates: [DigCrate]) -> Data {
        let byID = Dictionary(finds.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var rows = [Self.crateColumns]
        for (index, entry) in crate.acceptedEntries.enumerated() {
            guard let find = byID[entry.findID] else { continue }
            let prefix = [
                crate.name,
                String(index + 1),
                entry.role?.rawValue ?? "",
                entry.plannedPrice.map { Self.decimalString($0.amount) } ?? "",
                entry.plannedPrice?.currency ?? "",
            ]
            rows.append(prefix + Self.findCells(find, crates: crates))
        }
        return Self.encode(rows)
    }

    static func findCells(_ find: DigFind, crates: [DigCrate]) -> [String] {
        let subject = find.subject
        let first = find.firstSighting
        let crateNames = crates
            .filter { crate in crate.entries.contains { $0.findID == find.id && !$0.isPendingSuggestion } }
            .map(\.name)
        return [
            find.id.uuidString,
            Self.date(find.createdAt),
            subject.kind.rawValue,
            subject.artist ?? "",
            subject.title,
            subject.version ?? "",
            subject.release ?? "",
            subject.label ?? "",
            subject.catalogNumber ?? "",
            subject.year.map(String.init) ?? "",
            find.liked ? "true" : "false",
            find.verdict.rawValue,
            find.acquisition.rawValue,
            find.uses.map(\.rawValue).sorted().joined(separator: "; "),
            find.tags.joined(separator: "; "),
            find.why,
            find.rating.map(String.init) ?? "",
            find.revisitAfter.map(Self.date) ?? "",
            first.map { Self.date($0.at) } ?? "",
            first?.source.rawValue ?? "",
            first?.pageURL?.absoluteString ?? "",
            first?.container?.title ?? "",
            first?.positionSeconds.map(Self.timestamp) ?? "",
            first?.tracklistLine ?? "",
            String(find.sightings.count),
            (subject.ids.bandcampTrackURL ?? subject.ids.bandcampAlbumURL)?.absoluteString ?? "",
            subject.ids.ytmVideoId ?? "",
            subject.ids.youtubeVideoId ?? "",
            subject.ids.discogsReleaseId.map(String.init) ?? "",
            find.purchase.formats.map(\.rawValue).sorted().joined(separator: "; "),
            find.purchase.maxPrice.map { Self.decimalString($0.amount) } ?? "",
            find.purchase.maxPrice?.currency ?? "",
            find.purchase.minCondition?.rawValue ?? "",
            find.purchase.preferredStores.joined(separator: "; "),
            crateNames.joined(separator: "; "),
        ]
    }

    static func encode(_ rows: [[String]]) -> Data {
        let text = rows.map { $0.map(Self.escape).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
        return Data(text.utf8)
    }

    static func escape(_ value: String) -> String {
        var cell = value
        if let first = cell.first, ["=", "+", "-", "@", "\t"].contains(first) {
            cell = "'" + cell
        }
        let needsQuotes = cell.contains(where: { $0 == "," || $0 == "\"" || $0 == "\r" || $0 == "\n" })
        guard needsQuotes else { return cell }
        return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func date(_ date: Date) -> String {
        date.formatted(.iso8601)
    }

    static func timestamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%02d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }

    static func decimalString(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).stringValue
    }
}
