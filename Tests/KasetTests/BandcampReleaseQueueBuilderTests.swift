import Foundation
import Testing
@testable import Kaset

@Suite("Play all starts on the first release", .serialized)
@MainActor
struct BandcampReleaseQueueBuilderTests {
    private static func releaseURL(_ index: Int) -> URL {
        URL(string: "https://synthetic-label.bandcamp.com/album/synthetic-release-\(index)") ?? URL(fileURLWithPath: "/")
    }

    private static func item(_ index: Int) -> BandcampItem {
        BandcampItem(id: "synthetic-\(index)", kind: .album, title: "Synthetic Release \(index)", url: self.releaseURL(index))
    }

    private static func album(_ index: Int, streamable: Bool = true, vinyl: Bool = false) -> BandcampAlbum {
        let url = Self.releaseURL(index)
        let stream = BandcampStreamURLCacheTests.syntheticStreamURL(
            trackID: "\(index)",
            ts: String(Int(Date().timeIntervalSince1970) + 86400)
        )
        let track = BandcampTrack(
            id: "synthetic-track-\(index)", title: "Synthetic Track \(index)", artist: "Synthetic Artist", trackNumber: 1,
            duration: 200, streamURL: streamable ? stream : nil, albumTitle: "Synthetic Release \(index)", albumURL: url, artURL: nil
        )
        return BandcampAlbum(
            title: "Synthetic Release \(index)", artist: "Synthetic Artist", url: url, artURL: nil, releaseDate: nil,
            about: nil, tags: [], tracks: [track], packages: vinyl ? [Self.vinylPackage(index)] : [], bandURL: nil,
            digitalPriceText: nil
        )
    }

    private static func vinylPackage(_ index: Int) -> BandcampPackage {
        BandcampPackage(
            id: "synthetic-package-\(index)", typeID: nil, typeName: "Vinyl LP", title: "Synthetic LP \(index)",
            price: nil, currency: nil, isSoldOut: false
        )
    }

    @MainActor
    private final class Fetcher {
        var calls: [(url: URL, interactive: Bool)] = []
        var laneAtCall: [Bool] = []
        var gate: AsyncGate?
        var unstreamable: Set<Int> = []
        var failing: Set<Int> = []
        var vinyl: Set<Int> = []

        func fetch(_ url: URL, interactive: Bool) async -> BandcampAlbum? {
            self.calls.append((url, interactive))
            self.laneAtCall.append(BandcampRequestLimiter.isInteractive)
            guard let index = Int(url.lastPathComponent.replacingOccurrences(of: "synthetic-release-", with: "")) else { return nil }
            if !interactive, let gate {
                await gate.wait()
            }
            if self.failing.contains(index) {
                return nil
            }
            return BandcampReleaseQueueBuilderTests.album(
                index, streamable: !self.unstreamable.contains(index), vinyl: self.vinyl.contains(index)
            )
        }
    }

    private struct Harness {
        let builder: BandcampReleaseQueueBuilder
        let player: BandcampPlayerService
        let engine: FakeBandcampAudioEngine
    }

    private func makeBuilder(_ fetcher: Fetcher) -> Harness {
        let engine = FakeBandcampAudioEngine()
        let player = BandcampPlayerService(engine: engine, streamURLs: BandcampStreamURLCache(), refetch: { _ in nil })
        let builder = BandcampReleaseQueueBuilder(
            player: player,
            fetch: { await fetcher.fetch($0, interactive: $1) },
            waitForRoom: { await Task.yield() }
        )
        return Harness(builder: builder, player: player, engine: engine)
    }

    @Test("Playback starts after the first release, before the others have loaded")
    func playsAfterFirstRelease() async {
        let fetcher = Fetcher()
        let gate = AsyncGate()
        fetcher.gate = gate
        let harness = self.makeBuilder(fetcher)
        let builder = harness.builder
        let player = harness.player
        let engine = harness.engine
        let run = Task { await builder.playAll((0 ..< 5).map(Self.item)) }
        for _ in 0 ..< 200 where engine.started.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(player.queue.map(\.id) == ["synthetic-track-0"])
        #expect(engine.started.count == 1)
        #expect(fetcher.calls.first?.interactive == true)
        #expect(builder.isBusy == false)
        await gate.open()
        await run.value
        #expect(player.queue.map(\.id) == (0 ..< 5).map { "synthetic-track-\($0)" })
        #expect(fetcher.calls.dropFirst().allSatisfy { !$0.interactive })
        #expect(builder.queuedTrackCount == 5)
        #expect(player.currentIndex == 0)
    }

    @Test("A first release without a stream is skipped; only the first fetch is interactive")
    func skipsUnstreamableFirstRelease() async {
        let fetcher = Fetcher()
        fetcher.unstreamable = [0]
        fetcher.failing = [1]
        let harness = self.makeBuilder(fetcher)
        let builder = harness.builder
        let player = harness.player
        await builder.playAll((0 ..< 4).map(Self.item))
        #expect(fetcher.calls.first?.interactive == true)
        #expect(fetcher.calls.dropFirst().allSatisfy { !$0.interactive })
        #expect(player.queue.map(\.id) == ["synthetic-track-2", "synthetic-track-3"])
    }

    @Test("With vinyl only, the search for a first vinyl release runs in the normal lane after the first fetch")
    func vinylSearchIsNotInteractive() async {
        let fetcher = Fetcher()
        fetcher.vinyl = [9, 11]
        let harness = self.makeBuilder(fetcher)
        let builder = harness.builder
        let player = harness.player
        builder.vinylOnly = true
        await builder.playAll((0 ..< 12).map(Self.item))
        #expect(fetcher.calls.count(where: \.interactive) == 1)
        #expect(fetcher.calls.first?.interactive == true)
        #expect(fetcher.laneAtCall.count(where: { $0 }) == 1)
        #expect(player.queue.map(\.id) == ["synthetic-track-9", "synthetic-track-11"])
    }

    @Test("The limiter lane seen by the fetch is interactive for the first release only")
    func laneSeenByFetch() async {
        let fetcher = Fetcher()
        let harness = self.makeBuilder(fetcher)
        await harness.builder.playAll((0 ..< 5).map(Self.item))
        #expect(fetcher.laneAtCall == [true, false, false, false, false])
    }

    @Test("Cancel during the fill stops appending")
    func cancelStopsFill() async {
        let fetcher = Fetcher()
        let gate = AsyncGate()
        fetcher.gate = gate
        let harness = self.makeBuilder(fetcher)
        let builder = harness.builder
        let player = harness.player
        let run = Task { await builder.playAll((0 ..< 5).map(Self.item)) }
        for _ in 0 ..< 200 where !builder.isFilling {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(builder.isFilling)
        builder.cancel()
        #expect(builder.isFilling == false)
        await gate.open()
        await run.value
        #expect(player.queue.map(\.id) == ["synthetic-track-0"])
    }

    @Test("Order and vinyl only are fixed for a run")
    func settingsFrozenPerRun() async {
        let fetcher = Fetcher()
        let gate = AsyncGate()
        fetcher.gate = gate
        let harness = self.makeBuilder(fetcher)
        let builder = harness.builder
        let player = harness.player
        let run = Task { await builder.playAll((0 ..< 4).map(Self.item)) }
        for _ in 0 ..< 200 where !builder.isFilling {
            try? await Task.sleep(for: .milliseconds(5))
        }
        builder.vinylOnly = true
        builder.order = .titleDescending
        await gate.open()
        await run.value
        #expect(player.queue.map(\.id) == (0 ..< 4).map { "synthetic-track-\($0)" })
    }

    @Test("When every release fails, Play all reports that Bandcamp did not answer")
    func allFailures() async {
        let fetcher = Fetcher()
        fetcher.failing = [0, 1]
        let harness = self.makeBuilder(fetcher)
        let builder = harness.builder
        let player = harness.player
        await builder.playAll((0 ..< 2).map(Self.item))
        #expect(player.queue.isEmpty)
        if case .failed = builder.state {} else {
            Issue.record("Expected a failed state, got \(builder.state)")
        }
    }

    @Test("Filling stops when another queue replaces Play all")
    func stopsWhenQueueReplaced() async {
        let fetcher = Fetcher()
        let gate = AsyncGate()
        fetcher.gate = gate
        let harness = self.makeBuilder(fetcher)
        let builder = harness.builder
        let player = harness.player
        let engine = harness.engine
        let run = Task { await builder.playAll((0 ..< 5).map(Self.item)) }
        for _ in 0 ..< 200 where engine.started.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        player.play([Self.album(99).tracks[0]])
        await gate.open()
        await run.value
        #expect(player.queue.map(\.id) == ["synthetic-track-99"])
    }

    @Test("Filling stays a fixed number of releases ahead of playback")
    func lookaheadCap() async {
        let fetcher = Fetcher()
        let engine = FakeBandcampAudioEngine()
        let player = BandcampPlayerService(engine: engine, streamURLs: BandcampStreamURLCache(), refetch: { _ in nil })
        var waits = 0
        let builder = BandcampReleaseQueueBuilder(
            player: player,
            fetch: { await fetcher.fetch($0, interactive: $1) },
            waitForRoom: {
                waits += 1
                player.stop()
            }
        )
        await builder.playAll((0 ..< 30).map(Self.item))
        #expect(waits == 1)
        #expect(fetcher.calls.count < 30)
        #expect(fetcher.calls.count >= BandcampReleaseQueueBuilder.lookahead + 1)
    }

    @Test("Title orders are applied before the first release is chosen")
    func preorderByTitle() {
        let items = [Self.item(2), Self.item(1), Self.item(3)]
        #expect(BandcampReleaseQueueBuilder.preordered(items, by: .titleAscending).map(\.id) == ["synthetic-1", "synthetic-2", "synthetic-3"])
        #expect(BandcampReleaseQueueBuilder.preordered(items, by: .oldest).map(\.id) == ["synthetic-3", "synthetic-1", "synthetic-2"])
        #expect(BandcampReleaseQueueBuilder.preordered(items, by: .newest).map(\.id) == ["synthetic-2", "synthetic-1", "synthetic-3"])
    }
}
