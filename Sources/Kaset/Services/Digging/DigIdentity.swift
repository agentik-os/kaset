import Foundation

enum DigIdentity {
    static let mixBucketSeconds = 30.0

    static func keys(for subject: DigSubject, sightings: [DigSighting] = []) -> Set<String> {
        var keys: Set<String> = []
        let ids = subject.ids

        if subject.kind == .mixMoment, subject.isUnidentified {
            for sighting in sightings {
                if let key = self.mixKey(videoId: sighting.container?.videoId, position: sighting.positionSeconds) {
                    keys.insert(key)
                }
            }
            return keys
        }

        if let id = ids.ytmVideoId, !id.isEmpty {
            keys.insert("ytm:\(id)")
        }
        if let id = ids.youtubeVideoId, !id.isEmpty {
            keys.insert("yt:\(id)")
        }
        if let url = ids.bandcampTrackURL, let path = self.canonicalPath(url) {
            keys.insert("bc:\(path)")
        } else if let url = ids.bandcampAlbumURL, let path = self.canonicalPath(url) {
            if subject.kind == .release {
                keys.insert("bc:\(path)")
            } else {
                keys.insert("bc:\(path)#\(self.normalize(subject.title))")
            }
        }
        if let id = ids.discogsReleaseId, subject.kind == .release {
            keys.insert("dg:\(id)")
        }
        if subject.kind == .track || subject.kind == .video, let text = self.textKey(for: subject) {
            keys.insert(text)
        }
        if subject.kind == .artist || subject.kind == .label || subject.kind == .release {
            let title = self.normalize(subject.title)
            let artist = self.normalize(subject.artist ?? "")
            if !title.isEmpty {
                keys.insert("\(subject.kind.rawValue):\(artist)|\(title)")
            }
        }
        return keys
    }

    static func keys(for candidate: DigCaptureCandidate) -> Set<String> {
        self.keys(for: candidate.subject, sightings: [candidate.sighting(via: .manual, at: Date(timeIntervalSince1970: 0))])
    }

    static func textKey(for subject: DigSubject) -> String? {
        let artist = self.normalize(subject.artist ?? "")
        let title = self.normalize(subject.title)
        guard !artist.isEmpty, !title.isEmpty else { return nil }
        let version = self.normalize(subject.version ?? "")
        return "text:\(artist)|\(title)|\(version)"
    }

    static func mixKey(videoId: String?, position: Double?) -> String? {
        guard let videoId, !videoId.isEmpty, let position else { return nil }
        let bucket = Int((position / self.mixBucketSeconds).rounded()) * Int(self.mixBucketSeconds)
        return "mix:\(videoId)@\(bucket)"
    }

    static func canonicalPath(_ url: URL) -> String? {
        guard let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        var path = url.path().lowercased()
        while path.hasSuffix("/") {
            path.removeLast()
        }
        return host + path
    }

    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
        let mapped = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(mapped)
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
    }
}
