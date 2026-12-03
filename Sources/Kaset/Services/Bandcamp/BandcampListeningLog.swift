import Foundation
import Observation

struct BandcampReleaseRef: Hashable, Sendable {
    let key: String?
    let url: URL?
}

@MainActor
@Observable
final class BandcampListeningLog {
    struct Snapshot: Codable, Sendable {
        var version = 1
        var entries: [String: Date] = [:]
    }

    static let shared = BandcampListeningLog()

    static let heardThreshold: TimeInterval = 30
    static let maxProgressStep: Double = 1.5
    static let capacity = 20000

    static var defaultFileURL: URL {
        JSONFileStore<Snapshot>.kasetSupportDirectory
            .appendingPathComponent("Bandcamp", isDirectory: true)
            .appendingPathComponent("listening-log.json")
    }

    private(set) var entries: [String: Date] = [:]

    @ObservationIgnored private let writer: DebouncedJSONWriter<Snapshot>?
    @ObservationIgnored private var aliases: [String: String] = [:]
    @ObservationIgnored private var isObserving = false
    @ObservationIgnored private var currentTrackID: String?
    @ObservationIgnored private var markedCurrentTrack = false
    @ObservationIgnored private var lastProgress: Double?
    @ObservationIgnored private var playedSeconds: Double = 0

    init(fileURL: URL? = BandcampListeningLog.defaultFileURL, debounce: Duration = .seconds(1)) {
        if let fileURL {
            let store = JSONFileStore<Snapshot>(url: fileURL)
            self.writer = DebouncedJSONWriter(store: store, delay: debounce)
            self.entries = store.load()?.entries ?? [:]
        } else {
            self.writer = nil
        }
    }

    static func urlAlias(_ url: URL) -> String {
        let host = url.host()?.lowercased() ?? ""
        let path = url.path().trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        return "u:\(host)/\(path)"
    }

    func register(_ refs: [BandcampReleaseRef]) {
        for ref in refs {
            guard let key = ref.key, let url = ref.url else { continue }
            self.aliases[Self.urlAlias(url)] = key
        }
    }

    func heardDate(key: String?, url: URL?) -> Date? {
        if let key, let date = self.entries[key] {
            return date
        }
        guard let url else { return nil }
        let alias = Self.urlAlias(url)
        if let date = self.entries[alias] {
            return date
        }
        return self.aliases[alias].flatMap { self.entries[$0] }
    }

    func isHeard(key: String?, url: URL?) -> Bool {
        self.heardDate(key: key, url: url) != nil
    }

    @discardableResult
    func setHeard(_ heard: Bool, refs: [BandcampReleaseRef], at date: Date = .now) -> [BandcampReleaseRef] {
        var changed: [BandcampReleaseRef] = []
        var updated = self.entries
        for ref in refs {
            let ids = self.identifiers(for: ref)
            guard !ids.isEmpty else { continue }
            let wasHeard = self.isHeard(key: ref.key, url: ref.url)
            if heard {
                guard !wasHeard else { continue }
                for id in ids {
                    updated[id] = date
                }
            } else {
                guard wasHeard else { continue }
                for id in ids {
                    updated.removeValue(forKey: id)
                }
            }
            changed.append(ref)
        }
        guard !changed.isEmpty else { return [] }
        self.entries = Self.capped(updated)
        self.writer?.schedule(Snapshot(entries: self.entries))
        return changed
    }

    func setHeard(_ heard: Bool, key: String?, url: URL?, at date: Date = .now) {
        self.setHeard(heard, refs: [BandcampReleaseRef(key: key, url: url)], at: date)
    }

    func startAutoHeard(player: BandcampPlayerService = .shared) {
        guard !self.isObserving else { return }
        self.isObserving = true
        self.observe(player)
    }

    func noteProgress(
        trackID: String?,
        albumURL: URL?,
        progress: Double,
        duration: Double,
        isPlaying: Bool = true,
        at date: Date = .now
    ) {
        if trackID != self.currentTrackID {
            self.currentTrackID = trackID
            self.markedCurrentTrack = false
            self.lastProgress = nil
            self.playedSeconds = 0
        }
        let previous = self.lastProgress
        self.lastProgress = progress
        guard !self.markedCurrentTrack, trackID != nil, let albumURL else { return }
        if isPlaying, let previous {
            let step = progress - previous
            if step > 0, step <= Self.maxProgressStep {
                self.playedSeconds += step
            }
        }
        let threshold = duration > 1 ? min(Self.heardThreshold, duration - 1) : Self.heardThreshold
        guard self.playedSeconds >= threshold else { return }
        self.markedCurrentTrack = true
        let alias = Self.urlAlias(albumURL)
        self.setHeard(true, key: self.aliases[alias], url: albumURL, at: date)
    }

    func flush() {
        self.writer?.flush()
    }

    private func observe(_ player: BandcampPlayerService) {
        let state = withObservationTracking {
            (player.currentTrack, player.progress, player.duration, player.isPlaying)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observe(player)
            }
        }
        self.noteProgress(
            trackID: state.0?.id,
            albumURL: state.0?.albumURL,
            progress: state.1,
            duration: state.2,
            isPlaying: state.3
        )
    }

    private func identifiers(for ref: BandcampReleaseRef) -> [String] {
        var ids: [String] = []
        if let key = ref.key {
            ids.append(key)
        }
        if let url = ref.url {
            let alias = Self.urlAlias(url)
            ids.append(alias)
            if ref.key == nil, let key = self.aliases[alias] {
                ids.append(key)
            }
        }
        return ids
    }

    private static func capped(_ entries: [String: Date]) -> [String: Date] {
        guard entries.count > Self.capacity else { return entries }
        let kept = entries.sorted { $0.value > $1.value }.prefix(Self.capacity)
        return Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }
}

extension BandcampListeningLog.Snapshot {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        self.entries = try container.decodeIfPresent([String: Date].self, forKey: .entries) ?? [:]
    }
}
