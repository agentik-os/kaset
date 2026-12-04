import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp player: stream URLs, preload, failures", .serialized)
@MainActor
struct BandcampPlayerServiceTests {
    private static func url(_ trackID: String, expiresIn seconds: TimeInterval) -> URL {
        BandcampStreamURLCacheTests.syntheticStreamURL(
            trackID: trackID,
            ts: String(Int(BandcampStreamURLCacheTests.now.timeIntervalSince1970 + seconds))
        )
    }

    private static func track(_ id: String, expiresIn seconds: TimeInterval = 86400) -> BandcampTrack {
        BandcampStreamURLCacheTests.syntheticTrack(id: id, url: self.url(id, expiresIn: seconds))
    }

    @MainActor
    private final class Refetcher {
        var calls: [String] = []
        var interactive: [Bool] = []
        var answers: [String: [URL?]] = [:]
        var gate: AsyncGate?

        func answer(_ track: BandcampTrack) async -> URL? {
            self.calls.append(track.id)
            self.interactive.append(BandcampRequestLimiter.isInteractive)
            if let gate {
                await gate.wait()
            }
            guard var queue = self.answers[track.id], !queue.isEmpty else { return nil }
            let next = queue.removeFirst()
            self.answers[track.id] = queue
            return next
        }
    }

    private struct Harness {
        let service: BandcampPlayerService
        let engine: FakeBandcampAudioEngine
        let refetcher: Refetcher
    }

    private func makeService(trace: BandcampPlaybackTrace = BandcampPlaybackTrace(isEnabled: false)) -> Harness {
        let engine = FakeBandcampAudioEngine()
        let refetcher = Refetcher()
        let service = BandcampPlayerService(
            engine: engine,
            streamURLs: BandcampStreamURLCache(now: { BandcampStreamURLCacheTests.now }),
            refetch: { await refetcher.answer($0) },
            trace: trace
        )
        return Harness(service: service, engine: engine, refetcher: refetcher)
    }

    private func installed(_ engine: FakeBandcampAudioEngine) -> BandcampAudioItemTag {
        engine.lastStartedTag ?? BandcampAudioItemTag(generation: -1, index: -1, attempt: -1)
    }

    private func queued(_ engine: FakeBandcampAudioEngine) -> BandcampAudioItemTag {
        engine.enqueued.last?.tag ?? BandcampAudioItemTag(generation: -1, index: -1, attempt: -1)
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0 ..< 200 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test("A fresh cached URL starts at once, without a refetch")
    func freshURLStartsImmediately() {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        let refetcher = harness.refetcher
        let first = Self.track("t1")
        service.play([first, Self.track("t2")])
        #expect(engine.started.map(\.url) == [first.streamURL])
        #expect(engine.lastStartedTag?.generation == service.queueID)
        #expect(engine.lastStartedTag?.index == 0)
        #expect(engine.autoplays == [true])
        #expect(refetcher.calls.isEmpty)
        #expect(service.currentTrack?.id == "t1")
    }

    @Test("A URL about to expire is fetched again once before playback")
    func expiringURLRefetchesOnce() async {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        let refetcher = harness.refetcher
        let refreshed = Self.url("t1", expiresIn: 86400)
        refetcher.answers["t1"] = [refreshed]
        service.play([Self.track("t1", expiresIn: 60)])
        await self.waitUntil { !engine.started.isEmpty }
        #expect(refetcher.calls == ["t1"])
        #expect(refetcher.interactive == [true])
        #expect(engine.started.map(\.url) == [refreshed])
    }

    @Test("The next track is queued as soon as the current one is likely to keep up")
    func preloadsNextWhenLikelyToKeepUp() {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        let second = Self.track("t2")
        service.play([Self.track("t1"), second])
        #expect(engine.enqueued.isEmpty)
        service.audioEngineItemLikelyToKeepUp(self.installed(engine))
        #expect(engine.enqueued.map(\.url) == [second.streamURL])
        #expect(service.queuedNextIndex == 1)
        service.audioEngineItemLikelyToKeepUp(self.installed(engine))
        #expect(engine.enqueued.count == 1)
    }

    @Test("The next track is queued 30 seconds before the end at the latest")
    func preloadsNextNearTheEnd() {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        service.play([Self.track("t1"), Self.track("t2")])
        service.audioEngineTime(100, itemDuration: 200)
        #expect(engine.enqueued.isEmpty)
        service.audioEngineTime(175, itemDuration: 200)
        #expect(engine.enqueued.count == 1)
    }

    @Test("When the queued item becomes current, the service follows it without restarting the engine")
    func adoptsAdvancedItem() {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        service.play([Self.track("t1"), Self.track("t2")])
        service.audioEngineItemLikelyToKeepUp(self.installed(engine))
        service.audioEngineItemEnded(self.installed(engine))
        service.audioEngineItemBecameCurrent(self.queued(engine))
        #expect(service.currentIndex == 1)
        #expect(engine.started.count == 1)
        #expect(service.queuedNextIndex == nil)
    }

    @Test("Next uses the preloaded item")
    func nextUsesPreloadedItem() {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        service.play([Self.track("t1"), Self.track("t2")])
        service.audioEngineItemLikelyToKeepUp(self.installed(engine))
        service.next()
        #expect(engine.advances == 1)
        #expect(engine.started.count == 1)
        #expect(service.currentIndex == 1)
    }

    @Test("A failed item is fetched again once, then skipped")
    func failedItemRefetchesThenSkips() async {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        let refetcher = harness.refetcher
        let refreshed = Self.url("t1", expiresIn: 7200)
        refetcher.answers["t1"] = [refreshed]
        let second = Self.track("t2")
        service.play([Self.track("t1"), second])
        let firstTag = self.installed(engine)
        service.audioEngineItemFailed(firstTag, message: "synthetic failure")
        await self.waitUntil { engine.started.count == 2 }
        #expect(refetcher.calls == ["t1"])
        #expect(engine.started.last?.url == refreshed)
        #expect(service.currentIndex == 0)

        service.audioEngineItemFailed(firstTag, message: "synthetic failure")
        #expect(service.currentIndex == 0)
        service.audioEngineItemFailed(self.installed(engine), message: "synthetic failure")
        #expect(refetcher.calls == ["t1"])
        #expect(service.currentIndex == 1)
        #expect(engine.started.last?.url == second.streamURL)
        #expect(service.playbackError == nil)
    }

    @Test("A failed last item shows the error after its one refetch")
    func failedLastItemShowsError() async {
        let harness = self.makeService()
        let service = harness.service
        let refetcher = harness.refetcher
        service.play([Self.track("t1")])
        service.audioEngineItemFailed(self.installed(harness.engine), message: "synthetic failure")
        await self.waitUntil { service.playbackError != nil }
        #expect(refetcher.calls == ["t1"])
        #expect(service.playbackError != nil)
        #expect(service.isBuffering == false)
    }

    @Test("A failed preload is dropped and its URL refetched when the track is reached")
    func failedPreloadIsDropped() async {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        let refetcher = harness.refetcher
        let refreshed = Self.url("t2", expiresIn: 7200)
        refetcher.answers["t2"] = [refreshed]
        service.play([Self.track("t1"), Self.track("t2")])
        service.audioEngineItemLikelyToKeepUp(self.installed(engine))
        service.audioEngineItemFailed(self.queued(engine), message: nil)
        #expect(service.queuedNextIndex == nil)
        #expect(engine.removedQueued == 1)
        service.audioEngineTime(190, itemDuration: 200)
        #expect(engine.enqueued.count == 1)
        service.audioEngineItemEnded(self.installed(engine))
        await self.waitUntil { engine.started.count == 2 }
        #expect(refetcher.calls == ["t2"])
        #expect(engine.started.last?.url == refreshed)
    }

    @Test("Events from a replaced queue are ignored")
    func staleEventsIgnored() {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        service.play([Self.track("t1"), Self.track("t2")])
        let old = self.installed(engine)
        service.play([Self.track("t3")])
        service.audioEngineItemEnded(old)
        service.audioEngineItemFailed(old, message: nil)
        #expect(service.currentTrack?.id == "t3")
        #expect(engine.started.count == 2)
    }

    @Test("Appending adds new tracks only and resumes a finished queue")
    func appendResumesFinishedQueue() {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        service.play([Self.track("t1")])
        service.audioEngineItemEnded(self.installed(engine))
        #expect(engine.started.count == 1)
        service.append([Self.track("t1"), Self.track("t2")])
        #expect(service.queue.map(\.id) == ["t1", "t2"])
        #expect(service.currentIndex == 1)
        #expect(engine.started.count == 2)
    }

    @Test("Appending while the current track plays queues the next item")
    func appendPreloadsWhilePlaying() {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        service.play([Self.track("t1")])
        service.audioEngine(isPlaying: true, isBuffering: false)
        service.append([Self.track("t2")])
        #expect(engine.enqueued.map(\.tag.index) == [1])
    }

    @Test("The time-to-first-audio trace measures from load to playing")
    func traceMeasuresFirstAudio() {
        let trace = BandcampPlaybackTrace(isEnabled: true)
        let harness = self.makeService(trace: trace)
        let service = harness.service
        service.play([Self.track("t1")])
        service.audioEngine(isPlaying: true, isBuffering: true)
        #expect(trace.lastMeasurement == nil)
        service.audioEngine(isPlaying: true, isBuffering: false)
        #expect(trace.lastMeasurement?.trackID == "t1")
        #expect(trace.lastMeasurement?.cacheHit == true)
    }

    @Test("The trace is off unless its environment flag is set")
    func traceOffByDefault() {
        let expected = ProcessInfo.processInfo.environment[BandcampPlaybackTrace.environmentKey] == "1"
        #expect(BandcampPlaybackTrace().isEnabled == expected)
        let trace = BandcampPlaybackTrace(isEnabled: false)
        trace.begin(trackID: "t1", cacheHit: false)
        trace.firstAudio()
        #expect(trace.lastMeasurement == nil)
    }

    @Test("Two failure reports for one item give one refetch and no skip")
    func duplicateFailureIsReportedOnce() async {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        let refetcher = harness.refetcher
        let gate = AsyncGate()
        refetcher.gate = gate
        let refreshed = Self.url("t1", expiresIn: 7200)
        refetcher.answers["t1"] = [refreshed]
        service.play([Self.track("t1"), Self.track("t2")])
        let tag = self.installed(engine)
        service.audioEngineItemFailed(tag, message: "synthetic failure")
        service.audioEngineItemFailed(tag, message: "synthetic failure")
        await gate.open()
        await self.waitUntil { engine.started.count == 2 }
        #expect(refetcher.calls == ["t1"])
        #expect(service.currentIndex == 0)
        #expect(engine.started.map(\.url).last == refreshed)
        #expect(engine.started.count == 2)
    }

    @Test("While a URL is refetched, the old item's time does not preload or move progress")
    func oldItemTimeIgnoredDuringRefetch() async {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        let refetcher = harness.refetcher
        let gate = AsyncGate()
        refetcher.gate = gate
        let refreshed = Self.url("t2", expiresIn: 86400)
        refetcher.answers["t2"] = [refreshed]
        service.play([Self.track("t1"), Self.track("t2", expiresIn: 60), Self.track("t3")])
        service.play(queueIndex: 1)
        service.audioEngineTime(190, itemDuration: 200)
        service.audioEngineItemLikelyToKeepUp(self.installed(engine))
        #expect(engine.enqueued.isEmpty)
        #expect(service.queuedNextIndex == nil)
        #expect(service.progress == 0)
        await gate.open()
        await self.waitUntil { engine.started.count == 2 }
        #expect(engine.started.last?.url == refreshed)
        service.audioEngineItemEnded(self.installed(engine))
        #expect(service.currentIndex == 2)
        #expect(engine.started.count == 3)
    }

    @Test("Pause during a URL refetch keeps the new track paused")
    func pauseDuringRefetchHolds() async {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        let refetcher = harness.refetcher
        let gate = AsyncGate()
        refetcher.gate = gate
        refetcher.answers["t1"] = [Self.url("t1", expiresIn: 86400)]
        service.play([Self.track("t1", expiresIn: 60)])
        #expect(service.isAwaitingStart)
        service.playPause()
        #expect(service.wantsPlayback == false)
        await gate.open()
        await self.waitUntil { !engine.started.isEmpty }
        #expect(engine.autoplays == [false])
        #expect(engine.plays == 0)
    }

    @Test("A failed preload is not retried on every time tick, and runs in the normal lane")
    func failedPreloadIsNotRetried() async {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        let refetcher = harness.refetcher
        service.play([Self.track("t1"), Self.track("t2", expiresIn: -10)])
        refetcher.answers["t2"] = [nil]
        service.audioEngineItemLikelyToKeepUp(self.installed(engine))
        await self.waitUntil { service.preloadFailedIndex == 1 }
        for second in stride(from: 171.0, to: 199, by: 0.5) {
            service.audioEngineTime(second, itemDuration: 200)
            await Task.yield()
        }
        #expect(refetcher.calls == ["t2"])
        #expect(refetcher.interactive == [false])
        #expect(engine.enqueued.isEmpty)
    }

    @Test("When the engine refuses the next item, the next track loads when the current one ends")
    func refusedEnqueueFallsBackToLoad() {
        let harness = self.makeService()
        let service = harness.service
        let engine = harness.engine
        engine.acceptsEnqueue = false
        service.play([Self.track("t1"), Self.track("t2")])
        service.audioEngineItemLikelyToKeepUp(self.installed(engine))
        #expect(service.queuedNextIndex == nil)
        service.audioEngineItemEnded(self.installed(engine))
        #expect(service.currentIndex == 1)
        #expect(engine.started.count == 2)
    }
}
