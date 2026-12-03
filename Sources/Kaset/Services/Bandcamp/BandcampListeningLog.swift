import Foundation

struct BandcampListeningLog: @unchecked Sendable {
    static let maxEntries = 2000
    static let heardAfter: TimeInterval = 30

    private static let key = "com.kaset.bandcamp.heard"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var entries: [String] {
        self.defaults.stringArray(forKey: Self.key) ?? []
    }

    var keys: Set<String> {
        Set(self.entries)
    }

    func contains(_ url: URL) -> Bool {
        self.entries.contains(Self.key(for: url))
    }

    func markHeard(_ url: URL) {
        let key = Self.key(for: url)
        guard !key.isEmpty else { return }
        var updated = self.entries.filter { $0 != key }
        updated.append(key)
        if updated.count > Self.maxEntries {
            updated.removeFirst(updated.count - Self.maxEntries)
        }
        self.defaults.set(updated, forKey: Self.key)
    }

    func clear() {
        self.defaults.removeObject(forKey: Self.key)
    }

    static func key(for url: URL) -> String {
        let host = url.host()?.lowercased() ?? ""
        let path = url.path().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return path.isEmpty ? host : "\(host)/\(path)"
    }
}
