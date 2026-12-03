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

    static let maxReleases = 200
    private static let batchSize = 6

    var order: BandcampReleaseOrder = .newest
    var vinylOnly = false
    private(set) var state: State = .idle
    private(set) var queuedTrackCount: Int?

    @ObservationIgnored private var cache: [URL: BandcampAlbum] = [:]
    @ObservationIgnored private var runID = 0

    var isBusy: Bool {
        if case .loading = self.state { return true }
        return false
    }

    func playAll(_ releases: [BandcampItem]) async {
        self.runID += 1
        let runID = self.runID
        let targets = Array(releases.filter(\.kind.isRelease).prefix(Self.maxReleases))
        guard !targets.isEmpty else {
            self.state = .empty
            return
        }
        self.queuedTrackCount = nil
        self.state = .loading(done: 0, total: targets.count)

        var loaded: [(position: Int, album: BandcampAlbum)] = []
        var failures = 0
        for batchStart in stride(from: 0, to: targets.count, by: Self.batchSize) {
            let batch = Array(targets[batchStart ..< min(batchStart + Self.batchSize, targets.count)].enumerated())
            let tasks = batch.map { offset, item in
                let cached = self.cache[item.url]
                return (position: batchStart + offset, url: item.url, task: Task { () -> BandcampAlbum? in
                    if let cached { return cached }
                    return try? await BandcampClient.shared.album(at: item.url)
                })
            }
            for entry in tasks {
                if let album = await entry.task.value {
                    self.cache[entry.url] = album
                    loaded.append((entry.position, album))
                } else {
                    failures += 1
                }
            }
            guard runID == self.runID else { return }
            self.state = .loading(done: min(batchStart + Self.batchSize, targets.count), total: targets.count)
        }

        let albums = BandcampReleaseQueue.ordered(loaded, by: self.order, vinylOnly: self.vinylOnly)
        let tracks = BandcampReleaseQueue.tracks(of: albums)
        guard !tracks.isEmpty else {
            self.state = failures == targets.count
                ? .failed(String(localized: "Bandcamp did not answer. Try again in a moment."))
                : .empty
            return
        }
        HapticService.playback()
        BandcampPlayerService.shared.play(tracks)
        self.queuedTrackCount = tracks.count
        self.state = .idle
    }

    func cancel() {
        self.runID += 1
        self.state = .idle
    }
}
