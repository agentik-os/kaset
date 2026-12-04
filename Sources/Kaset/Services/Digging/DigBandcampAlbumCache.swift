import Foundation
import Observation

@MainActor
@Observable
final class DigBandcampAlbumCache {
    enum CacheError: LocalizedError {
        case coolingDown

        var errorDescription: String? {
            String(localized: "Bandcamp asked Kaset to slow down. Try again in a minute.")
        }
    }

    static let shared = DigBandcampAlbumCache(fetch: DigBandcampAlbumCache.fetchFromBandcamp)

    private static func fetchFromBandcamp(_ url: URL) async throws -> BandcampAlbum {
        try await BandcampClient.shared.album(at: url)
    }

    static let timeToLive: TimeInterval = 15 * 60
    static let backoff: TimeInterval = 60
    static let capacity = 64

    private struct Entry {
        let album: BandcampAlbum
        let fetchedAt: Date
    }

    private var entries: [URL: Entry] = [:]
    @ObservationIgnored private var inFlight: [URL: Task<BandcampAlbum, any Error>] = [:]
    @ObservationIgnored private var coolingDownUntil: Date?
    @ObservationIgnored private let fetch: @MainActor (URL) async throws -> BandcampAlbum

    init(fetch: @escaping @MainActor (URL) async throws -> BandcampAlbum) {
        self.fetch = fetch
    }

    static func key(for url: URL) -> URL {
        BandcampClient.stripTracking(url)
    }

    func cachedAlbum(for rawURL: URL) -> BandcampAlbum? {
        let url = Self.key(for: rawURL)
        guard let entry = self.entries[url], Date().timeIntervalSince(entry.fetchedAt) < Self.timeToLive else { return nil }
        return entry.album
    }

    func remember(_ album: BandcampAlbum) {
        self.store(album, for: Self.key(for: album.url))
    }

    func album(at rawURL: URL, bypassingCooldown: Bool = false) async throws -> BandcampAlbum {
        let url = Self.key(for: rawURL)
        if let cached = self.cachedAlbum(for: url) {
            return cached
        }
        if let task = self.inFlight[url] {
            return try await task.value
        }
        if !bypassingCooldown, let until = self.coolingDownUntil, Date() < until {
            throw CacheError.coolingDown
        }
        let fetch = self.fetch
        let task = Task { @MainActor in try await fetch(url) }
        self.inFlight[url] = task
        defer { self.inFlight[url] = nil }
        do {
            let album = try await task.value
            self.store(album, for: url)
            return album
        } catch let BandcampError.badResponse(code) where BandcampRequestLimiter.isThrottleStatus(code) {
            self.coolingDownUntil = Date().addingTimeInterval(Self.backoff)
            throw BandcampError.badResponse(code)
        }
    }

    private func store(_ album: BandcampAlbum, for url: URL) {
        let date = Date()
        self.entries = self.entries.filter { date.timeIntervalSince($0.value.fetchedAt) < Self.timeToLive }
        self.entries[url] = Entry(album: album, fetchedAt: date)
        while self.entries.count > Self.capacity, let oldest = self.entries.min(by: { $0.value.fetchedAt < $1.value.fetchedAt })?.key {
            self.entries.removeValue(forKey: oldest)
        }
    }
}
