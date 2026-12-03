import DiggerKit
import Foundation

@MainActor
struct DiggerContextProvider {
    weak var playerService: PlayerService?
    weak var youtubePlayerService: YouTubePlayerService?
    weak var arbiter: PlaybackArbiter?

    func nowPlaying() -> DiggerNowPlaying {
        let order: [AppSource] = switch self.arbiter?.activeSource ?? .music {
        case .bandcamp: [.bandcamp, .music, .video]
        case .video: [.video, .music, .bandcamp]
        case .music: [.music, .bandcamp, .video]
        }
        for source in order {
            if let playing = self.nowPlaying(on: source) {
                return playing
            }
        }
        return .nothing
    }

    private func nowPlaying(on source: AppSource) -> DiggerNowPlaying? {
        switch source {
        case .bandcamp:
            let player = BandcampPlayerService.shared
            guard let track = player.currentTrack else { return nil }
            return DiggerNowPlaying(
                source: .bandcamp,
                isPlaying: player.isPlaying,
                title: track.title,
                artist: track.artist.isEmpty ? nil : track.artist,
                album: track.albumTitle,
                url: track.albumURL?.absoluteString,
                position: player.progress,
                duration: player.duration > 0 ? player.duration : nil
            )
        case .music:
            guard SettingsManager.shared.appExperience.includesMusic,
                  let player = self.playerService,
                  let track = player.currentTrack
            else { return nil }
            return DiggerNowPlaying(
                source: .music,
                isPlaying: player.isPlaying,
                title: track.title,
                artist: track.artistsDisplay,
                album: track.album?.title,
                url: "https://music.youtube.com/watch?v=\(track.videoId)",
                videoId: track.videoId,
                position: player.progress,
                duration: player.duration > 0 ? player.duration : track.duration
            )
        case .video:
            guard let youtube = self.youtubePlayerService, let video = youtube.currentVideo else { return nil }
            return DiggerNowPlaying(
                source: .video,
                isPlaying: youtube.isPlaying,
                title: video.title,
                artist: video.channelName,
                url: "https://www.youtube.com/watch?v=\(video.videoId)",
                videoId: video.videoId,
                position: youtube.progress,
                duration: youtube.duration > 0 ? youtube.duration : nil
            )
        }
    }

    func page() -> DiggerPage {
        let source = SettingsManager.shared.appSource
        let tracker = DiggerPageTracker.shared
        var page = DiggerPage(source: source.rawValue, section: tracker.section)
        if source == .bandcamp, let bandcamp = tracker.bandcampPage {
            page.bandcampURL = bandcamp.url.absoluteString
            page.title = bandcamp.title
        }
        return page
    }

    func vinylQuery() -> VinylQuery? {
        let order: [AppSource] = switch self.arbiter?.activeSource ?? .music {
        case .bandcamp: [.bandcamp, .music, .video]
        case .video: [.video, .bandcamp, .music]
        case .music: [.music, .bandcamp, .video]
        }
        for source in order {
            switch source {
            case .bandcamp:
                if let track = BandcampPlayerService.shared.currentTrack {
                    return VinylQuery(artist: track.artist, title: track.albumTitle ?? track.title, sourceURL: track.albumURL)
                }
            case .music:
                if SettingsManager.shared.appExperience.includesMusic, let track = self.playerService?.currentTrack {
                    return VinylQuery(artist: track.artistsDisplay, title: track.title)
                }
            case .video:
                if let video = self.youtubePlayerService?.currentVideo {
                    return VinylQueryParser.query(fromVideoTitle: video.title, channelName: video.channelName)
                }
            }
        }
        return nil
    }

    func currentBandcampRelease() -> URL? {
        if let url = BandcampPlayerService.shared.currentTrack?.albumURL {
            return url
        }
        if let page = DiggerPageTracker.shared.bandcampPage?.url, DiggerBandcampURL.isRelease(page) {
            return page
        }
        return nil
    }

    func handoffText(date: Date = Date()) -> String {
        DiggerContextText.handoffText(nowPlaying: self.nowPlaying(), page: self.page(), date: date)
    }

    func panelContext(date: Date = Date()) -> String {
        DiggerContextText.panelContext(nowPlaying: self.nowPlaying(), page: self.page(), date: date)
    }
}
