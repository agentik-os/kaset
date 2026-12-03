import Foundation
import Observation

@MainActor
@Observable
final class BandcampFollowFeed {
    static let shared = BandcampFollowFeed()

    static let maxPages = 40
    static let releasesPerPage = 3
    static let concurrentPages = 4

    enum Phase: Equatable {
        case idle
        case loading(done: Int, total: Int)
        case loaded
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var releases: [BandcampFollowRelease] = []
    private(set) var pageCount = 0
    private(set) var hasMoreFollowed = false

    @ObservationIgnored private var loadedFanID: Int64?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var loadingFanID: Int64?
    @ObservationIgnored private let client: BandcampClient

    init(client: BandcampClient = .shared) {
        self.client = client
    }

    var isLoading: Bool {
        if case .loading = self.phase {
            return true
        }
        return false
    }

    func load(fan: BandcampFan) async {
        if self.loadedFanID == fan.id, self.phase == .loaded {
            return
        }
        if let existing = self.loadTask {
            if self.loadingFanID == fan.id {
                await existing.value
                return
            }
            existing.cancel()
        }
        self.generation += 1
        self.loadingFanID = fan.id
        let generation = self.generation
        let task = Task { await self.perform(fan: fan, generation: generation) }
        self.loadTask = task
        await task.value
    }

    func refresh(fan: BandcampFan) async {
        self.loadTask?.cancel()
        self.loadTask = nil
        self.loadedFanID = nil
        await self.load(fan: fan)
    }

    private func perform(fan: BandcampFan, generation: Int) async {
        defer {
            if self.generation == generation {
                self.loadTask = nil
            }
        }
        if fan.id != self.loadedFanID {
            self.releases = []
        }
        let page: BandcampLibraryPage
        do {
            page = try await self.client.library(.following, fanID: fan.id, count: Self.maxPages)
        } catch {
            guard !Task.isCancelled else { return }
            self.phase = .failed(error.localizedDescription)
            return
        }
        guard !Task.isCancelled else { return }
        let followed = page.items.filter { $0.kind != .fan }
        self.pageCount = followed.count
        self.hasMoreFollowed = page.nextToken != nil
        let total = followed.count
        self.phase = .loading(done: 0, total: total)

        let client = self.client
        let perPage = Self.releasesPerPage
        var lists: [[BandcampFollowRelease]] = []
        var done = 0
        await withTaskGroup(of: [BandcampFollowRelease].self) { group in
            var pending = followed.makeIterator()
            for _ in 0 ..< Self.concurrentPages {
                guard let item = pending.next() else { break }
                group.addTask {
                    await client.latestReleases(of: item, limit: perPage)
                }
            }
            for await list in group {
                guard !Task.isCancelled else {
                    group.cancelAll()
                    return
                }
                lists.append(list)
                self.releases = BandcampFollowParser.merge(lists)
                done += 1
                self.phase = .loading(done: done, total: total)
                if let item = pending.next() {
                    group.addTask {
                        await client.latestReleases(of: item, limit: perPage)
                    }
                }
            }
        }
        guard !Task.isCancelled else { return }
        self.phase = .loaded
        self.loadedFanID = fan.id
    }
}
