import Foundation
import Observation

@MainActor
@Observable
final class BandcampPlayerService {
    static let shared = BandcampPlayerService()
    static let preloadLeadTime: Double = 30
    static let maxConsecutiveFailures = 3

    private(set) var queue: [BandcampTrack] = []
    private(set) var currentIndex: Int?
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var playbackError: String?
    private(set) var progress: Double = 0
    private(set) var duration: Double = 0
    private(set) var queueID = 0
    var volume: Double = 1.0 {
        didSet {
            self.engine.volume = Float(min(1, max(0, self.volume)))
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

    @ObservationIgnored private let engine: any BandcampAudioEngine
    @ObservationIgnored private let streamURLs: BandcampStreamURLCache
    @ObservationIgnored private let refetch: @MainActor (BandcampTrack) async -> URL?
    @ObservationIgnored private let trace: BandcampPlaybackTrace
    @ObservationIgnored private(set) var installedTag: BandcampAudioItemTag?
    @ObservationIgnored private(set) var queuedTag: BandcampAudioItemTag?
    @ObservationIgnored private(set) var preloadFailedIndex: Int?
    @ObservationIgnored private(set) var wantsPlayback = false
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var preloadTask: Task<Void, Never>?
    @ObservationIgnored private var loadSerial = 0
    @ObservationIgnored private var retriedCurrent = false
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private var finishedQueue = false
    private let logger = DiagnosticsLogger.player

    init(
        engine: (any BandcampAudioEngine)? = nil,
        streamURLs: BandcampStreamURLCache = .shared,
        refetch: (@MainActor (BandcampTrack) async -> URL?)? = nil,
        trace: BandcampPlaybackTrace = BandcampPlaybackTrace()
    ) {
        self.engine = engine ?? AVBandcampAudioEngine()
        self.streamURLs = streamURLs
        self.refetch = refetch ?? Self.refetchFromBandcamp
        self.trace = trace
        self.engine.delegate = self
    }

    var queuedNextIndex: Int? {
        self.queuedTag?.index
    }

    var isAwaitingStart: Bool {
        guard let currentIndex else { return false }
        return self.installedTag?.index != currentIndex
    }

    static func refetchFromBandcamp(_ track: BandcampTrack) async -> URL? {
        guard let albumURL = track.albumURL else { return nil }
        let album = try? await BandcampClient.shared.album(at: albumURL)
        return album?.tracks.first { $0.id == track.id }?.streamURL
    }

    func play(_ tracks: [BandcampTrack], startingAt index: Int = 0) {
        let playable = tracks.filter(\.isStreamable)
        guard !playable.isEmpty else {
            self.logger.info("Bandcamp: nothing streamable to play")
            return
        }
        let startTrack = tracks.indices.contains(index) ? tracks[index] : playable[0]
        self.queueID += 1
        self.queue = playable
        self.streamURLs.remember(playable)
        let start = playable.firstIndex { $0.id == startTrack.id } ?? 0
        self.consecutiveFailures = 0
        self.load(index: start)
    }

    func append(_ tracks: [BandcampTrack]) {
        let known = Set(self.queue.map(\.id))
        var seen = known
        let added = tracks.filter { $0.isStreamable && seen.insert($0.id).inserted }
        guard !added.isEmpty else { return }
        self.queue.append(contentsOf: added)
        self.streamURLs.remember(added)
        guard let currentIndex else { return }
        if self.finishedQueue {
            self.load(index: currentIndex + 1)
        } else if self.isPlaying, !self.isBuffering {
            self.preloadNext()
        }
    }

    func play(queueIndex index: Int) {
        guard self.queue.indices.contains(index) else { return }
        self.consecutiveFailures = 0
        self.load(index: index)
    }

    var upNext: [(index: Int, track: BandcampTrack)] {
        guard let currentIndex else { return self.queue.enumerated().map { ($0.offset, $0.element) } }
        return self.queue.enumerated().filter { $0.offset > currentIndex }.map { ($0.offset, $0.element) }
    }

    func playPause() {
        if self.isPlaying || (self.isAwaitingStart && self.wantsPlayback) {
            self.pause()
        } else {
            self.resume()
        }
    }

    func resume() {
        guard self.currentTrack != nil else { return }
        self.playbackWillStart?()
        self.wantsPlayback = true
        if self.finishedQueue, let currentIndex {
            self.load(index: currentIndex)
            return
        }
        if self.isAwaitingStart {
            if self.loadTask == nil, let currentIndex {
                self.load(index: currentIndex)
            }
            return
        }
        self.engine.play()
    }

    func pause() {
        self.wantsPlayback = false
        self.engine.pause()
    }

    func next() {
        guard let currentIndex, let next = self.nextPlayableIndex(after: currentIndex) else { return }
        self.consecutiveFailures = 0
        if let queuedTag, queuedTag.index == next {
            self.adopt(index: next, tag: queuedTag)
            self.engine.advanceToQueued()
            return
        }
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
        self.consecutiveFailures = 0
        self.load(index: currentIndex - 1)
    }

    func seek(to seconds: Double) {
        self.engine.seek(to: seconds)
        self.progress = max(0, seconds)
    }

    func stop() {
        self.queueID += 1
        self.loadSerial += 1
        self.loadTask?.cancel()
        self.loadTask = nil
        self.preloadTask?.cancel()
        self.preloadTask = nil
        self.engine.stop()
        self.queue = []
        self.currentIndex = nil
        self.installedTag = nil
        self.queuedTag = nil
        self.preloadFailedIndex = nil
        self.wantsPlayback = false
        self.progress = 0
        self.duration = 0
        self.isBuffering = false
        self.playbackError = nil
        self.finishedQueue = false
    }

    private func makeTag(_ index: Int) -> BandcampAudioItemTag {
        self.attempts += 1
        return BandcampAudioItemTag(generation: self.queueID, index: index, attempt: self.attempts)
    }

    private func isInstalled(_ index: Int?) -> Bool {
        guard let index, let installedTag else { return false }
        return installedTag.generation == self.queueID && installedTag.index == index
    }

    private func load(index: Int, forceRefresh: Bool = false, isRetry: Bool = false) {
        guard self.queue.indices.contains(index) else { return }
        let track = self.queue[index]
        self.loadSerial += 1
        let serial = self.loadSerial
        self.loadTask?.cancel()
        self.loadTask = nil
        self.preloadTask?.cancel()
        self.preloadTask = nil
        self.currentIndex = index
        self.installedTag = nil
        self.queuedTag = nil
        self.preloadFailedIndex = nil
        self.progress = 0
        self.duration = track.duration
        self.playbackError = nil
        self.finishedQueue = false
        if !isRetry {
            self.retriedCurrent = false
            self.wantsPlayback = true
        }
        self.playbackWillStart?()
        self.isBuffering = true
        if !forceRefresh, let url = self.streamURLs.usableURL(for: track) {
            self.trace.begin(trackID: track.id, cacheHit: true)
            self.start(url, index: index)
            return
        }
        self.trace.begin(trackID: track.id, cacheHit: false)
        self.engine.pause()
        self.loadTask = Task { [weak self] in
            guard let self else { return }
            let url = await self.resolveURL(for: track, forceRefresh: forceRefresh, interactive: true)
            guard serial == self.loadSerial, !Task.isCancelled else { return }
            self.loadTask = nil
            guard let url else {
                self.handleUnplayable(index: index, message: nil)
                return
            }
            self.start(url, index: index)
        }
    }

    private func start(_ url: URL, index: Int) {
        let tag = self.makeTag(index)
        self.preloadTask?.cancel()
        self.preloadTask = nil
        self.queuedTag = nil
        self.installedTag = tag
        self.engine.start(url, tag: tag, autoplay: self.wantsPlayback)
    }

    private func resolveURL(for track: BandcampTrack, forceRefresh: Bool, interactive: Bool) async -> URL? {
        if !forceRefresh, let url = self.streamURLs.usableURL(for: track) {
            return url
        }
        let refetched = await BandcampRequestLimiter.$isInteractive.withValue(interactive) {
            await self.refetch(track)
        }
        if let refreshed = refetched {
            self.streamURLs.remember([BandcampTrack(
                id: track.id, title: track.title, artist: track.artist, trackNumber: track.trackNumber,
                duration: track.duration, streamURL: refreshed, albumTitle: track.albumTitle,
                albumURL: track.albumURL, artURL: track.artURL
            )])
            return refreshed
        }
        return forceRefresh ? nil : self.streamURLs.unexpiredURL(for: track)
    }

    private func preloadNext() {
        guard self.queuedTag == nil, self.preloadTask == nil, let currentIndex, self.isInstalled(currentIndex),
              let next = self.nextPlayableIndex(after: currentIndex), next != self.preloadFailedIndex
        else { return }
        let track = self.queue[next]
        if let url = self.streamURLs.usableURL(for: track) {
            self.enqueueNext(url, index: next)
            return
        }
        let serial = self.loadSerial
        self.preloadTask = Task { [weak self] in
            guard let self else { return }
            let url = await self.resolveURL(for: track, forceRefresh: false, interactive: false)
            guard serial == self.loadSerial, !Task.isCancelled else { return }
            self.preloadTask = nil
            guard let url else {
                self.preloadFailedIndex = next
                return
            }
            guard self.currentIndex == currentIndex, self.isInstalled(currentIndex), self.queuedTag == nil else { return }
            self.enqueueNext(url, index: next)
        }
    }

    private func enqueueNext(_ url: URL, index: Int) {
        let tag = self.makeTag(index)
        if self.engine.enqueue(url, tag: tag) {
            self.queuedTag = tag
        } else {
            self.preloadFailedIndex = index
        }
    }

    private func adopt(index: Int, tag: BandcampAudioItemTag) {
        self.loadSerial += 1
        self.loadTask?.cancel()
        self.loadTask = nil
        self.preloadTask?.cancel()
        self.preloadTask = nil
        self.currentIndex = index
        self.installedTag = tag
        self.queuedTag = nil
        self.preloadFailedIndex = nil
        self.progress = 0
        self.duration = self.queue.indices.contains(index) ? self.queue[index].duration : 0
        self.playbackError = nil
        self.retriedCurrent = false
        self.finishedQueue = false
        self.playbackWillStart?()
    }

    private func nextPlayableIndex(after index: Int) -> Int? {
        let next = index + 1
        return self.queue.indices.contains(next) ? next : nil
    }

    private func handleUnplayable(index: Int, message: String?) {
        self.consecutiveFailures += 1
        self.logger.error("Bandcamp: stream failed to load")
        if self.consecutiveFailures < Self.maxConsecutiveFailures, let next = self.nextPlayableIndex(after: index) {
            self.load(index: next)
            return
        }
        self.playbackError = message ?? String(localized: "This track could not be played.")
        self.isBuffering = false
    }

    private func handleItemEnded() {
        guard let currentIndex else { return }
        if self.queuedTag != nil {
            return
        }
        if let next = self.nextPlayableIndex(after: currentIndex) {
            self.load(index: next)
        } else {
            self.isPlaying = false
            self.progress = self.duration
            self.finishedQueue = true
        }
    }
}

extension BandcampPlayerService: BandcampAudioEngineDelegate {
    func audioEngine(isPlaying: Bool, isBuffering: Bool) {
        self.isPlaying = isPlaying
        self.isBuffering = isBuffering
        if isPlaying, !isBuffering {
            self.consecutiveFailures = 0
            self.trace.firstAudio()
        }
    }

    func audioEngineItemBecameCurrent(_ tag: BandcampAudioItemTag) {
        guard tag == self.queuedTag, self.queue.indices.contains(tag.index) else { return }
        self.adopt(index: tag.index, tag: tag)
    }

    func audioEngineItemLikelyToKeepUp(_ tag: BandcampAudioItemTag) {
        guard tag == self.installedTag, self.isInstalled(self.currentIndex) else { return }
        self.preloadNext()
    }

    func audioEngineItemEnded(_ tag: BandcampAudioItemTag) {
        guard tag == self.installedTag, self.isInstalled(self.currentIndex) else { return }
        self.handleItemEnded()
    }

    func audioEngineItemFailed(_ tag: BandcampAudioItemTag, message: String?) {
        guard tag.generation == self.queueID, self.queue.indices.contains(tag.index) else { return }
        let track = self.queue[tag.index]
        if tag == self.queuedTag {
            self.queuedTag = nil
            self.preloadFailedIndex = tag.index
            self.engine.removeQueued()
            self.streamURLs.invalidate(track.id)
            return
        }
        guard tag == self.installedTag, tag.index == self.currentIndex else { return }
        self.installedTag = nil
        self.streamURLs.invalidate(track.id)
        if !self.retriedCurrent {
            self.retriedCurrent = true
            self.load(index: tag.index, forceRefresh: true, isRetry: true)
            return
        }
        self.handleUnplayable(index: tag.index, message: message)
    }

    func audioEngineTime(_ seconds: Double, itemDuration: Double?) {
        guard self.isInstalled(self.currentIndex) else { return }
        self.progress = seconds
        if let itemDuration {
            self.duration = itemDuration
        }
        if self.duration > 0, self.duration - seconds < Self.preloadLeadTime {
            self.preloadNext()
        }
    }
}
