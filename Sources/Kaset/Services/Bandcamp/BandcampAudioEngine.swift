import AVFoundation
import Foundation

struct BandcampAudioItemTag: Hashable, Sendable {
    let generation: Int
    let index: Int
    let attempt: Int
}

@MainActor
protocol BandcampAudioEngineDelegate: AnyObject {
    func audioEngine(isPlaying: Bool, isBuffering: Bool)
    func audioEngineItemBecameCurrent(_ tag: BandcampAudioItemTag)
    func audioEngineItemLikelyToKeepUp(_ tag: BandcampAudioItemTag)
    func audioEngineItemEnded(_ tag: BandcampAudioItemTag)
    func audioEngineItemFailed(_ tag: BandcampAudioItemTag, message: String?)
    func audioEngineTime(_ seconds: Double, itemDuration: Double?)
}

@MainActor
protocol BandcampAudioEngine: AnyObject {
    var delegate: (any BandcampAudioEngineDelegate)? { get set }
    var volume: Float { get set }
    func start(_ url: URL, tag: BandcampAudioItemTag, autoplay: Bool)
    func enqueue(_ url: URL, tag: BandcampAudioItemTag) -> Bool
    func removeQueued()
    func advanceToQueued()
    func play()
    func pause()
    func seek(to seconds: Double)
    func stop()
}

@MainActor
final class AVBandcampAudioEngine: BandcampAudioEngine {
    static let forwardBufferDuration: TimeInterval = 10

    weak var delegate: (any BandcampAudioEngineDelegate)?

    var volume: Float {
        get { self.player.volume }
        set { self.player.volume = newValue }
    }

    private struct Tracked {
        let tag: BandcampAudioItemTag
        let observations: [NSKeyValueObservation]
    }

    private let player = AVQueuePlayer()
    private var tracked: [ObjectIdentifier: Tracked] = [:]
    private var startPending: ObjectIdentifier?
    private var wantsPlayback = false
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var currentItemObservation: NSKeyValueObservation?
    private var notificationTasks: [Task<Void, Never>] = []

    init() {
        self.player.automaticallyWaitsToMinimizeStalling = true
        self.player.actionAtItemEnd = .advance
        self.timeObserver = self.player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: nil
        ) { [weak self] time in
            MainActor.assumeIsolated {
                self?.reportTime(time)
            }
        }
        self.statusObservation = self.player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor in
                self?.delegate?.audioEngine(isPlaying: status != .paused, isBuffering: status == .waitingToPlayAtSpecifiedRate)
            }
        }
        self.currentItemObservation = self.player.observe(\.currentItem, options: [.new]) { [weak self] player, _ in
            let identifier = player.currentItem.map(ObjectIdentifier.init)
            Task { @MainActor in
                self?.currentItemChanged(identifier)
            }
        }
        self.notificationTasks = [
            Task { @MainActor [weak self] in
                for await notification in NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification) {
                    guard let self else { return }
                    guard let item = notification.object as? AVPlayerItem, let tag = self.tracked[ObjectIdentifier(item)]?.tag else {
                        continue
                    }
                    self.tracked[ObjectIdentifier(item)] = nil
                    self.delegate?.audioEngineItemEnded(tag)
                }
            },
            Task { @MainActor [weak self] in
                for await notification in NotificationCenter.default.notifications(named: AVPlayerItem.failedToPlayToEndTimeNotification) {
                    guard let self else { return }
                    guard let item = notification.object as? AVPlayerItem else { continue }
                    let message = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError)?.localizedDescription
                    self.reportFailure(ObjectIdentifier(item), message: message)
                }
            },
        ]
    }

    func start(_ url: URL, tag: BandcampAudioItemTag, autoplay: Bool) {
        self.player.removeAllItems()
        self.tracked = [:]
        let item = self.makeItem(url, tag: tag)
        self.startPending = ObjectIdentifier(item)
        self.player.insert(item, after: nil)
        self.wantsPlayback = autoplay
        if autoplay {
            self.player.play()
        } else {
            self.player.pause()
        }
    }

    func enqueue(_ url: URL, tag: BandcampAudioItemTag) -> Bool {
        let item = self.makeItem(url, tag: tag)
        let last = self.player.items().last
        guard self.player.canInsert(item, after: last) else {
            self.tracked[ObjectIdentifier(item)] = nil
            return false
        }
        self.player.insert(item, after: last)
        return true
    }

    func removeQueued() {
        let current = self.player.currentItem
        for item in self.player.items() where item !== current {
            self.player.remove(item)
            self.tracked[ObjectIdentifier(item)] = nil
        }
    }

    func advanceToQueued() {
        self.player.advanceToNextItem()
        if self.wantsPlayback {
            self.player.play()
        }
    }

    func play() {
        self.wantsPlayback = true
        self.player.play()
    }

    func pause() {
        self.wantsPlayback = false
        self.player.pause()
    }

    func seek(to seconds: Double) {
        self.player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
    }

    func stop() {
        self.wantsPlayback = false
        self.player.pause()
        self.player.removeAllItems()
        self.tracked = [:]
        self.startPending = nil
    }

    private func makeItem(_ url: URL, tag: BandcampAudioItemTag) -> AVPlayerItem {
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = Self.forwardBufferDuration
        let identifier = ObjectIdentifier(item)
        let status = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let likely = item.isPlaybackLikelyToKeepUp
            let message = item.error?.localizedDescription
            Task { @MainActor in
                self?.itemStatusChanged(identifier, status: status, likelyToKeepUp: likely, message: message)
            }
        }
        let keepUp = item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] item, _ in
            let likely = item.isPlaybackLikelyToKeepUp
            let status = item.status
            Task { @MainActor in
                self?.itemStatusChanged(identifier, status: status, likelyToKeepUp: likely, message: nil)
            }
        }
        self.tracked[identifier] = Tracked(tag: tag, observations: [status, keepUp])
        return item
    }

    private func itemStatusChanged(_ identifier: ObjectIdentifier, status: AVPlayerItem.Status, likelyToKeepUp: Bool, message: String?) {
        if status == .failed {
            self.reportFailure(identifier, message: message)
            return
        }
        guard let tag = self.tracked[identifier]?.tag else { return }
        guard status == .readyToPlay, likelyToKeepUp else { return }
        if self.startPending == identifier, self.player.currentItem.map(ObjectIdentifier.init) == identifier {
            self.startPending = nil
            if self.wantsPlayback {
                self.player.playImmediately(atRate: 1)
            }
        }
        self.delegate?.audioEngineItemLikelyToKeepUp(tag)
    }

    private func reportFailure(_ identifier: ObjectIdentifier, message: String?) {
        guard let tag = self.tracked.removeValue(forKey: identifier)?.tag else { return }
        if self.startPending == identifier {
            self.startPending = nil
        }
        self.delegate?.audioEngineItemFailed(tag, message: message)
    }

    private func currentItemChanged(_ identifier: ObjectIdentifier?) {
        guard let identifier, let tag = self.tracked[identifier]?.tag else { return }
        self.delegate?.audioEngineItemBecameCurrent(tag)
    }

    private func reportTime(_ time: CMTime) {
        let seconds = time.seconds
        guard seconds.isFinite else { return }
        let duration = self.player.currentItem?.duration.seconds
        self.delegate?.audioEngineTime(seconds, itemDuration: duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil })
    }
}
