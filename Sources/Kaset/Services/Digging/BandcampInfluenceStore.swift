import Foundation

struct BandcampInfluenceSnapshot: Codable, Equatable, Sendable {
    var version = 1
    var followed: [BandcampFollowedPage] = []
    var followedLimitReached = false
    var dismissed: [Int64] = []
    var candidates: [BandcampInfluenceCandidate] = []
    var loadedAt: Date?
    var candidatesLoadedAt: Date?
}

@MainActor
final class BandcampInfluenceStore {
    let fanID: Int64
    private let writer: DebouncedJSONWriter<BandcampInfluenceSnapshot>
    private(set) var snapshot: BandcampInfluenceSnapshot

    static var defaultDirectory: URL {
        JSONFileStore<BandcampInfluenceSnapshot>.kasetSupportDirectory
            .appendingPathComponent("Bandcamp", isDirectory: true)
            .appendingPathComponent("Influence", isDirectory: true)
    }

    init(fanID: Int64, directory: URL = BandcampInfluenceStore.defaultDirectory, debounce: Duration = .seconds(1)) {
        self.fanID = fanID
        let store = JSONFileStore<BandcampInfluenceSnapshot>(url: directory.appendingPathComponent("\(fanID).json"))
        self.writer = DebouncedJSONWriter(store: store, delay: debounce)
        self.snapshot = store.load() ?? BandcampInfluenceSnapshot()
    }

    var fileURL: URL {
        self.writer.store.url
    }

    var writeCount: Int {
        self.writer.writeCount
    }

    func update(_ change: (inout BandcampInfluenceSnapshot) -> Void) {
        var next = self.snapshot
        change(&next)
        guard next != self.snapshot else { return }
        self.snapshot = next
        self.writer.schedule(next)
    }

    func flush() {
        self.writer.flush()
    }
}

extension BandcampInfluenceSnapshot {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        self.dismissed = try container.decodeIfPresent([Int64].self, forKey: .dismissed) ?? []
        self.followedLimitReached = (try? container.decodeIfPresent(Bool.self, forKey: .followedLimitReached)) ?? false
        let followed = try? container.decodeIfPresent([BandcampFollowedPage].self, forKey: .followed)
        let candidates = try? container.decodeIfPresent([BandcampInfluenceCandidate].self, forKey: .candidates)
        self.followed = followed ?? []
        self.candidates = candidates ?? []
        let loadedAt = try? container.decodeIfPresent(Date.self, forKey: .loadedAt)
        let candidatesLoadedAt = try? container.decodeIfPresent(Date.self, forKey: .candidatesLoadedAt)
        self.loadedAt = followed == nil ? nil : loadedAt
        self.candidatesLoadedAt = candidates == nil ? nil : candidatesLoadedAt
    }
}
