import Foundation

enum DigCaptureCandidateFactory {
    static let minimumMixDuration: TimeInterval = 600

    static func musicURL(videoId: String, position _: Double? = nil) -> URL? {
        var components = URLComponents(string: "https://music.youtube.com/watch")
        components?.queryItems = [URLQueryItem(name: "v", value: videoId)]
        return components?.url
    }

    static func youtubeURL(videoId: String, position: Double? = nil) -> URL? {
        var components = URLComponents(string: "https://www.youtube.com/watch")
        var items = [URLQueryItem(name: "v", value: videoId)]
        if let position, position >= 1 {
            items.append(URLQueryItem(name: "t", value: "\(Int(position))s"))
        }
        components?.queryItems = items
        return components?.url
    }

    static func song(
        _ song: Song,
        position: Double? = nil,
        tracklistEntry: MixTrackEntry? = nil,
        pageContext: String? = nil
    ) -> DigCaptureCandidate {
        let pageURL = self.musicURL(videoId: song.videoId)
        if let entry = tracklistEntry, let position {
            let split = DigVersionParser.split(entry.title)
            let subject = DigSubject(
                kind: .track,
                title: split.title,
                artist: entry.artist,
                version: split.version,
                durationSeconds: entry.duration,
                artworkURL: song.thumbnailURL
            )
            return DigCaptureCandidate(
                subject: subject,
                source: .youtubeMusic,
                pageURL: pageURL,
                container: DigContainer(title: song.title, url: pageURL, channel: song.artistsDisplay, videoId: song.videoId),
                positionSeconds: position,
                tracklistLine: self.tracklistLine(artist: entry.artist, title: entry.title),
                pageContext: pageContext
            )
        }
        let split = DigVersionParser.split(song.title)
        let subject = DigSubject(
            kind: .track,
            title: split.title,
            artist: song.artistsDisplay.isEmpty ? nil : song.artistsDisplay,
            version: split.version,
            release: song.album?.title,
            year: song.album?.year.flatMap { Int($0) },
            durationSeconds: song.duration,
            artworkURL: song.thumbnailURL,
            ids: DigIdentifiers(ytmVideoId: song.videoId)
        )
        return DigCaptureCandidate(
            subject: subject,
            source: .youtubeMusic,
            pageURL: pageURL,
            positionSeconds: self.meaningfulPosition(position, duration: song.duration),
            pageContext: pageContext
        )
    }

    static func album(_ album: Album, pageContext: String? = nil) -> DigCaptureCandidate {
        let artist = album.artists?.map(\.name).joined(separator: ", ")
        let subject = DigSubject(
            kind: .release,
            title: album.title,
            artist: artist?.isEmpty == false ? artist : nil,
            year: album.year.flatMap { Int($0) },
            artworkURL: album.thumbnailURL
        )
        var components = URLComponents(string: "https://music.youtube.com/browse")
        components?.path = "/browse/\(album.id)"
        return DigCaptureCandidate(subject: subject, source: .youtubeMusic, pageURL: components?.url, pageContext: pageContext)
    }

    static func musicPlaylist(_ playlist: Playlist, pageContext: String? = nil) -> DigCaptureCandidate {
        let author = playlist.author?.name
        let subject = DigSubject(
            kind: .release,
            title: playlist.title,
            artist: author?.isEmpty == false ? author : nil,
            artworkURL: playlist.thumbnailURL
        )
        var components = URLComponents(string: "https://music.youtube.com/playlist")
        components?.queryItems = [URLQueryItem(name: "list", value: playlist.id)]
        return DigCaptureCandidate(subject: subject, source: .youtubeMusic, pageURL: components?.url, pageContext: pageContext)
    }

    static func youtubePlaylist(_ playlist: YouTubePlaylist, pageContext: String? = nil) -> DigCaptureCandidate {
        let subject = DigSubject(
            kind: .release,
            title: playlist.title,
            artist: playlist.channelName?.isEmpty == false ? playlist.channelName : nil,
            artworkURL: playlist.thumbnailURL
        )
        var components = URLComponents(string: "https://www.youtube.com/playlist")
        components?.queryItems = [URLQueryItem(name: "list", value: playlist.playlistId)]
        return DigCaptureCandidate(subject: subject, source: .youtube, pageURL: components?.url, pageContext: pageContext)
    }

    static func youtubeVideo(
        _ video: YouTubeVideo,
        channelName: String? = nil,
        position: Double? = nil,
        duration: Double? = nil,
        chapters: [YouTubeChapter] = [],
        pageContext: String? = nil
    ) -> DigCaptureCandidate {
        let channel = channelName ?? video.channelName
        let videoURL = self.youtubeURL(videoId: video.videoId)
        let container = DigContainer(title: video.title, url: videoURL, channel: channel, videoId: video.videoId)

        if let position, let chapter = self.chapter(in: chapters, at: position) {
            let query = VinylQueryParser.query(fromVideoTitle: chapter.title, channelName: nil)
            let hasArtist = !query.artist.isEmpty
            let split = DigVersionParser.split(hasArtist ? query.title : chapter.title)
            let subject = DigSubject(
                kind: .track,
                title: split.title,
                artist: hasArtist ? query.artist : nil,
                version: split.version,
                durationSeconds: chapter.endTime.map { $0 - chapter.startTime },
                artworkURL: video.thumbnailURL
            )
            return DigCaptureCandidate(
                subject: subject,
                source: .youtube,
                pageURL: videoURL,
                container: container,
                positionSeconds: position,
                tracklistLine: chapter.title,
                pageContext: pageContext
            )
        }

        if let position, let duration, duration >= self.minimumMixDuration, !video.isLive {
            let subject = DigSubject(
                kind: .mixMoment,
                title: video.title,
                artist: channel.map(VinylQueryParser.cleanChannelName),
                durationSeconds: duration,
                artworkURL: video.thumbnailURL,
                ids: DigIdentifiers(youtubeVideoId: video.videoId),
                isUnidentified: true
            )
            return DigCaptureCandidate(
                subject: subject,
                source: .youtube,
                pageURL: videoURL,
                container: container,
                positionSeconds: position,
                pageContext: pageContext
            )
        }

        let bracketed = DigVersionParser.split(video.title)
        let query = VinylQueryParser.query(fromVideoTitle: bracketed.title, channelName: channel)
        let titleSplit = bracketed.version == nil ? DigVersionParser.split(query.title) : DigVersionParser.Split(title: query.title, version: bracketed.version)
        let subject = DigSubject(
            kind: .video,
            title: titleSplit.title.isEmpty ? video.title : titleSplit.title,
            artist: query.artist.isEmpty ? nil : query.artist,
            version: titleSplit.version,
            durationSeconds: duration,
            artworkURL: video.thumbnailURL,
            ids: DigIdentifiers(youtubeVideoId: video.videoId)
        )
        return DigCaptureCandidate(
            subject: subject,
            source: .youtube,
            pageURL: videoURL,
            positionSeconds: self.meaningfulPosition(position, duration: duration),
            pageContext: pageContext
        )
    }

    static func bandcampTrack(_ track: BandcampTrack, position: Double? = nil, pageContext: String? = nil) -> DigCaptureCandidate {
        let split = DigVersionParser.split(track.title)
        let isTrackPage = track.albumURL?.path().contains("/track/") == true
        let subject = DigSubject(
            kind: .track,
            title: split.title,
            artist: track.artist.isEmpty ? nil : track.artist,
            version: split.version,
            release: track.albumTitle,
            durationSeconds: track.duration > 0 ? track.duration : nil,
            artworkURL: track.artURL,
            ids: DigIdentifiers(
                bandcampTrackURL: isTrackPage ? track.albumURL : nil,
                bandcampAlbumURL: track.albumURL
            )
        )
        return DigCaptureCandidate(
            subject: subject,
            source: .bandcamp,
            pageURL: track.albumURL,
            positionSeconds: self.meaningfulPosition(position, duration: track.duration),
            pageContext: pageContext
        )
    }

    static func bandcampItem(_ item: BandcampItem, pageContext: String? = nil) -> DigCaptureCandidate {
        let kind: DigSubjectKind = switch item.kind {
        case .album, .track: .release
        case .band, .fan: .artist
        case .label: .label
        }
        let subject = DigSubject(
            kind: kind,
            title: item.title,
            artist: item.artist,
            artworkURL: item.artURL,
            ids: DigIdentifiers(
                bandcampTrackURL: item.kind == .track ? item.url : nil,
                bandcampAlbumURL: item.kind.isRelease ? item.url : nil,
                bandcampTralbumKey: item.tralbumKey
            )
        )
        return DigCaptureCandidate(subject: subject, source: .bandcamp, pageURL: item.url, pageContext: pageContext)
    }

    static func bandcampAlbum(_ album: BandcampAlbum, pageContext: String? = nil) -> DigCaptureCandidate {
        let subject = DigSubject(
            kind: .release,
            title: album.title,
            artist: album.artist,
            year: album.releaseDate.map { Calendar(identifier: .gregorian).component(.year, from: $0) },
            artworkURL: album.artURL,
            ids: DigIdentifiers(bandcampAlbumURL: album.url, bandcampTralbumKey: album.tralbumKey)
        )
        return DigCaptureCandidate(subject: subject, source: .bandcamp, pageURL: album.url, pageContext: pageContext)
    }

    static func chapter(in chapters: [YouTubeChapter], at position: Double) -> YouTubeChapter? {
        let sorted = chapters.sorted { $0.startTime < $1.startTime }
        guard let index = sorted.lastIndex(where: { $0.startTime <= position }) else { return nil }
        let chapter = sorted[index]
        if let end = chapter.endTime, position >= end {
            return nil
        }
        return chapter
    }

    static func tracklistLine(artist: String?, title: String) -> String {
        guard let artist, !artist.isEmpty else { return title }
        return "\(artist) - \(title)"
    }

    private static func meaningfulPosition(_ position: Double?, duration: Double?) -> Double? {
        guard let position, position >= 1 else { return nil }
        guard let duration, duration > 0 else { return position }
        return duration >= self.minimumMixDuration ? position : nil
    }
}
