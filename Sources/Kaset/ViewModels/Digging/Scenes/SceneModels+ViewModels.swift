import Foundation
import Observation

@MainActor
@Observable
final class SceneLoader<Value: Sendable> {
    private(set) var value: Value?
    private(set) var isLoading = false
    private(set) var loadedKey: String?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var taskKey: String?
    @ObservationIgnored private var previewKey: String?

    func preview(_ value: Value, key: String) {
        guard self.loadedKey != key || self.value == nil else { return }
        self.value = value
        self.previewKey = key
    }

    func replace(_ value: Value, key: String) {
        guard self.loadedKey == key else { return }
        self.value = value
    }

    func load(key: String, force: Bool = false, _ work: @escaping @Sendable () async -> Value) async {
        if !force, self.loadedKey == key, self.value != nil {
            return
        }
        if !force, self.taskKey == key, let task {
            await task.value
            return
        }
        self.task?.cancel()
        if self.loadedKey != key, self.previewKey != key {
            self.value = nil
        }
        self.isLoading = true
        self.taskKey = key
        let task = Task { [weak self] in
            let result = await work()
            guard !Task.isCancelled, let self, self.taskKey == key else { return }
            self.value = result
            self.loadedKey = key
            self.previewKey = nil
            self.isLoading = false
            self.task = nil
            self.taskKey = nil
        }
        self.task = task
        await task.value
    }
}

@MainActor
@Observable
final class NextNightsModel {
    static let shared = NextNightsModel()

    private(set) var result: SceneNextNightsResult?
    private(set) var isLoading = false
    private(set) var updatedAt: Date?
    private(set) var seedCount = 0

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let repository: SceneRepository

    init(repository: SceneRepository = .shared) {
        self.repository = repository
    }

    func load(force: Bool = false, youtubeClient: (any YouTubeClientProtocol)? = nil) async {
        if !force, self.result != nil, let updatedAt, Date().timeIntervalSince(updatedAt) < SceneTTL.cityListings {
            return
        }
        if !force, let task {
            await task.value
            return
        }
        self.task?.cancel()
        self.isLoading = true
        let repository = self.repository
        let task = Task { [weak self] in
            let seeds = await Self.seeds(force: force, repository: repository, youtubeClient: youtubeClient)
            let places = SceneSettings.homePlaces
            let scope = SceneSettings.scope
            if self?.result == nil {
                let cached = await repository.nextNights(seeds: seeds, places: places, scope: scope, force: false, refresh: false)
                guard !Task.isCancelled, let self else { return }
                if self.result == nil, !(cached.plan.nights.isEmpty && cached.plan.festivals.isEmpty) {
                    self.result = cached
                    self.seedCount = seeds.count
                }
            }
            let result = await repository.nextNights(seeds: seeds, places: places, scope: scope, force: force)
            guard !Task.isCancelled, let self else { return }
            self.result = result
            self.seedCount = seeds.count
            self.updatedAt = Date()
            self.isLoading = false
            self.task = nil
        }
        self.task = task
        await task.value
    }

    func replan() async {
        guard let result, !self.isLoading else { return }
        let refreshed = await self.repository.nextNights(
            seeds: result.seeds,
            places: SceneSettings.homePlaces,
            scope: SceneSettings.scope,
            force: false
        )
        self.result = refreshed
    }

    func confirm(_ match: ScenePossibleMatch) async {
        await self.repository.confirm(match.candidate, for: match.seed.artist.key)
        await self.load(force: true)
    }

    func reject(_ match: ScenePossibleMatch) async {
        await self.repository.reject(match.candidate, for: match.seed.artist.key)
        self.result?.possible.removeAll { $0.id == match.id }
    }

    private static func seeds(force: Bool, repository: SceneRepository, youtubeClient: (any YouTubeClientProtocol)?) async -> [SceneSeed] {
        let cached = await repository.store.seeds()
        if !force, !cached.seeds.isEmpty, await repository.store.isFresh(cached.updatedAt, ttl: SceneTTL.seeds) {
            return cached.seeds
        }
        let seeds = await SceneSeedCollector.collect(
            enabled: SceneSettings.seedSources,
            musicClient: DiggerToolbox.shared.client,
            youtubeClient: youtubeClient
        )
        if seeds.isEmpty, !cached.seeds.isEmpty {
            return cached.seeds
        }
        await repository.store.setSeeds(seeds)
        return seeds
    }
}

@MainActor
@Observable
final class ScenesHomeModel {
    private(set) var seeds: [SceneSeed] = []
    private(set) var recentArtists: [SceneArtistRef] = []
    private(set) var recentLabels: [SceneLabelRef] = []
    private(set) var results = SceneSearchResults()
    private(set) var isSearching = false
    private(set) var searchedQuery = ""

    @ObservationIgnored private let repository: SceneRepository
    @ObservationIgnored private var searchGeneration = 0

    init(repository: SceneRepository = .shared) {
        self.repository = repository
    }

    func load() async {
        let stored = await self.repository.store.seeds()
        self.seeds = stored.seeds
        let recent = await self.repository.store.recent()
        self.recentArtists = recent.artists
        self.recentLabels = recent.labels
    }

    func search(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != self.searchedQuery || (self.isSearching && trimmed.count < 2) else { return }
        self.searchGeneration += 1
        let generation = self.searchGeneration
        guard trimmed.count >= 2 else {
            self.results = SceneSearchResults()
            self.searchedQuery = trimmed
            self.isSearching = false
            return
        }
        self.isSearching = true
        let results = await self.repository.search(trimmed)
        guard generation == self.searchGeneration else { return }
        defer { self.isSearching = false }
        guard !Task.isCancelled else { return }
        self.results = results
        self.searchedQuery = trimmed
    }
}

enum SceneCandidateRoute {
    static func ref(for candidate: SceneArtistCandidate) -> SceneArtistRef {
        switch candidate.source {
        case .musicBrainz: SceneArtistRef(name: candidate.name, mbid: candidate.externalID)
        case .residentAdvisor: SceneArtistRef(name: candidate.name, raSlug: candidate.externalID)
        case .discogs: SceneArtistRef(name: candidate.name, discogsID: Int(candidate.externalID))
        case .bandcamp: SceneArtistRef(name: candidate.name, bandcampURL: candidate.url)
        }
    }
}
