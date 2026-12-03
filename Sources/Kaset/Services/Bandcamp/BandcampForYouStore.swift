import Foundation

struct BandcampForYouStore: @unchecked Sendable {
    static let maxHiddenEntries = 1000

    private static let optionsKey = "com.kaset.bandcamp.forYou.options"
    private static let hiddenKey = "com.kaset.bandcamp.forYou.hidden"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var options: BandcampForYouOptions {
        guard let data = self.defaults.data(forKey: Self.optionsKey),
              let options = try? JSONDecoder().decode(BandcampForYouOptions.self, from: data)
        else { return BandcampForYouOptions() }
        return options
    }

    func save(_ options: BandcampForYouOptions) {
        guard let data = try? JSONEncoder().encode(options) else { return }
        self.defaults.set(data, forKey: Self.optionsKey)
    }

    var hiddenEntries: [BandcampForYouHiddenEntry] {
        (self.defaults.stringArray(forKey: Self.hiddenKey) ?? []).compactMap(BandcampForYouHiddenEntry.init(storageKey:))
    }

    var hiddenReleaseKeys: Set<String> {
        Set(self.hiddenEntries.filter { $0.scope == .release }.map(\.value))
    }

    var hiddenArtistIDs: Set<String> {
        Set(self.hiddenEntries.filter { $0.scope == .artist }.map(\.value))
    }

    func hide(_ entry: BandcampForYouHiddenEntry) {
        var stored = (self.defaults.stringArray(forKey: Self.hiddenKey) ?? []).filter { $0 != entry.storageKey }
        stored.append(entry.storageKey)
        if stored.count > Self.maxHiddenEntries {
            stored.removeFirst(stored.count - Self.maxHiddenEntries)
        }
        self.defaults.set(stored, forKey: Self.hiddenKey)
    }

    func unhide(_ entry: BandcampForYouHiddenEntry) {
        let stored = (self.defaults.stringArray(forKey: Self.hiddenKey) ?? []).filter { $0 != entry.storageKey }
        self.defaults.set(stored, forKey: Self.hiddenKey)
    }

    func clearHidden() {
        self.defaults.removeObject(forKey: Self.hiddenKey)
    }
}
