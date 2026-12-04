import Foundation
import Observation

actor BandcampForYouCooldown {
    static let shared = BandcampForYouCooldown()
    static let initialDelay: TimeInterval = 30
    static let maxDelay: TimeInterval = 480

    private let clock: @Sendable () -> Date
    private(set) var until: Date?
    private(set) var delay: TimeInterval = BandcampForYouCooldown.initialDelay

    init(clock: @escaping @Sendable () -> Date = { Date() }) {
        self.clock = clock
    }

    var isActive: Bool {
        self.until.map { self.clock() < $0 } ?? false
    }

    func noteLimited() {
        guard !self.isActive else { return }
        self.until = self.clock().addingTimeInterval(self.delay)
        self.delay = min(self.delay * 2, Self.maxDelay)
    }

    func noteSuccess() {
        guard let until, self.clock() >= until.addingTimeInterval(self.delay) else { return }
        self.until = nil
        self.delay = Self.initialDelay
    }
}

actor BandcampForYouBudget {
    let cap: Int
    let cooldown: BandcampForYouCooldown
    private(set) var used = 0
    private(set) var refused = 0
    private(set) var isRateLimited = false

    init(cap: Int = BandcampForYouEngine.requestCap, cooldown: BandcampForYouCooldown = .shared) {
        self.cap = cap
        self.cooldown = cooldown
    }

    var isExhausted: Bool {
        self.used >= self.cap
    }

    var wasExhausted: Bool {
        self.refused > 0
    }

    func reserve() async -> Bool {
        guard !self.isRateLimited else { return false }
        if await self.cooldown.isActive {
            self.isRateLimited = true
            return false
        }
        guard self.used < self.cap else {
            self.refused += 1
            return false
        }
        self.used += 1
        return true
    }

    func record(_ error: Error) async {
        if case let BandcampError.badResponse(code) = error, code == 429 || code == 503 {
            self.isRateLimited = true
            await self.cooldown.noteLimited()
        }
    }

    func recordSuccess() async {
        await self.cooldown.noteSuccess()
    }
}

struct BandcampForYouHiddenToast: Equatable, Sendable {
    let entry: BandcampForYouHiddenEntry
    let title: String
}

@MainActor
@Observable
final class BandcampForYouModel {
    static let shared = BandcampForYouModel()
    static let freshFor: TimeInterval = 6 * 3600

    enum Phase: Equatable {
        case idle
        case loading(done: Int, total: Int)
        case ready
        case failed(String)
    }

    var options: BandcampForYouOptions {
        didSet {
            guard self.options != oldValue else { return }
            self.store.save(self.options)
            self.optionsChanged(from: oldValue)
        }
    }

    private(set) var phase: Phase = .idle
    private(set) var hero: [BandcampForYouPick] = []
    var heroIndex = 0
    private(set) var sections: [BandcampForYouSection] = []
    private(set) var chips: [BandcampForYouTag] = []
    private(set) var activeChip: BandcampForYouTag?
    private(set) var seeds: [BandcampForYouSeed] = []
    private(set) var trail: [BandcampForYouRecordSeed] = []
    private(set) var updatedAt: Date?
    private(set) var notice: String?
    private(set) var lastHidden: BandcampForYouHiddenToast?
    private(set) var newPicksReady = false
    private(set) var sellers: [BandcampSimilarSeller] = []
    private(set) var pickerItems: [BandcampForYouSeedSource: [BandcampItem]] = [:]
    private(set) var isShuffling = false
    private(set) var readyGeneration = 0
    var isVisible = false

    var currentHero: BandcampForYouPick? {
        self.hero.indices.contains(self.heroIndex) ? self.hero[self.heroIndex] : self.hero.first
    }

    var hasContent: Bool {
        !self.hero.isEmpty || self.sections.contains { !$0.picks.isEmpty }
    }

    var isLoading: Bool {
        if case .loading = self.phase {
            return true
        }
        return false
    }

    @ObservationIgnored private var pool: [BandcampForYouPick] = []
    @ObservationIgnored private var lazy = BandcampForYouLazyPools()
    @ObservationIgnored private var seedTags: [[BandcampForYouTag]] = []
    @ObservationIgnored private var rawRecommendations: [BandcampRecommendation] = []
    @ObservationIgnored private var fanID: Int64?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var enrichTask: Task<Void, Never>?
    @ObservationIgnored private var lazyTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var budget: BandcampForYouBudget
    @ObservationIgnored private var collectionTask: Task<Void, Never>?
    @ObservationIgnored private var lockedHeroIDs: [String]?
    @ObservationIgnored private var previousHeroID: String?
    @ObservationIgnored private var pendingSnapshot: BandcampForYouSnapshot?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var pickerLoaded: Set<BandcampForYouSeedSource> = []

    @ObservationIgnored private let client: BandcampClient
    @ObservationIgnored private let cache: BandcampForYouCache
    @ObservationIgnored private let store: BandcampForYouStore
    @ObservationIgnored private let listeningLog: BandcampListeningLog
    @ObservationIgnored private let snapshots: BandcampForYouSnapshotStore
    @ObservationIgnored private let account: BandcampAccount
    @ObservationIgnored private let cooldown: BandcampForYouCooldown

    init(
        client: BandcampClient = .shared,
        cache: BandcampForYouCache = .shared,
        store: BandcampForYouStore = BandcampForYouStore(),
        listeningLog: BandcampListeningLog? = nil,
        snapshots: BandcampForYouSnapshotStore = BandcampForYouSnapshotStore(),
        account: BandcampAccount? = nil,
        cooldown: BandcampForYouCooldown = .shared
    ) {
        self.client = client
        self.cache = cache
        self.store = store
        self.listeningLog = listeningLog ?? .shared
        self.snapshots = snapshots
        self.account = account ?? .shared
        self.cooldown = cooldown
        self.budget = BandcampForYouBudget(cooldown: cooldown)
        self.options = store.options
    }

    func appear(fan: BandcampFan) {
        if self.fanID != fan.id {
            self.clearState()
            self.fanID = fan.id
        }
        if self.isLoading || self.loadTask != nil {
            return
        }
        if self.phase == .ready, let updatedAt, Date().timeIntervalSince(updatedAt) < Self.freshFor {
            return
        }
        if self.pool.isEmpty,
           let snapshot = self.snapshots.load(fanID: fan.id),
           snapshot.optionsKey == self.options.seedKey
        {
            self.apply(snapshot)
            if Date().timeIntervalSince(snapshot.createdAt) < Self.freshFor {
                return
            }
            self.startLoad(background: true)
            return
        }
        self.startLoad(background: false)
    }

    func refresh() {
        self.lockedHeroIDs = nil
        self.startLoad(background: false)
    }

    func shuffle() async {
        guard self.fanID != nil else { return }
        self.previousHeroID = self.currentHero?.id
        self.lockedHeroIDs = nil
        self.isShuffling = true
        var seed = UInt64.random(in: 1 ... UInt64.max)
        if seed == self.options.shuffleSeed {
            seed &+= 1
        }
        self.options.shuffleSeed = seed
        await self.loadTask?.value
        self.isShuffling = false
    }

    func showNewPicks() {
        guard let pendingSnapshot else { return }
        self.apply(pendingSnapshot)
        self.pendingSnapshot = nil
        self.newPicksReady = false
    }

    func reset() {
        self.clearState()
        self.fanID = nil
        self.trail = []
        self.snapshots.removeAll()
        let cache = self.cache
        Task {
            await cache.removeAll()
        }
    }

    func libraryChanged() {
        let cache = self.cache
        Task {
            await cache.invalidateLibraries()
        }
        self.recompose()
    }

    func selectHero(_ index: Int) {
        guard self.hero.indices.contains(index) else { return }
        self.heroIndex = index
    }

    func moveHero(by offset: Int) {
        guard !self.hero.isEmpty else { return }
        self.heroIndex = (self.heroIndex + offset + self.hero.count) % self.hero.count
    }

    func dig(from pick: BandcampForYouPick) {
        let record = BandcampForYouRecordSeed(item: pick.item)
        self.trail.append(record)
        var updated = self.options
        updated.record = record
        updated.mode = .deepen
        self.options = updated
    }

    func dig(fromRecord record: BandcampForYouRecordSeed) {
        self.trail = [record]
        var updated = self.options
        updated.record = record
        self.options = updated
    }

    func back() {
        guard !self.trail.isEmpty else { return }
        self.trail.removeLast()
        self.options.record = self.trail.last
    }

    func clearRecord() {
        self.trail = []
        self.options.record = nil
    }

    func hide(_ pick: BandcampForYouPick, scope: BandcampForYouHideScope) {
        let value = scope == .release ? pick.id : (pick.artistID ?? pick.id)
        let entry = BandcampForYouHiddenEntry(scope: scope, value: value)
        self.store.hide(entry)
        let title = scope == .release ? pick.item.title : pick.sellerTitle
        self.lastHidden = BandcampForYouHiddenToast(entry: entry, title: title)
        self.recompose()
        self.toastTask?.cancel()
        self.toastTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self.lastHidden = nil
        }
    }

    func undoHide() {
        guard let lastHidden else { return }
        self.store.unhide(lastHidden.entry)
        self.lastHidden = nil
        self.toastTask?.cancel()
        self.recompose()
    }

    func dismissToast() {
        self.lastHidden = nil
        self.toastTask?.cancel()
    }

    func resetOptions() {
        var defaults = BandcampForYouOptions()
        defaults.shuffleSeed = self.options.shuffleSeed
        self.trail = []
        self.options = defaults
    }

    func toggleSource(_ source: BandcampForYouSeedSource) {
        var updated = self.options
        if updated.record != nil {
            updated.record = nil
            if !updated.sources.contains(source) {
                updated.sources.append(source)
            }
        } else if let index = updated.sources.firstIndex(of: source) {
            guard updated.sources.count > 1 else { return }
            updated.sources.remove(at: index)
        } else {
            updated.sources.append(source)
        }
        self.trail = []
        self.options = updated
    }

    func selectChip(_ tag: BandcampForYouTag) {
        guard self.activeChip != tag else { return }
        self.activeChip = tag
        self.lazy.newForYou = nil
        self.lazyTasks[BandcampForYouLazyPools.newForYouID]?.cancel()
        self.lazyTasks[BandcampForYouLazyPools.newForYouID] = nil
        self.loadSection(BandcampForYouLazyPools.newForYouID)
    }

    func isPlayingPreview(of pick: BandcampForYouPick) -> Bool {
        let player = BandcampPlayerService.shared
        guard player.isPlaying, let current = player.currentTrack else { return false }
        if let preview = pick.preview, preview.id == current.id {
            return true
        }
        return current.albumURL.map { url in pick.urlKeys.contains(BandcampForYouKey.url(url)) } ?? false
    }

    func togglePreview(_ pick: BandcampForYouPick, in picks: [BandcampForYouPick]? = nil) {
        let player = BandcampPlayerService.shared
        if self.isPlayingPreview(of: pick) {
            player.pause()
            return
        }
        self.playPreviews(picks ?? [pick], startingAt: pick)
    }

    func playPreviews(_ picks: [BandcampForYouPick], startingAt start: BandcampForYouPick? = nil) {
        let now = Date()
        let playable = picks.compactMap { pick in pick.playablePreview(now: now).map { (pick.id, $0) } }
        guard !playable.isEmpty else { return }
        let index = start.flatMap { start in playable.firstIndex { $0.0 == start.id } } ?? 0
        HapticService.playback()
        BandcampPlayerService.shared.play(playable.map(\.1), startingAt: index)
    }

    func playRelease(_ pick: BandcampForYouPick) async {
        let url = pick.item.url
        var album = await self.cache.album(url) ?? DigBandcampAlbumCache.shared.cachedAlbum(for: url)
        if album == nil {
            let client = self.client
            album = try? await BandcampRequestLimiter.$isInteractive.withValue(true) {
                try await client.album(at: url, interactive: true)
            }
            if let album {
                await self.cache.store(album: album, for: url)
            }
        }
        guard let album else { return }
        HapticService.playback()
        BandcampPlayerService.shared.play(album.tracks)
    }

    func loadPickerItems(_ source: BandcampForYouSeedSource) async {
        guard let fanID, source != .followed, !self.pickerLoaded.contains(source) else { return }
        let key = "picker-\(source.rawValue)-\(fanID)"
        if let cached = await self.cache.library(key) {
            self.pickerItems[source] = cached
            self.pickerLoaded.insert(source)
            return
        }
        guard let page = try? await self.client.library(source.libraryKind, fanID: fanID, count: 200) else { return }
        let items = page.items.filter(\.kind.isRelease)
        await self.cache.store(library: items, for: key)
        self.pickerItems[source] = items
        self.pickerLoaded.insert(source)
    }

    func ensureLazySection(_ section: BandcampForYouSection) {
        guard section.state == .idle else { return }
        switch section.kind {
        case .deeper: self.loadSection(BandcampForYouLazyPools.deeperID)
        case .backInTime: self.loadSection(BandcampForYouLazyPools.backInTimeID)
        case .detour: self.loadSection(BandcampForYouLazyPools.detourID)
        case .newForYou: self.loadSection(BandcampForYouLazyPools.newForYouID)
        case .because, .morePicks: break
        }
    }

    private func optionsChanged(from old: BandcampForYouOptions) {
        guard self.fanID != nil else { return }
        if old.seedKey != self.options.seedKey {
            self.lockedHeroIDs = nil
            self.startLoad(background: false)
            return
        }
        if old.shuffleSeed != self.options.shuffleSeed {
            if self.options.range != .latest || self.options.effectiveSources.contains(.followed) {
                self.startLoad(background: false)
            } else {
                self.resetLazy(BandcampForYouLazyPools.detourID)
                self.restartBudget()
                self.readyGeneration += 1
                self.recompose()
            }
            return
        }
        if old.vinylOnly != self.options.vinylOnly || old.freshness != self.options.freshness {
            if old.vinylOnly != self.options.vinylOnly {
                self.resetLazy(BandcampForYouLazyPools.detourID)
                self.resetLazy(BandcampForYouLazyPools.newForYouID)
                self.readyGeneration += 1
            }
            self.recompose()
            self.enrichMoreIfNeeded()
        }
        if old.mode != self.options.mode {
            self.lockedHeroIDs = nil
            self.heroIndex = 0
        }
        self.recompose()
        self.ensureCollectionHosts()
        self.loadModePool()
    }

    private func resetLazy(_ id: String) {
        self.lazyTasks[id]?.cancel()
        self.lazyTasks[id] = nil
        self.lazy.loading.remove(id)
        switch id {
        case BandcampForYouLazyPools.deeperID: self.lazy.deeper = nil
        case BandcampForYouLazyPools.backInTimeID: self.lazy.backInTime = nil
        case BandcampForYouLazyPools.detourID: self.lazy.detour = nil
        case BandcampForYouLazyPools.newForYouID: self.lazy.newForYou = nil
        default: break
        }
    }

    private func restartBudget() {
        self.budget = BandcampForYouBudget(
            cap: BandcampForYouEngine.requestPlan(options: self.options).base,
            cooldown: self.cooldown
        )
        self.notice = nil
    }

    private func markReady() {
        self.phase = .ready
        self.readyGeneration += 1
    }

    private func ensureCollectionHosts() {
        guard self.options.newNamesOnly, self.fanID != nil, self.pickerItems[.purchases] == nil, self.collectionTask == nil else {
            return
        }
        let generation = self.generation
        self.collectionTask = Task {
            await BandcampRequestLimiter.$isBackground.withValue(true) {
                await self.loadPickerItems(.purchases)
            }
            guard self.generation == generation else { return }
            self.collectionTask = nil
            self.recompose()
        }
    }

    private func registerHeardRefs() {
        self.listeningLog.register(self.pool.compactMap { pick in
            pick.item.tralbumKey.map { BandcampReleaseRef(key: $0, url: pick.item.url) }
        })
    }

    private func failureMessage(rateLimited: Bool) -> String {
        rateLimited
            ? String(localized: "Bandcamp is slowing down requests. Try again in a minute.")
            : String(localized: "Could not reach Bandcamp.")
    }

    private func clearState() {
        self.generation += 1
        self.loadTask?.cancel()
        self.loadTask = nil
        self.enrichTask?.cancel()
        self.enrichTask = nil
        for task in self.lazyTasks.values {
            task.cancel()
        }
        self.lazyTasks = [:]
        self.collectionTask?.cancel()
        self.collectionTask = nil
        self.pool = []
        self.lazy = BandcampForYouLazyPools()
        self.seedTags = []
        self.rawRecommendations = []
        self.hero = []
        self.heroIndex = 0
        self.sections = []
        self.chips = []
        self.activeChip = nil
        self.seeds = []
        self.updatedAt = nil
        self.notice = nil
        self.lastHidden = nil
        self.newPicksReady = false
        self.pendingSnapshot = nil
        self.sellers = []
        self.pickerItems = [:]
        self.pickerLoaded = []
        self.lockedHeroIDs = nil
        self.previousHeroID = nil
        self.phase = .idle
    }

    private func startLoad(background: Bool) {
        guard let fanID else { return }
        self.generation += 1
        let generation = self.generation
        self.loadTask?.cancel()
        self.enrichTask?.cancel()
        self.enrichTask = nil
        for task in self.lazyTasks.values {
            task.cancel()
        }
        self.lazyTasks = [:]
        self.restartBudget()
        let options = self.options
        self.loadTask = Task {
            await BandcampRequestLimiter.$isBackground.withValue(true) {
                await self.run(fanID: fanID, options: options, background: background, generation: generation)
            }
            if self.generation == generation {
                self.loadTask = nil
            }
        }
    }

    private func run(fanID: Int64, options: BandcampForYouOptions, background: Bool, generation: Int) async {
        let client = self.client
        let cache = self.cache
        let budget = self.budget
        if !background {
            self.phase = .loading(done: 0, total: 0)
            self.newPicksReady = false
            self.pendingSnapshot = nil
        }

        let sources = options.record == nil ? options.effectiveSources : []
        var lists: [BandcampForYouSeedSource: [BandcampItem]] = [:]
        var libraryFailures = 0
        for source in sources {
            let items = await Self.fetchLibrary(
                source.libraryKind,
                fanID: fanID,
                count: options.range.libraryCount,
                client: client,
                cache: cache,
                budget: budget
            )
            if let items {
                lists[source] = items
            } else {
                libraryFailures += 1
            }
        }
        guard self.generation == generation, !Task.isCancelled else { return }
        if let purchases = lists[.purchases] {
            self.pickerItems[.purchases] = self.pickerItems[.purchases] ?? purchases.filter(\.kind.isRelease)
        }
        if let wishlist = lists[.wishlist] {
            self.pickerItems[.wishlist] = self.pickerItems[.wishlist] ?? wishlist.filter(\.kind.isRelease)
        }

        let followedBands = BandcampForYouEngine.selectFollowed(lists[.followed] ?? [], options: options)
        let releaseSeeds = BandcampForYouEngine.selectSeeds(
            purchases: lists[.purchases] ?? [],
            wishlist: lists[.wishlist] ?? [],
            options: options,
            count: BandcampForYouEngine.releaseSeedCount(followedCount: followedBands.count)
        )
        let followedSeeds = await self.concurrentMap(followedBands) { band -> BandcampForYouSeed? in
            guard let resolved = await Self.fetchBand(band.url, client: client, cache: cache, budget: budget),
                  let release = resolved.releases.first(where: \.kind.isRelease)
            else { return nil }
            return BandcampForYouSeed(item: release, origin: .followed, followedName: band.title)
        }
        guard self.generation == generation, !Task.isCancelled else { return }
        let seeds = releaseSeeds + followedSeeds.compactMap { $0 ?? nil }
        if !background {
            self.seeds = seeds
        }
        guard !seeds.isEmpty else {
            let failed = !sources.isEmpty && libraryFailures == sources.count
            await self.finishEmpty(failed: failed, rateLimited: budget.isRateLimited, background: background)
            return
        }

        var albums: [Int: BandcampAlbum] = [:]
        var done = 0
        let started = Date()
        var lastPublish = Date.distantPast
        if !background {
            self.phase = .loading(done: 0, total: seeds.count)
        }
        _ = await self.concurrentMap(seeds, operation: { seed in
            await Self.fetchAlbum(seed.item.url, client: client, cache: cache, budget: budget)
        }, onResult: { index, album in
            guard self.generation == generation else { return }
            done += 1
            if let album {
                albums[index] = album
            }
            guard !background else { return }
            self.phase = .loading(done: done, total: seeds.count)
            let now = Date()
            let ready = done * 2 >= seeds.count || now.timeIntervalSince(started) >= 2
            if ready, now.timeIntervalSince(lastPublish) >= 0.3, !albums.isEmpty {
                lastPublish = now
                self.adopt(seeds: seeds, albums: albums)
                self.recompose()
                if self.lockedHeroIDs == nil, !self.hero.isEmpty {
                    self.lockedHeroIDs = self.hero.map(\.id)
                }
            }
        })
        guard self.generation == generation, !Task.isCancelled else { return }
        if albums.isEmpty {
            let rateLimited = await budget.isRateLimited
            guard self.generation == generation, !background else { return }
            let message = self.failureMessage(rateLimited: rateLimited)
            self.notice = message
            self.phase = .failed(message)
            self.updatedAt = Date()
            return
        }

        let (merged, tags, raw) = Self.merge(seeds: seeds, albums: albums)
        let plan = BandcampForYouEngine.requestPlan(options: options)
        let extra = BandcampForYouEngine.needsMoreEnrichment(options: options) ? BandcampForYouBudget(cap: BandcampForYouEngine.enrichmentCap, cooldown: self.cooldown) : nil
        let enriched = await self.enrich(merged, options: options, firstBatch: plan.details, budget: budget, extra: extra)
        guard self.generation == generation, !Task.isCancelled else { return }

        let now = Date()
        let chips = BandcampForYouEngine.seedTagProfile(tags).prefix(BandcampForYouEngine.chipCount).map(\.tag)
        let snapshot = BandcampForYouSnapshot(
            fanID: fanID,
            createdAt: now,
            optionsKey: options.seedKey,
            seeds: seeds,
            pool: enriched,
            heroIDs: [],
            seedTags: tags,
            recommendations: raw
        )
        if background, !self.pool.isEmpty {
            self.pendingSnapshot = snapshot
            self.newPicksReady = true
            self.rawRecommendations = raw
            try? self.snapshots.save(snapshot)
            return
        }
        self.seeds = seeds
        self.pool = enriched
        self.seedTags = tags
        self.rawRecommendations = raw
        self.chips = Array(chips)
        if let activeChip, !self.chips.contains(activeChip) {
            self.activeChip = nil
        }
        self.lazy = BandcampForYouLazyPools()
        self.updatedAt = now
        self.markReady()
        self.recompose()
        self.updateSellers()
        self.registerHeardRefs()
        await self.updateNotice()
        if let extra {
            await self.updateNotice(budget: extra)
        }
        var saved = snapshot
        saved.heroIDs = self.hero.map(\.id)
        try? self.snapshots.save(saved)
        self.ensureCollectionHosts()
        self.loadModePool()
    }

    private func finishEmpty(failed: Bool, rateLimited: Bool, background: Bool) {
        guard !background else { return }
        self.pool = []
        self.lazy = BandcampForYouLazyPools()
        self.recompose()
        if failed {
            self.phase = .failed(self.failureMessage(rateLimited: rateLimited))
        } else {
            self.markReady()
        }
        self.updatedAt = Date()
    }

    private func adopt(seeds: [BandcampForYouSeed], albums: [Int: BandcampAlbum]) {
        let (merged, tags, raw) = Self.merge(seeds: seeds, albums: albums)
        let enrichedByID = Dictionary(self.pool.filter(\.hasDetails).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.pool = merged.map { pick in
            guard let known = enrichedByID[pick.id] else { return pick }
            var copy = pick
            copy.hasDetails = true
            copy.releaseDate = known.releaseDate
            copy.isPreorder = known.isPreorder
            copy.isVinyl = known.isVinyl
            copy.label = known.label
            copy.tags = known.tags
            copy.resolvedURL = known.resolvedURL
            return copy
        }
        self.seedTags = tags
        self.rawRecommendations = raw
    }

    private static func merge(
        seeds: [BandcampForYouSeed],
        albums: [Int: BandcampAlbum]
    ) -> (pool: [BandcampForYouPick], tags: [[BandcampForYouTag]], raw: [BandcampRecommendation]) {
        var results: [(seed: BandcampForYouSeed, recommendations: [BandcampRecommendation])] = []
        var tags: [[BandcampForYouTag]] = []
        for (index, seed) in seeds.enumerated() {
            guard let album = albums[index] else { continue }
            results.append((seed, album.recommendations))
            tags.append(BandcampForYouParser.seedTags(
                album.tagLinks,
                sellerName: album.artist,
                host: album.url.host()
            ))
        }
        var excluded = Set(seeds.map(\.key))
        for album in albums.values {
            if let key = album.tralbumKey {
                excluded.insert(key)
            }
        }
        let pool = BandcampForYouEngine.mergePool(results, excluding: excluded)
        return (pool, tags, results.flatMap(\.recommendations))
    }

    private func enrich(
        _ pool: [BandcampForYouPick],
        options: BandcampForYouOptions,
        firstBatch: Int,
        budget: BandcampForYouBudget,
        extra: BandcampForYouBudget?
    ) async -> [BandcampForYouPick] {
        let client = self.client
        let cache = self.cache
        var current = pool
        var attempted = Set<String>()
        var pass = 0
        while !Task.isCancelled {
            let batch = pass == 0 ? firstBatch : BandcampForYouEngine.detailsBatch
            let spend = pass == 0 ? budget : (extra ?? budget)
            let ranked = BandcampForYouEngine.rank(current, mode: .mix, shuffleSeed: options.shuffleSeed)
            let targets = BandcampForYouEngine.enrichmentTargets(ranked, alreadyEnriched: attempted, batch: batch)
            if targets.isEmpty, batch > 0 {
                break
            }
            pass += 1
            let details = await self.concurrentMap(targets) { pick -> BandcampTralbumDetails? in
                guard let artistID = pick.artistID, let bandID = Int64(artistID) else { return nil }
                return await Self.fetchDetails(bandID: bandID, key: pick.id, client: client, cache: cache, budget: spend)
            }
            var indexByID: [String: Int] = [:]
            for (index, pick) in current.enumerated() {
                indexByID[pick.id] = index
            }
            for (pick, value) in zip(targets, details) {
                attempted.insert(pick.id)
                if let value = value ?? nil, let index = indexByID[pick.id] {
                    current[index] = current[index].applying(value)
                }
            }
            guard let extra,
                  BandcampForYouEngine.needsMoreEnrichment(options: options),
                  attempted.count < BandcampForYouEngine.detailsCap,
                  await !(extra.isRateLimited),
                  await !(extra.isExhausted)
            else { break }
            var context = self.filterContext()
            context.options = options
            if BandcampForYouEngine.filter(current, context: context).count >= BandcampForYouEngine.detailsBatch {
                break
            }
        }
        return current
    }

    private func enrichMoreIfNeeded() {
        guard BandcampForYouEngine.needsMoreEnrichment(options: self.options), !self.pool.isEmpty, self.loadTask == nil else {
            return
        }
        let visible = BandcampForYouEngine.filter(self.pool, context: self.filterContext())
        guard visible.count < BandcampForYouEngine.detailsBatch else { return }
        let generation = self.generation
        let options = self.options
        let budget = BandcampForYouBudget(cap: BandcampForYouEngine.enrichmentCap, cooldown: self.cooldown)
        self.enrichTask?.cancel()
        self.enrichTask = Task {
            let enriched = await BandcampRequestLimiter.$isBackground.withValue(true) {
                await self.enrich(
                    self.pool,
                    options: options,
                    firstBatch: BandcampForYouEngine.detailsBatch,
                    budget: budget,
                    extra: budget
                )
            }
            guard self.generation == generation, !Task.isCancelled else { return }
            self.pool = enriched
            self.recompose()
            await self.updateNotice(budget: budget)
            self.enrichTask = nil
        }
    }

    private func loadModePool() {
        switch self.options.mode {
        case .mix: break
        case .deepen: self.loadSection(BandcampForYouLazyPools.deeperID)
        case .backInTime: self.loadSection(BandcampForYouLazyPools.backInTimeID)
        case .detour: self.loadSection(BandcampForYouLazyPools.detourID)
        }
    }

    private func isLoaded(_ id: String) -> Bool {
        switch id {
        case BandcampForYouLazyPools.deeperID: self.lazy.deeper != nil
        case BandcampForYouLazyPools.backInTimeID: self.lazy.backInTime != nil
        case BandcampForYouLazyPools.detourID: self.lazy.detour != nil
        case BandcampForYouLazyPools.newForYouID: self.lazy.newForYou != nil
        default: true
        }
    }

    private func loadSection(_ id: String) {
        guard self.fanID != nil, self.phase == .ready, !self.pool.isEmpty,
              self.lazyTasks[id] == nil, !self.isLoaded(id)
        else { return }
        let generation = self.generation
        self.lazy.loading.insert(id)
        self.recompose()
        let budget = BandcampForYouBudget(cap: BandcampForYouEngine.lazyCap(id), cooldown: self.cooldown)
        self.lazyTasks[id] = Task {
            await BandcampRequestLimiter.$isBackground.withValue(true) {
                await self.fetchLazy(id, budget: budget)
            }
            guard self.generation == generation else { return }
            self.lazy.loading.remove(id)
            self.lazyTasks[id] = nil
            self.recompose()
            await self.updateNotice(budget: budget)
        }
    }

    private func fetchLazy(_ id: String, budget: BandcampForYouBudget) async {
        let client = self.client
        let cache = self.cache
        let options = self.options
        let generation = self.generation
        let seedKeys = Set(self.seeds.map(\.key))
        let poolIDs = Set(self.pool.map(\.id))
        switch id {
        case BandcampForYouLazyPools.deeperID:
            let context = self.filterContext()
            let top = Array(BandcampForYouEngine.filter(
                BandcampForYouEngine.rank(self.pool, mode: .mix, shuffleSeed: options.shuffleSeed),
                context: context
            ).prefix(BandcampForYouEngine.deeperHops))
            let albums = await self.concurrentMap(top) { pick in
                await Self.fetchAlbum(pick.item.url, client: client, cache: cache, budget: budget)
            }
            guard self.generation == generation else { return }
            let hops = zip(top, albums).compactMap { pick, album -> (via: BandcampForYouPick, recommendations: [BandcampRecommendation])? in
                guard let album = album ?? nil else { return nil }
                return (pick, album.recommendations)
            }
            var deeper = BandcampForYouEngine.deeperPicks(hops, existing: poolIDs.union(seedKeys))
            if BandcampForYouEngine.needsMoreEnrichment(options: options) {
                let details = BandcampForYouBudget(cap: BandcampForYouEngine.detailsBatch, cooldown: self.cooldown)
                deeper = await self.enrich(
                    deeper,
                    options: options,
                    firstBatch: BandcampForYouEngine.detailsBatch,
                    budget: details,
                    extra: nil
                )
            }
            guard self.generation == generation else { return }
            self.lazy.deeper = deeper
        case BandcampForYouLazyPools.backInTimeID:
            let artistIDs = BandcampForYouEngine.topArtistIDs(self.pool)
            var nextTo: [Int64: String] = [:]
            for pick in BandcampForYouEngine.rank(self.pool, mode: .mix, shuffleSeed: options.shuffleSeed) {
                if let artistID = pick.artistID.flatMap(Int64.init), nextTo[artistID] == nil {
                    nextTo[artistID] = pick.item.title
                }
            }
            let discographies = await self.concurrentMap(artistIDs) { bandID in
                await Self.fetchDiscography(bandID, client: client, cache: cache, budget: budget)
            }
            guard self.generation == generation else { return }
            let context = self.filterContext()
            let excluded = context.ownedKeys
                .union(context.wishlistKeys)
                .union(context.hiddenReleases)
                .union(seedKeys)
                .union(poolIDs)
            let entries = Array(BandcampForYouEngine.backCatalogue(
                discographies.compactMap { $0 ?? nil }.flatMap(\.self),
                excluding: excluded
            )
            .filter { !context.hiddenArtists.contains(String($0.bandID)) }
            .prefix(BandcampForYouEngine.backInTimeDetails))
            let details = await self.concurrentMap(entries) { entry in
                await Self.fetchDetails(bandID: entry.bandID, key: entry.key, client: client, cache: cache, budget: budget)
            }
            guard self.generation == generation else { return }
            self.lazy.backInTime = zip(entries, details).compactMap { entry, value in
                guard let value = value ?? nil else { return nil }
                return BandcampForYouEngine.backCataloguePick(
                    details: value,
                    entry: entry,
                    nextTo: nextTo[entry.bandID] ?? value.artist
                )
            }
        case BandcampForYouLazyPools.detourID:
            let tags = BandcampForYouEngine.detourTags(seedTags: self.seedTags, candidateTags: self.pool.map(\.tags))
            let topSeedTag = BandcampForYouEngine.seedTagProfile(self.seedTags).first?.tag
            let slice: BandcampForYouDiscoverSlice = options.shuffleSeed == 0 ? .top : .rand
            let chosen: [(tag: BandcampForYouTag, slice: BandcampForYouDiscoverSlice)] = tags.isEmpty
                ? topSeedTag.map { [($0, .rand)] } ?? []
                : tags.map { ($0, slice) }
            let results = await self.concurrentMap(chosen) { choice in
                await Self.fetchDiscover(
                    tag: choice.tag,
                    vinylOnly: options.vinylOnly,
                    slice: choice.slice,
                    shuffleSeed: options.shuffleSeed,
                    client: client,
                    cache: cache,
                    budget: budget
                )
            }
            guard self.generation == generation else { return }
            self.lazy.detour = zip(chosen, results).compactMap { choice, picks in
                guard let picks = picks ?? nil else { return nil }
                let anchor = topSeedTag?.name ?? choice.tag.name
                let reasoned = BandcampForYouEngine.withReason(picks) { _ in
                    .detour(tag: choice.tag.name, nextToTag: anchor)
                }
                return BandcampForYouDetourShelf(tag: choice.tag, picks: reasoned)
            }
        case BandcampForYouLazyPools.newForYouID:
            let tag = self.activeChip ?? self.chips.first
            var discovered: [BandcampForYouPick] = []
            if let tag {
                discovered = await Self.fetchDiscover(
                    tag: tag,
                    vinylOnly: options.vinylOnly,
                    slice: .new,
                    shuffleSeed: 0,
                    client: client,
                    cache: cache,
                    budget: budget
                ) ?? []
            }
            guard self.generation == generation else { return }
            self.lazy.newForYou = BandcampForYouEngine.newForYou(discover: discovered, pool: self.pool, tag: tag)
        default:
            break
        }
    }

    private func recompose() {
        let context = self.filterContext()
        let seed = self.options.shuffleSeed
        let ranked: [BandcampForYouPick] = switch self.options.mode {
        case .mix, .detour:
            BandcampForYouEngine.rank(self.pool, mode: .mix, shuffleSeed: seed)
        case .deepen:
            BandcampForYouEngine.rank(self.pool + (self.lazy.deeper ?? []), mode: .deepen, shuffleSeed: seed)
        case .backInTime:
            BandcampForYouEngine.rank((self.lazy.backInTime ?? []) + self.pool, mode: .backInTime, shuffleSeed: seed)
        }
        let page = BandcampForYouEngine.compose(
            ranked: ranked,
            seeds: self.seeds,
            lazy: self.lazy,
            context: context,
            previousHeroID: self.previousHeroID,
            lockedHeroIDs: self.lockedHeroIDs
        )
        let previousHero = self.currentHero?.id
        self.hero = page.hero
        if let previousHero, let index = page.hero.firstIndex(where: { $0.id == previousHero }) {
            self.heroIndex = index
        } else {
            self.heroIndex = 0
        }
        self.sections = page.sections
        if self.phase == .ready, self.lockedHeroIDs == nil, !page.hero.isEmpty {
            self.lockedHeroIDs = page.hero.map(\.id)
        }
    }

    private func updateSellers() {
        let following = self.account.followingKeys
        let fresh = self.rawRecommendations.filter { recommendation in
            recommendation.artistID.map { !following.contains("b\($0)") } ?? true
        }
        let seedHosts = Set(self.seeds.compactMap { $0.item.url.host()?.lowercased() })
        self.sellers = BandcampRecommendationsParser.similarSellers(from: fresh, excludingHosts: seedHosts)
    }

    private func updateNotice(budget: BandcampForYouBudget? = nil) async {
        let budget = budget ?? self.budget
        if await budget.isRateLimited {
            self.notice = String(localized: "Bandcamp is slowing down requests. Showing what was found so far.")
        } else if await budget.wasExhausted, self.notice == nil {
            self.notice = String(localized: "Reached the request limit for this load. Refresh to load more.")
        }
    }

    private func apply(_ snapshot: BandcampForYouSnapshot) {
        self.seeds = snapshot.seeds.map(\.seed)
        self.pool = snapshot.pool.map(\.pick)
        self.seedTags = snapshot.seedTags
        self.chips = Array(BandcampForYouEngine.seedTagProfile(snapshot.seedTags).prefix(BandcampForYouEngine.chipCount).map(\.tag))
        self.lazy = BandcampForYouLazyPools()
        self.lockedHeroIDs = snapshot.heroIDs.isEmpty ? nil : snapshot.heroIDs
        self.updatedAt = snapshot.createdAt
        if let records = snapshot.recommendations {
            self.rawRecommendations = records.map(\.recommendation)
        }
        self.markReady()
        self.recompose()
        if !self.rawRecommendations.isEmpty {
            self.updateSellers()
        }
        self.registerHeardRefs()
        self.ensureCollectionHosts()
    }

    private func filterContext() -> BandcampForYouFilterContext {
        BandcampForYouFilterContext(
            options: self.options,
            ownedKeys: self.account.collectionKeys,
            wishlistKeys: self.account.wishlistKeys,
            followingKeys: self.account.followingKeys,
            collectionHosts: Set((self.pickerItems[.purchases] ?? []).compactMap { $0.url.host()?.lowercased() }),
            heardKeys: self.options.hideHeard ? Set(self.listeningLog.entries.keys) : [],
            hiddenReleases: self.store.hiddenReleaseKeys,
            hiddenArtists: self.store.hiddenArtistIDs,
            now: Date()
        )
    }

    private func concurrentMap<Input: Sendable, Output: Sendable>(
        _ inputs: [Input],
        limit: Int = 4,
        operation: @escaping @Sendable (Input) async -> Output,
        onResult: (Int, Output) -> Void = { _, _ in }
    ) async -> [Output?] {
        var results = [Output?](repeating: nil, count: inputs.count)
        await withTaskGroup(of: (Int, Output).self) { group in
            var next = 0
            while next < min(limit, inputs.count) {
                let index = next
                let input = inputs[index]
                group.addTask { await (index, operation(input)) }
                next += 1
            }
            while let (index, value) = await group.next() {
                results[index] = value
                onResult(index, value)
                if next < inputs.count, !Task.isCancelled {
                    let nextIndex = next
                    let input = inputs[nextIndex]
                    group.addTask { await (nextIndex, operation(input)) }
                    next += 1
                }
            }
        }
        return results
    }

    private nonisolated static func fetchLibrary(
        _ kind: BandcampLibraryKind,
        fanID: Int64,
        count: Int,
        client: BandcampClient,
        cache: BandcampForYouCache,
        budget: BandcampForYouBudget
    ) async -> [BandcampItem]? {
        let key = "\(kind.rawValue)-\(count)-\(fanID)"
        if let cached = await cache.library(key) {
            return cached
        }
        guard await budget.reserve() else { return nil }
        do {
            let items = try await client.library(kind, fanID: fanID, count: count).items
            await budget.recordSuccess()
            await cache.store(library: items, for: key)
            return items
        } catch {
            await budget.record(error)
            return nil
        }
    }

    private nonisolated static func fetchAlbum(
        _ url: URL,
        client: BandcampClient,
        cache: BandcampForYouCache,
        budget: BandcampForYouBudget
    ) async -> BandcampAlbum? {
        if let cached = await cache.album(url) {
            return cached
        }
        guard await budget.reserve() else { return nil }
        do {
            let album = try await client.album(at: url)
            await budget.recordSuccess()
            await cache.store(album: album, for: url)
            return album
        } catch {
            await budget.record(error)
            return nil
        }
    }

    private nonisolated static func fetchBand(
        _ url: URL,
        client: BandcampClient,
        cache: BandcampForYouCache,
        budget: BandcampForYouBudget
    ) async -> BandcampBand? {
        if let cached = await cache.band(url) {
            return cached
        }
        guard await budget.reserve() else { return nil }
        do {
            let band = try await client.band(at: url)
            await budget.recordSuccess()
            await cache.store(band: band, for: url)
            return band
        } catch {
            await budget.record(error)
            return nil
        }
    }

    private nonisolated static func fetchDetails(
        bandID: Int64,
        key: String,
        client: BandcampClient,
        cache: BandcampForYouCache,
        budget: BandcampForYouBudget
    ) async -> BandcampTralbumDetails? {
        if let cached = await cache.details(key) {
            return cached
        }
        guard await budget.reserve() else { return nil }
        do {
            let details = try await client.forYouDetails(bandID: bandID, tralbumKey: key)
            await budget.recordSuccess()
            await cache.store(details: details)
            return details
        } catch {
            await budget.record(error)
            return nil
        }
    }

    private nonisolated static func fetchDiscography(
        _ bandID: Int64,
        client: BandcampClient,
        cache: BandcampForYouCache,
        budget: BandcampForYouBudget
    ) async -> [BandcampDiscographyEntry]? {
        if let cached = await cache.discography(bandID) {
            return cached
        }
        guard await budget.reserve() else { return nil }
        do {
            let entries = try await client.discography(bandID: bandID)
            await budget.recordSuccess()
            await cache.store(discography: entries, for: bandID)
            return entries
        } catch {
            await budget.record(error)
            return nil
        }
    }

    private nonisolated static func fetchDiscover(
        tag: BandcampForYouTag,
        vinylOnly: Bool,
        slice: BandcampForYouDiscoverSlice,
        shuffleSeed: UInt64,
        client: BandcampClient,
        cache: BandcampForYouCache,
        budget: BandcampForYouBudget
    ) async -> [BandcampForYouPick]? {
        let seedPart = slice == .rand ? "-\(shuffleSeed)" : ""
        let key = "\(tag.slug)-\(slice.rawValue)-\(vinylOnly ? "v" : "a")\(seedPart)"
        if let cached = await cache.discoverPicks(key) {
            return cached
        }
        guard await budget.reserve() else { return nil }
        do {
            let picks = try await client.forYouDiscover(
                tag: tag,
                vinylOnly: vinylOnly,
                slice: slice,
                size: BandcampForYouEngine.discoverSize
            )
            await budget.recordSuccess()
            await cache.store(discover: picks, for: key)
            return picks
        } catch {
            await budget.record(error)
            return nil
        }
    }
}
