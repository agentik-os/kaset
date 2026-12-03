import Foundation

enum SceneSettings {
    static let homePlacesKey = "scenes.homePlaces"
    static let scopeKey = "scenes.scope"
    static let radiusKey = "scenes.radiusKm"
    static let horizonKey = "scenes.horizonDays"
    static let raEnabledKey = "scenes.raEnabled"
    static let raAcceptedAtKey = "scenes.raAcceptedAt"
    static let musicBrainzEnabledKey = "scenes.musicBrainzEnabled"
    static let bandcampShowsEnabledKey = "scenes.bandcampShowsEnabled"
    static let discogsEnabledKey = "scenes.discogsEnabled"
    static let seedSourcesKey = "scenes.seedSources"
    static let hideOmnipresentKey = "scenes.hideOmnipresent"
    static let thinNoticeDismissedKey = "scenes.thinNoticeDismissed"

    static let defaultRadiusKm = 50.0
    static let defaultHorizonDays = 60
    static let horizonChoices = [14, 30, 60, 90, 180]
    static let radiusChoices = [10.0, 25.0, 50.0, 100.0, 250.0]

    static var defaults: UserDefaults {
        .standard
    }

    static var homePlaces: [SceneHomePlace] {
        get {
            guard let data = self.defaults.data(forKey: self.homePlacesKey),
                  let places = try? JSONDecoder().decode([SceneHomePlace].self, from: data)
            else { return [] }
            return places
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                self.defaults.set(data, forKey: self.homePlacesKey)
            }
        }
    }

    static var scope: SceneScope {
        get { self.defaults.string(forKey: self.scopeKey).flatMap(SceneScope.init(rawValue:)) ?? .myCities }
        set { self.defaults.set(newValue.rawValue, forKey: self.scopeKey) }
    }

    static var radiusKm: Double {
        let value = self.defaults.double(forKey: self.radiusKey)
        return value > 0 ? value : self.defaultRadiusKm
    }

    static var horizonDays: Int {
        let value = self.defaults.integer(forKey: self.horizonKey)
        return value > 0 ? value : self.defaultHorizonDays
    }

    static var isRAEnabled: Bool {
        self.defaults.bool(forKey: self.raEnabledKey) && self.defaults.object(forKey: self.raAcceptedAtKey) != nil
    }

    static func enableRA(at date: Date = .now) {
        self.defaults.set(date.timeIntervalSince1970, forKey: self.raAcceptedAtKey)
        self.defaults.set(true, forKey: self.raEnabledKey)
    }

    static func disableRA() {
        self.defaults.set(false, forKey: self.raEnabledKey)
    }

    static var isMusicBrainzEnabled: Bool {
        self.bool(self.musicBrainzEnabledKey, default: true)
    }

    static var isBandcampShowsEnabled: Bool {
        self.bool(self.bandcampShowsEnabledKey, default: true)
    }

    static var isDiscogsEnabled: Bool {
        self.bool(self.discogsEnabledKey, default: true)
    }

    static var hideOmnipresent: Bool {
        self.bool(self.hideOmnipresentKey, default: true)
    }

    static var seedSources: Set<SceneSeedOrigin> {
        get {
            guard let raw = self.defaults.array(forKey: self.seedSourcesKey) as? [String] else {
                return Set(SceneSeedOrigin.allCases)
            }
            return Set(raw.compactMap(SceneSeedOrigin.init(rawValue:)))
        }
        set {
            self.defaults.set(newValue.map(\.rawValue).sorted(), forKey: self.seedSourcesKey)
        }
    }

    static var enabledSources: Set<SceneSource> {
        var sources: Set<SceneSource> = []
        if self.isMusicBrainzEnabled {
            sources.insert(.musicBrainz)
        }
        if self.isBandcampShowsEnabled {
            sources.insert(.bandcamp)
        }
        if self.isDiscogsEnabled {
            sources.insert(.discogs)
        }
        if self.isRAEnabled {
            sources.insert(.residentAdvisor)
        }
        return sources
    }

    private static func bool(_ key: String, default value: Bool) -> Bool {
        self.defaults.object(forKey: key) == nil ? value : self.defaults.bool(forKey: key)
    }
}
