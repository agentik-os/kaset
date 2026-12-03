import Foundation
import Observation

struct BandcampCommunityEntry: Identifiable, Hashable, Sendable {
    let item: BandcampItem
    let fans: [String]
    let latest: Date?

    var id: String {
        self.item.tralbumKey ?? self.item.url.absoluteString
    }

    func card(kind: BandcampCommunityKind) -> BandcampItem {
        let names: String = switch self.fans.count {
        case 0: ""
        case 1: self.fans[0]
        default: "\(self.fans[0]) +\(self.fans.count - 1)"
        }
        let subtitle = kind == .purchases
            ? String(localized: "Bought by \(names)")
            : String(localized: "Wishlisted by \(names)")
        return BandcampItem(
            id: "community-\(kind.rawValue)-\(self.id)",
            kind: self.item.kind,
            title: self.item.title,
            artist: self.item.artist,
            url: self.item.url,
            artURL: self.item.artURL,
            subtitle: subtitle,
            physicalFormat: self.item.physicalFormat,
            tralbumKey: self.item.tralbumKey
        )
    }
}

enum BandcampCommunityKind: String, Hashable, Sendable {
    case purchases
    case wishlist

    var libraryKind: BandcampLibraryKind {
        self == .purchases ? .collection : .wishlist
    }

    var endpoint: String {
        self == .purchases ? "collection_items" : "wishlist_items"
    }

    var dateKey: String {
        self == .purchases ? "purchased" : "added"
    }
}

enum BandcampCommunityAggregator {
    struct Activity: Sendable {
        let item: BandcampItem
        let fan: String
        let date: Date?
    }

    static func activities(from json: [String: Any], kind: BandcampCommunityKind, fan: String) -> [Activity] {
        let rows = json["items"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let item = BandcampParser.collectionItem(row, kind: kind.libraryKind) else { return nil }
            let date = (row[kind.dateKey] as? String).flatMap(BandcampParser.pageDate)
            return Activity(item: item, fan: fan, date: date)
        }
    }

    static func merge(_ activities: [Activity], excluding ownKeys: Set<String> = []) -> [BandcampCommunityEntry] {
        var order: [String] = []
        var grouped: [String: (item: BandcampItem, fans: [String], latest: Date?)] = [:]
        for activity in activities {
            let key = activity.item.tralbumKey ?? activity.item.url.absoluteString
            if ownKeys.contains(key) { continue }
            if var entry = grouped[key] {
                if !entry.fans.contains(activity.fan) {
                    entry.fans.append(activity.fan)
                }
                if let date = activity.date, entry.latest.map({ date > $0 }) ?? true {
                    entry.latest = date
                }
                grouped[key] = entry
            } else {
                order.append(key)
                grouped[key] = (activity.item, [activity.fan], activity.date)
            }
        }
        return order.compactMap { key in
            grouped[key].map { BandcampCommunityEntry(item: $0.item, fans: $0.fans, latest: $0.latest) }
        }
        .sorted { lhs, rhs in
            if lhs.fans.count != rhs.fans.count, max(lhs.fans.count, rhs.fans.count) > 1 {
                return lhs.fans.count > rhs.fans.count
            }
            return (lhs.latest ?? .distantPast) > (rhs.latest ?? .distantPast)
        }
    }
}

@MainActor
@Observable
final class BandcampCommunityService {
    static let shared = BandcampCommunityService()

    private static let maxFans = 40
    private static let itemsPerFan = 30
    private static let batchSize = 6
    private static let freshness: TimeInterval = 30 * 60

    private(set) var entries: [BandcampCommunityKind: [BandcampCommunityEntry]] = [:]
    private(set) var loading: Set<BandcampCommunityKind> = []
    private(set) var fanCount: Int?
    private(set) var errors: [BandcampCommunityKind: String] = [:]

    @ObservationIgnored private var loadedAt: [BandcampCommunityKind: Date] = [:]

    func loadIfNeeded(_ kind: BandcampCommunityKind, fanID: Int64, ownKeys: Set<String>) async {
        if let date = self.loadedAt[kind], Date.now.timeIntervalSince(date) < Self.freshness, self.entries[kind] != nil {
            return
        }
        await self.load(kind, fanID: fanID, ownKeys: ownKeys)
    }

    func load(_ kind: BandcampCommunityKind, fanID: Int64, ownKeys: Set<String>) async {
        await BandcampRequestLimiter.$isBackground.withValue(true) {
            await self.loadInBackground(kind, fanID: fanID, ownKeys: ownKeys)
        }
    }

    private func loadInBackground(_ kind: BandcampCommunityKind, fanID: Int64, ownKeys: Set<String>) async {
        guard !self.loading.contains(kind) else { return }
        self.loading.insert(kind)
        self.errors[kind] = nil
        defer { self.loading.remove(kind) }
        do {
            let fans = try await BandcampClient.shared.allItems(.followingFans, fanID: fanID, limit: Self.maxFans)
            let targets: [(id: Int64, name: String)] = fans.prefix(Self.maxFans).compactMap { item in
                guard let raw = item.id.split(separator: "-").last, let id = Int64(raw) else { return nil }
                return (id, item.title)
            }
            self.fanCount = targets.count
            var activities: [BandcampCommunityAggregator.Activity] = []
            let token = "\(Int(Date().timeIntervalSince1970) + 86400)::a::"
            for batchStart in stride(from: 0, to: targets.count, by: Self.batchSize) {
                let batch = targets[batchStart ..< min(batchStart + Self.batchSize, targets.count)]
                let tasks = batch.map { fan in
                    Task { () -> [BandcampCommunityAggregator.Activity] in
                        guard let json = try? await BandcampClient.shared.postJSON(
                            "https://bandcamp.com/api/fancollection/1/\(kind.endpoint)",
                            body: ["fan_id": fan.id, "older_than_token": token, "count": Self.itemsPerFan]
                        ) else { return [] }
                        return BandcampCommunityAggregator.activities(from: json, kind: kind, fan: fan.name)
                    }
                }
                for task in tasks {
                    activities += await task.value
                }
                self.entries[kind] = BandcampCommunityAggregator.merge(activities, excluding: ownKeys)
            }
            self.entries[kind] = BandcampCommunityAggregator.merge(activities, excluding: ownKeys)
            self.loadedAt[kind] = .now
        } catch {
            self.errors[kind] = error.localizedDescription
        }
    }
}
