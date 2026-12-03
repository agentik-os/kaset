import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class BandcampPlayerService {
    static let shared = BandcampPlayerService()

    private(set) var queue: [BandcampTrack] = []
    private(set) var currentIndex: Int?
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var playbackError: String?
    private(set) var progress: Double = 0
    private(set) var duration: Double = 0
    var volume: Double = 1.0 {
        didSet {
            self.player.volume = Float(min(1, max(0, self.volume)))
        }
    }

    var currentTrack: BandcampTrack? {
        guard let currentIndex, self.queue.indices.contains(currentIndex) else { return nil }
        return self.queue[currentIndex]
    }

    var hasPrevious: Bool {
        guard let currentIndex else { return false }
        return currentIndex > 0 || self.progress > 3
    }

    var canSeek: Bool {
        self.currentTrack != nil && self.duration > 0
    }

    var hasNext: Bool {
        guard let currentIndex else { return false }
        return self.nextPlayableIndex(after: currentIndex) != nil
    }

    @ObservationIgnored var playbackWillStart: (() -> Void)?

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: Task<Void, Never>?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
    private let logger = DiagnosticsLogger.player

    init() {
        self.player.automaticallyWaitsToMinimizeStalling = true
        self.timeObserver = self.player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: nil
        ) { [weak self] time in
            MainActor.assumeIsolated {
                self?.updateTime(time)
            }
        }
        self.statusObservation = self.player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor in
                self?.isPlaying = status != .paused
                self?.isBuffering = status == .waitingToPlayAtSpecifiedRate
            }
        }
        self.endObserver = Task { @MainActor [weak self] in
            for await notification in NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification) {
                guard let self else { return }
                guard let item = notification.object as? AVPlayerItem, item === self.player.currentItem else { continue }
                self.handleItemEnded()
            }
        }
    }

    func play(_ tracks: [BandcampTrack], startingAt index: Int = 0) {
        let playable = tracks.filter(\.isStreamable)
        guard !playable.isEmpty else {
            self.logger.info("Bandcamp: nothing streamable to play")
            return
        }
        let startTrack = tracks.indices.contains(index) ? tracks[index] : playable[0]
        self.queue = playable
        let start = playable.firstIndex { $0.id == startTrack.id } ?? 0
        self.load(index: start)
    }

    func replaceQueueKeepingCurrent(_ tracks: [BandcampTrack]) {
        guard let current = self.currentTrack else {
            self.play(tracks)
            return
        }
        var playable = tracks.filter(\.isStreamable)
        if let index = playable.firstIndex(where: { $0.id == current.id }) {
            self.queue = playable
            self.currentIndex = index
        } else {
            playable.insert(current, at: 0)
            self.queue = playable
            self.currentIndex = 0
        }
    }

    func playPause() {
        if self.isPlaying {
            self.pause()
        } else {
            self.resume()
        }
    }

    func resume() {
        guard self.currentTrack != nil else { return }
        self.playbackWillStart?()
        self.player.play()
    }

    func pause() {
        self.player.pause()
    }

    func next() {
        guard let currentIndex, let next = self.nextPlayableIndex(after: currentIndex) else { return }
        self.load(index: next)
    }

    func previous() {
        if self.progress > 3 {
            self.seek(to: 0)
            return
        }
        guard let currentIndex, currentIndex > 0 else {
            self.seek(to: 0)
            return
        }
        self.load(index: currentIndex - 1)
    }

    func seek(to seconds: Double) {
        self.player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
        self.progress = max(0, seconds)
    }

    func stop() {
        self.player.pause()
        self.player.replaceCurrentItem(with: nil)
        self.itemStatusObservation = nil
        self.queue = []
        self.currentIndex = nil
        self.progress = 0
        self.duration = 0
        self.isBuffering = false
        self.playbackError = nil
    }

    private func load(index: Int) {
        guard self.queue.indices.contains(index), let url = self.queue[index].streamURL else { return }
        self.currentIndex = index
        self.progress = 0
        self.duration = self.queue[index].duration
        self.playbackError = nil
        self.playbackWillStart?()
        let item = AVPlayerItem(url: url)
        self.itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let message = item.error?.localizedDescription
            Task { @MainActor in
                self?.handleItemFailed(message)
            }
        }
        self.player.replaceCurrentItem(with: item)
        self.player.play()
    }

    private func nextPlayableIndex(after index: Int) -> Int? {
        let next = index + 1
        return self.queue.indices.contains(next) ? next : nil
    }

    private func handleItemFailed(_ message: String?) {
        self.logger.error("Bandcamp: stream failed to load")
        self.playbackError = message ?? String(localized: "This track could not be played.")
        self.isBuffering = false
    }

    private func handleItemEnded() {
        guard let currentIndex else { return }
        if let next = self.nextPlayableIndex(after: currentIndex) {
            self.load(index: next)
        } else {
            self.isPlaying = false
            self.progress = self.duration
        }
    }

    private func updateTime(_ time: CMTime) {
        let seconds = time.seconds
        if seconds.isFinite {
            self.progress = seconds
        }
        if let itemDuration = self.player.currentItem?.duration.seconds, itemDuration.isFinite, itemDuration > 0 {
            self.duration = itemDuration
        }
    }
}
