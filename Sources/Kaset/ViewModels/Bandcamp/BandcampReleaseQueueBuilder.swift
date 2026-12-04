import Foundation
import Observation

@MainActor
@Observable
final class BandcampReleaseQueueBuilder {
    enum State: Equatable {
        case idle
        case loading(done: Int, total: Int)
        case empty
        case failed(String)
    }

    typealias Fetch = @MainActor (_ url: URL, _ interactive: Bool) async -> BandcampAlbum?

    static let maxReleases = 200
    static let lookahead = 8
    private static let batchSize = 6

    var order: BandcampReleaseOrder = .newest
    var vinylOnly = false
    private(set) var state: State = .idle
    private(set) var queuedTrackCount: Int?
    private(set) var isFilling = false

    @ObservationIgnored private var cache: [URL: BandcampAlbum] = [:]
    @ObservationIgnored private var runID = 0
    @ObservationIgnored private var runOrder: BandcampReleaseOrder = .newest
    @ObservationIgnored private var runVinylOnly = false
    @ObservationIgnored private let player: BandcampPlayerService
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private let waitForRoom: @MainActor () async -> Void

    init(
        player: BandcampPlayerService? = nil,
        fetch: Fetch? = nil,
        waitForRoom: (@MainActor () async -> Void)? = nil
    ) {
        self.player = player ?? .shared
        self.fetch = fetch ?? Self.fetchFromBandcamp
        self.waitForRoom = waitForRoom ?? { try? await Task.sleep(for: .seconds(2)) }
    }

    var isBusy: Bool {
        if case .loading = self.state {
            return true
        }
        return false
    }

    static func fetchFromBandcamp(_ url: URL, interactive: Bool) async -> BandcampAlbum? {
        if let cached = DigBandcampAlbumCache.shared.cachedAlbum(for: url) {
            return cached
        }
        let album = try? await BandcampClient.shared.album(at: url, interactive: interactive)
        if let album {
            DigBandcampAlbumCache.shared.remember(album)
        }
        return album
    }

    static func preordered(_ items: [BandcampItem], by order: BandcampReleaseOrder) -> [BandcampItem] {
        switch order {
        case .newest:
            items
        case .oldest:
            items.reversed()
        case .titleAscending:
            items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .titleDescending:
            items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedDescending }
        case .shuffle:
            items.shuffled()
        }
    }

    func playAll(_ releases: [BandcampItem]) async {
        self.runID += 1
        let runID = self.runID
        self.runOrder = self.order
        self.runVinylOnly = self.vinylOnly
        let targets = Self.preordered(Array(releases.filter(\.kind.isRelease).prefix(Self.maxReleases)), by: self.runOrder)
        guard !targets.isEmpty else {
            self.state = .empty
            return
        }
        self.queuedTrackCount = nil
        self.isFilling = false
        self.state = .loading(done: 0, total: targets.count)
        guard let next = await self.startFirst(of: targets, runID: runID) else { return }
        self.state = .idle
        guard next < targets.count else { return }
        self.isFilling = true
        await self.fill(targets, from: next, queueID: self.player.queueID, runID: runID)
        if runID == self.runID {
            self.isFilling = false
        }
    }

    private func startFirst(of targets: [BandcampItem], runID: Int) async -> Int? {
        var next = 0
        var failures = 0
        while next < targets.count {
            let start = next
            let count = start == 0 ? 1 : min(Self.batchSize, targets.count - start)
            next = start + count
            let interactive = start == 0
            let tasks = (start ..< next).map { position in
                (position: position, task: Task { await self.album(for: targets[position].url, interactive: interactive) })
            }
            var loaded: [(position: Int, album: BandcampAlbum?)] = []
            for entry in tasks {
                let album = await entry.task.value
                loaded.append((entry.position, album))
            }
            guard runID == self.runID else { return nil }
            self.state = .loading(done: next, total: targets.count)
            for entry in loaded {
                guard let album = entry.album else {
                    failures += 1
                    continue
                }
                let tracks = self.tracks(of: [(entry.position, album)])
                guard !tracks.isEmpty else { continue }
                HapticService.playback()
                self.player.play(tracks)
                self.queuedTrackCount = self.player.queue.count
                return entry.position + 1
            }
        }
        self.state = failures == targets.count
            ? .failed(String(localized: "Bandcamp did not answer. Try again in a moment."))
            : .empty
        return nil
    }

    private func fill(_ targets: [BandcampItem], from first: Int, queueID: Int, runID: Int) async {
        var next = first
        var releaseStarts = [0]
        while next < targets.count {
            while self.releasesAhead(releaseStarts) >= Self.lookahead {
                await self.waitForRoom()
                guard runID == self.runID, self.player.queueID == queueID, !Task.isCancelled else { return }
            }
            let start = next
            let batch = Array(targets[start ..< min(start + Self.batchSize, targets.count)].enumerated())
            next = start + batch.count
            let tasks = batch.map { offset, item in
                (position: start + offset, task: Task { await self.album(for: item.url, interactive: false) })
            }
            var loaded: [(position: Int, album: BandcampAlbum)] = []
            for entry in tasks {
                if let album = await entry.task.value {
                    loaded.append((entry.position, album))
                }
            }
            guard runID == self.runID, self.player.queueID == queueID else { return }
            for album in BandcampReleaseQueue.ordered(loaded, by: self.runOrder, vinylOnly: self.runVinylOnly) {
                let before = self.player.queue.count
                self.player.append(BandcampReleaseQueue.tracks(of: [album]))
                if self.player.queue.count > before {
                    releaseStarts.append(before)
                }
            }
            self.queuedTrackCount = self.player.queue.count
        }
    }

    func cancel() {
        self.runID += 1
        self.isFilling = false
        self.state = .idle
    }

    private func tracks(of albums: [(position: Int, album: BandcampAlbum)]) -> [BandcampTrack] {
        BandcampReleaseQueue.tracks(of: BandcampReleaseQueue.ordered(albums, by: self.runOrder, vinylOnly: self.runVinylOnly))
    }

    private func releasesAhead(_ starts: [Int]) -> Int {
        let current = self.player.currentIndex ?? 0
        return starts.count { $0 > current }
    }

    private func album(for url: URL, interactive: Bool) async -> BandcampAlbum? {
        if let cached = self.cache[url] {
            return cached
        }
        let album = await BandcampRequestLimiter.$isInteractive.withValue(interactive) {
            await self.fetch(url, interactive)
        }
        if let album {
            self.cache[url] = album
        }
        return album
    }
}
