import Foundation
@testable import Kaset

@MainActor
final class FakeBandcampAudioEngine: BandcampAudioEngine {
    weak var delegate: (any BandcampAudioEngineDelegate)?
    var volume: Float = 1
    private(set) var started: [(url: URL, tag: BandcampAudioItemTag)] = []
    private(set) var enqueued: [(url: URL, tag: BandcampAudioItemTag)] = []
    private(set) var removedQueued = 0
    private(set) var advances = 0
    private(set) var plays = 0
    private(set) var pauses = 0
    private(set) var stops = 0
    private(set) var autoplays: [Bool] = []
    var acceptsEnqueue = true

    var lastStartedTag: BandcampAudioItemTag? {
        self.started.last?.tag
    }

    func start(_ url: URL, tag: BandcampAudioItemTag, autoplay: Bool) {
        self.started.append((url, tag))
        self.autoplays.append(autoplay)
    }

    func enqueue(_ url: URL, tag: BandcampAudioItemTag) -> Bool {
        guard self.acceptsEnqueue else { return false }
        self.enqueued.append((url, tag))
        return true
    }

    func removeQueued() {
        self.removedQueued += 1
    }

    func advanceToQueued() {
        self.advances += 1
    }

    func play() {
        self.plays += 1
    }

    func pause() {
        self.pauses += 1
    }

    func seek(to _: Double) {}

    func stop() {
        self.stops += 1
    }
}
