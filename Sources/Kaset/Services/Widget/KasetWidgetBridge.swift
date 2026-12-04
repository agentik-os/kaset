import Foundation
import KasetWidgetKit
import Observation
import WidgetKit

@MainActor
final class KasetWidgetBridge {
    static let shared = KasetWidgetBridge()

    private struct ChannelState {
        let channelId: String
        var isSubscribed: Bool?
    }

    private weak var playerService: PlayerService?
    private weak var youtubePlayerService: YouTubePlayerService?
    private weak var arbiter: PlaybackArbiter?
    private var youtubeClient: (any YouTubeClientProtocol)?
    private var isMusicEnabled: () -> Bool = { true }

    private var observers: [NSObjectProtocol] = []
    private var lastSnapshot: KasetWidgetSnapshot?
    private var hasWrittenEmptyState = false
    private var lastArtworkURL: String?
    private var artworkTask: Task<Void, Never>?
    private var publishTask: Task<Void, Never>?
    private var channelStates: [String: ChannelState] = [:]
    private var channelLookups: Set<String> = []
    private var isStarted = false
    private let logger = DiagnosticsLogger.app
    var likeController: DiggingLikeController = .shared
    var bandcampTrack: @MainActor () -> BandcampTrack? = { BandcampPlayerService.shared.currentTrack }

    func start(
        playerService: PlayerService,
        youtubePlayerService: YouTubePlayerService,
        arbiter: PlaybackArbiter,
        youtubeClient: any YouTubeClientProtocol,
        isMusicEnabled: @escaping () -> Bool
    ) {
        self.attach(
            playerService: playerService,
            youtubePlayerService: youtubePlayerService,
            arbiter: arbiter,
            isMusicEnabled: isMusicEnabled
        )
        self.youtubeClient = youtubeClient
        guard !self.isStarted else { return }
        self.isStarted = true
        self.registerActionObservers()
        self.observe()
        self.logger.info("Widget bridge started")
    }

    func attach(
        playerService: PlayerService,
        youtubePlayerService: YouTubePlayerService,
        arbiter: PlaybackArbiter,
        isMusicEnabled: @escaping () -> Bool
    ) {
        self.playerService = playerService
        self.youtubePlayerService = youtubePlayerService
        self.arbiter = arbiter
        self.isMusicEnabled = isMusicEnabled
    }

    private var routesToVideo: Bool {
        guard let youtube = self.youtubePlayerService, youtube.currentVideo != nil else { return false }
        return self.arbiter?.routesMediaKeysToVideo == true || !self.isMusicEnabled()
    }

    private var routesToBandcamp: Bool {
        self.arbiter?.activeSource == .bandcamp && self.bandcampTrack() != nil
    }

    private var likeSource: AppSource? {
        if self.routesToBandcamp {
            return .bandcamp
        }
        if self.routesToVideo {
            return .video
        }
        return self.playerService?.currentTrack == nil ? nil : .music
    }

    private var currentVideoId: String? {
        if self.routesToBandcamp {
            return nil
        }
        if self.routesToVideo {
            return self.youtubePlayerService?.currentVideo?.videoId
        }
        return self.playerService?.currentTrack?.videoId
    }

    func makeSnapshot() -> KasetWidgetSnapshot? {
        if self.routesToBandcamp, let track = self.bandcampTrack() {
            let bandcamp = BandcampPlayerService.shared
            return KasetWidgetSnapshot(
                source: .bandcamp,
                title: track.title,
                subtitle: [track.artist, track.albumTitle].compactMap(\.self).joined(separator: " — "),
                isPlaying: bandcamp.isPlaying,
                isLiked: self.likeController.isBandcampLiked(track),
                isSubscribed: nil,
                canSubscribe: false,
                volume: bandcamp.volume,
                artworkURL: track.artURL?.absoluteString,
                queueLabel: "Bandcamp"
            )
        }
        if self.routesToVideo, let youtube = self.youtubePlayerService, let video = youtube.currentVideo {
            let channel = self.channelStates[video.videoId]
            let queueLabel = youtube.channelQueue.flatMap { queue in
                queue.position(of: video.videoId).map { "\(queue.channelName) · \($0)/\(queue.videos.count)" }
            }
            return KasetWidgetSnapshot(
                source: .video,
                title: video.title,
                subtitle: video.channelName,
                isPlaying: youtube.isPlaying,
                isLiked: self.likeController.isYouTubeLiked(
                    youtubePlayer: youtube,
                    hasPersonalAccount: self.playerService?.canPerformAccountMutation ?? false
                ),
                isSubscribed: channel?.isSubscribed,
                canSubscribe: channel != nil || video.channelId != nil,
                volume: youtube.volume,
                artworkURL: Self.videoArtworkURL(for: video),
                queueLabel: queueLabel
            )
        }

        guard let player = self.playerService, let track = player.currentTrack else { return nil }
        let channel = self.channelStates[track.videoId]
        let artists = track.artists.map(\.name).filter { !$0.isEmpty }
        return KasetWidgetSnapshot(
            source: .music,
            title: track.title,
            subtitle: artists.isEmpty ? nil : artists.joined(separator: ", "),
            isPlaying: player.isPlaying,
            isLiked: self.likeController.isMusicLiked(playerService: player),
            isSubscribed: channel?.isSubscribed,
            canSubscribe: channel != nil || track.artists.contains { $0.publicChannelId != nil },
            volume: player.volume,
            artworkURL: Self.musicArtworkURL(for: track),
            queueLabel: nil
        )
    }

    private func observe() {
        withObservationTracking {
            _ = self.makeSnapshot()
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.schedulePublish()
                self?.observe()
            }
        }
        self.schedulePublish()
    }

    private func schedulePublish() {
        self.publishTask?.cancel()
        self.publishTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.publish()
        }
    }

    private func publish() {
        let snapshot = self.makeSnapshot()
        if let videoId = self.currentVideoId {
            self.lookUpChannelIfNeeded(videoId: videoId)
        }

        if let snapshot, let lastSnapshot, snapshot.isSameContent(as: lastSnapshot) {
            return
        }
        if snapshot == nil, self.lastSnapshot == nil, self.hasWrittenEmptyState {
            return
        }

        do {
            try KasetWidgetStore.write(snapshot)
            self.lastSnapshot = snapshot
            self.hasWrittenEmptyState = snapshot == nil
        } catch {
            self.logger.error("Widget snapshot write failed: \(error.localizedDescription)")
            return
        }

        self.updateArtwork(snapshot?.artworkURL)
        WidgetCenter.shared.reloadTimelines(ofKind: KasetWidgetStore.widgetKind)
    }

    private func updateArtwork(_ urlString: String?) {
        guard urlString != self.lastArtworkURL else { return }
        self.lastArtworkURL = urlString
        self.artworkTask?.cancel()
        guard let urlString, let url = URL(string: urlString) else {
            try? KasetWidgetStore.writeArtwork(nil)
            return
        }
        self.artworkTask = Task { @MainActor [weak self] in
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  !Task.isCancelled,
                  self?.lastArtworkURL == urlString
            else { return }
            try? KasetWidgetStore.writeArtwork(data)
            WidgetCenter.shared.reloadTimelines(ofKind: KasetWidgetStore.widgetKind)
        }
    }

    private func lookUpChannelIfNeeded(videoId: String) {
        guard self.channelStates[videoId] == nil,
              !self.channelLookups.contains(videoId),
              let client = self.youtubeClient
        else { return }
        self.channelLookups.insert(videoId)
        Task { @MainActor [weak self] in
            let data = try? await client.getWatchNext(videoId: videoId)
            guard let self else { return }
            self.channelLookups.remove(videoId)
            guard let channelId = data?.channel?.channelId else { return }
            self.channelStates[videoId] = ChannelState(channelId: channelId, isSubscribed: data?.isSubscribed)
            self.schedulePublish()
        }
    }

    private func registerActionObservers() {
        let center = DistributedNotificationCenter.default()
        for action in KasetWidgetAction.allCases {
            let observer = center.addObserver(forName: action.notificationName, object: nil, queue: .main) { _ in
                Task { @MainActor in
                    await KasetWidgetBridge.shared.perform(action)
                }
            }
            self.observers.append(observer)
        }
    }

    func toggleLike() async {
        await self.likeController.toggleNowPlaying(self.likeSource)?.value
    }

    func perform(_ action: KasetWidgetAction) async {
        self.logger.info("Widget action: \(action.rawValue)")
        switch action {
        case .togglePlayPause:
            try? AppIntentsBridge.shared.sendTransportCommand(.togglePlayPause)
        case .next:
            try? AppIntentsBridge.shared.sendTransportCommand(.trackNavigation(direction: .forward))
        case .previous:
            try? AppIntentsBridge.shared.sendTransportCommand(.trackNavigation(direction: .backward))
        case .toggleLike:
            await self.toggleLike()
        case .toggleSubscribe:
            await self.toggleSubscription()
        case .volumeUp:
            await self.adjustVolume(by: KasetWidgetAction.volumeStep)
        case .volumeDown:
            await self.adjustVolume(by: -KasetWidgetAction.volumeStep)
        }
        self.schedulePublish()
    }

    private func adjustVolume(by delta: Double) async {
        if self.routesToBandcamp {
            let bandcamp = BandcampPlayerService.shared
            bandcamp.volume = min(1.0, max(0.0, bandcamp.volume + delta))
        } else if self.routesToVideo, let youtube = self.youtubePlayerService {
            youtube.volume = min(1.0, max(0.0, youtube.volume + delta))
        } else if let player = self.playerService {
            await player.setVolume(min(1.0, max(0.0, player.volume + delta)))
        }
    }

    private func toggleSubscription() async {
        guard let videoId = self.currentVideoId, let client = self.youtubeClient else { return }
        var state = self.channelStates[videoId]
        if state == nil, let data = try? await client.getWatchNext(videoId: videoId),
           let channelId = data.channel?.channelId
        {
            state = ChannelState(channelId: channelId, isSubscribed: data.isSubscribed)
        }
        guard var resolved = state else {
            self.logger.info("Widget subscribe: no channel for the current item")
            return
        }
        let subscribe = resolved.isSubscribed != true
        do {
            try await client.setSubscribed(subscribe, channelId: resolved.channelId)
            resolved.isSubscribed = subscribe
            for (key, value) in self.channelStates where value.channelId == resolved.channelId {
                self.channelStates[key]?.isSubscribed = subscribe
            }
            self.channelStates[videoId] = resolved
        } catch {
            self.logger.error("Widget subscribe failed: \(error.localizedDescription)")
        }
    }

    private static func videoArtworkURL(for video: YouTubeVideo) -> String {
        "https://i.ytimg.com/vi/\(video.videoId)/hqdefault.jpg"
    }

    private static func musicArtworkURL(for track: Song) -> String? {
        guard let url = track.thumbnailURL?.absoluteString else {
            return "https://i.ytimg.com/vi/\(track.videoId)/hqdefault.jpg"
        }
        return url.replacingOccurrences(
            of: #"=w\d+-h\d+"#,
            with: "=w544-h544",
            options: .regularExpression
        )
    }
}
