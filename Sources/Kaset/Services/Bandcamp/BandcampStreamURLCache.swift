import Foundation
import Synchronization

final class BandcampStreamURLCache: Sendable {
    struct Entry: Equatable, Sendable {
        let url: URL
        let expiresAt: Date
    }

    static let shared = BandcampStreamURLCache()
    static let fallbackLifetime: TimeInterval = 60 * 60
    static let refreshMargin: TimeInterval = 10 * 60
    static let capacity = 2000
    private static let earliestPlausibleExpiry: TimeInterval = 1_000_000_000

    private let entries = Mutex<[String: Entry]>([:])
    private let now: @Sendable () -> Date

    init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    static func expiry(of url: URL, fetchedAt: Date) -> Date {
        guard let host = url.host()?.lowercased(), host == "bcbits.com" || host.hasSuffix(".bcbits.com"),
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
              .queryItems?.first(where: { $0.name == "ts" })?.value,
              let seconds = TimeInterval(value), seconds >= earliestPlausibleExpiry
        else {
            return fetchedAt.addingTimeInterval(self.fallbackLifetime)
        }
        return Date(timeIntervalSince1970: seconds)
    }

    func entry(for trackID: String) -> Entry? {
        self.entries.withLock { $0[trackID] }
    }

    func remember(_ tracks: [BandcampTrack], fetchedAt: Date? = nil) {
        let date = fetchedAt ?? self.now()
        self.entries.withLock { entries in
            for track in tracks {
                guard let url = track.streamURL else { continue }
                let candidate = Entry(url: url, expiresAt: Self.expiry(of: url, fetchedAt: date))
                if let existing = entries[track.id], existing.url == url || existing.expiresAt >= candidate.expiresAt {
                    continue
                }
                entries[track.id] = candidate
            }
            guard entries.count > Self.capacity else { return }
            let overflow = entries.count - Self.capacity
            for key in entries.sorted(by: { $0.value.expiresAt < $1.value.expiresAt }).prefix(overflow).map(\.key) {
                entries.removeValue(forKey: key)
            }
        }
    }

    func usableURL(for track: BandcampTrack) -> URL? {
        self.remember([track])
        let now = self.now()
        guard let entry = self.entry(for: track.id), entry.expiresAt.timeIntervalSince(now) > Self.refreshMargin else {
            return nil
        }
        return entry.url
    }

    func unexpiredURL(for track: BandcampTrack) -> URL? {
        self.remember([track])
        guard let entry = self.entry(for: track.id), entry.expiresAt > self.now() else { return nil }
        return entry.url
    }

    func invalidate(_ trackID: String) {
        self.entries.withLock { entries in
            guard let entry = entries[trackID] else { return }
            entries[trackID] = Entry(url: entry.url, expiresAt: .distantPast)
        }
    }
}
