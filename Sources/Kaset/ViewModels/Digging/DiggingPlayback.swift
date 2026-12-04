import Foundation

@MainActor
enum DiggingPlayback {
    enum Target: Hashable {
        case music(videoId: String, position: Double?)
        case youtube(videoId: String, title: String, channel: String?, position: Double?)
        case bandcamp(albumURL: URL, trackTitle: String?, position: Double?)
    }

    static func target(for find: DigFind) -> Target? {
        let subject = find.subject
        let sighting = find.sightings.last { $0.container?.videoId != nil || $0.source == .bandcamp } ?? find.lastSighting
        let position = sighting?.positionSeconds
        if let container = sighting?.container, let videoId = container.videoId {
            if sighting?.source == .youtubeMusic {
                return .music(videoId: videoId, position: position)
            }
            return .youtube(videoId: videoId, title: container.title, channel: container.channel, position: position)
        }
        if let id = subject.ids.ytmVideoId {
            return .music(videoId: id, position: position)
        }
        if let id = subject.ids.youtubeVideoId {
            return .youtube(videoId: id, title: subject.title, channel: subject.artist, position: position)
        }
        if let url = subject.ids.bandcampAlbumURL ?? subject.ids.bandcampTrackURL {
            return .bandcamp(albumURL: url, trackTitle: subject.kind == .track ? subject.title : nil, position: position)
        }
        return nil
    }

    static func webURL(for find: DigFind) -> URL? {
        switch self.target(for: find) {
        case let .music(videoId, _):
            DigCaptureCandidateFactory.musicURL(videoId: videoId)
        case let .youtube(videoId, _, _, position):
            DigCaptureCandidateFactory.youtubeURL(videoId: videoId, position: position)
        case let .bandcamp(albumURL, _, _):
            albumURL
        case nil:
            find.firstSighting?.pageURL
        }
    }

    static func play(_ find: DigFind, store: DiggingMemoryStore, playerService: PlayerService, youtubePlayer: YouTubePlayerService) {
        guard let target = self.target(for: find) else { return }
        store.markPlayed(find.id)
        HapticService.playback()
        switch target {
        case let .music(videoId, position):
            Task {
                await playerService.play(videoId: videoId)
                guard let position, position >= 1 else { return }
                if await self.waitUntil({ playerService.currentTrack?.videoId == videoId && playerService.duration > 0 }) {
                    await playerService.seek(to: position)
                }
            }
        case let .youtube(videoId, title, channel, position):
            let settings = SettingsManager.shared
            let video = YouTubeVideo(videoId: videoId, title: title, channelName: channel)
            if settings.appExperience.includesVideo, settings.appSource != .video, settings.appExperience.enforcedSource == nil {
                settings.appSource = .video
            }
            youtubePlayer.watchRequest = video
            guard let position, position >= 1 else { return }
            Task {
                if await self.waitUntil({ youtubePlayer.currentVideo?.videoId == videoId && youtubePlayer.duration > 0 }) {
                    youtubePlayer.seek(to: position)
                }
            }
        case let .bandcamp(albumURL, trackTitle, position):
            Task {
                guard let album = try? await BandcampRequestLimiter.$isInteractive.withValue(true, operation: {
                    try await DigBandcampAlbumCache.shared.album(at: albumURL, bypassingCooldown: true)
                }) else { return }
                let player = BandcampPlayerService.shared
                let normalized = trackTitle.map(DigIdentity.normalize)
                let index = album.tracks.firstIndex { track in
                    guard let normalized else { return false }
                    return DigIdentity.normalize(DigVersionParser.split(track.title).title) == normalized
                        || DigIdentity.normalize(track.title) == normalized
                } ?? 0
                player.play(album.tracks, startingAt: index)
                guard let position, position >= 1, album.tracks.indices.contains(index) else { return }
                let trackID = album.tracks[index].id
                if await self.waitUntil({ player.currentTrack?.id == trackID && player.duration > 0 }) {
                    player.seek(to: position)
                }
            }
        }
    }

    private static func waitUntil(_ condition: @MainActor () -> Bool, timeout: Duration = .seconds(10)) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if condition() {
                return true
            }
            try? await Task.sleep(for: .milliseconds(250))
            if Task.isCancelled {
                return false
            }
        }
        return condition()
    }
}
