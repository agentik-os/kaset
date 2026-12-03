import Foundation

public enum DiggerContextText {
    public static func handoffText(
        nowPlaying: DiggerNowPlaying,
        page: DiggerPage,
        date: Date,
        timeZone: TimeZone = .current
    ) -> String {
        var parts = ["Kaset context (\(Self.day(date, timeZone: timeZone)))."]
        parts.append(Self.playingLine(nowPlaying))
        if let pageLine = Self.pageLine(page) {
            parts.append(pageLine)
        }
        parts.append("Dig from here with kasetctl (see the Kaset instructions).")
        return parts.joined(separator: " ")
    }

    public static func panelContext(nowPlaying: DiggerNowPlaying, page: DiggerPage, date: Date, timeZone: TimeZone = .current) -> String {
        var lines = ["Today is \(Self.day(date, timeZone: timeZone))."]
        lines.append(Self.playingLine(nowPlaying))
        if let pageLine = Self.pageLine(page) {
            lines.append(pageLine)
        }
        return lines.joined(separator: "\n")
    }

    static func playingLine(_ nowPlaying: DiggerNowPlaying) -> String {
        guard nowPlaying.source != .none, let title = nowPlaying.title, !title.isEmpty else {
            return "Nothing is playing."
        }
        let verb = nowPlaying.isPlaying ? "Playing" : "Paused"
        let place = switch nowPlaying.source {
        case .bandcamp: "on Bandcamp"
        case .music: "on YouTube Music"
        case .video: "on YouTube"
        case .none: ""
        }
        var line = "\(verb) \(place): \"\(Self.clean(title))\""
        if let artist = nowPlaying.artist, !artist.isEmpty {
            line += " by \(Self.clean(artist))"
        }
        if let album = nowPlaying.album, !album.isEmpty, album != title {
            line += " (from \"\(Self.clean(album))\")"
        }
        if let url = nowPlaying.url, !url.isEmpty {
            line += ", \(url)"
        } else if let videoId = nowPlaying.videoId, !videoId.isEmpty {
            line += ", videoId \(videoId)"
        }
        return line + "."
    }

    static func pageLine(_ page: DiggerPage) -> String? {
        if let url = page.bandcampURL, !url.isEmpty {
            let kind = if url.contains("/album/") {
                "album"
            } else if url.contains("/track/") {
                "track"
            } else {
                "page"
            }
            var line = "Open page: Bandcamp \(kind)"
            if let title = page.title, !title.isEmpty {
                line += " \"\(Self.clean(title))\""
            }
            return line + " \(url)."
        }
        let source = switch page.source {
        case "bandcamp": "Bandcamp"
        case "video": "YouTube"
        case "music": "YouTube Music"
        default: page.source
        }
        guard !source.isEmpty else { return nil }
        if let section = page.section, !section.isEmpty {
            return "Open view: \(source), \(section)."
        }
        return "Open view: \(source)."
    }

    static func day(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\"", with: "'")
            .components(separatedBy: .newlines)
            .joined(separator: " ")
    }
}
