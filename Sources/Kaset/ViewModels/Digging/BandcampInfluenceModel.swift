import Foundation
import Observation

@MainActor
@Observable
final class BandcampInfluenceModel {
    static let shared = BandcampInfluenceModel()

    static let autoRefreshAge: TimeInterval = 6 * 3600
    static let seedCacheAge: TimeInterval = 6 * 3600
    static let concurrentPages = 2
    static let followedLimit = 1000
    nonisolated static let bandMaxAge: TimeInterval = 12 * 3600
    nonisolated static let releasesPerPage = 3
    static let purchaseSeeds = 8
    static let wishlistSeeds = 6
    static let releaseSeeds = 6
    static let maxSeedPages = 20
    static let candidateLimit = 24
    static let throttlePollInterval: Duration = .seconds(1)

    enum Phase: Equatable {
        case idle
        case loading(done: Int, total: Int)
        case loaded(Date)
        case failed(String)
    }

    struct PageResult: Sendable {
        let page: BandcampFollowedPage
        let releases: [BandcampInfluenceRelease]
        let failed: Bool
    }

    private(set) var phase: Phase = .idle
    private(set) var followed: [BandcampFollowedPage] = []
    private(set) var followedLimitReached = false
    private(set) var releases: [BandcampInfluenceRelease] = []
    private(set) var candidates: [BandcampInfluenceCandidate] = []
    private(set) var candidatesLoading = false
    private(set) var dismissed: Set<Int64> = []
    private(set) var throttled = false
    private(set) var followingInProgress: Set<Int64> = []
    private(set) var newlyFollowed: Set<Int64> = []
    private(set) var previewing: Set<Int64> = []
    private(set) var candidateErrors: [Int64: String] = [:]
    private(set) var lastUpdated: Date?

    @ObservationIgnored private let client: BandcampClient
    @ObservationIgnored private let catalog: BandcampCatalog
    @ObservationIgnored private let limiter: BandcampRequestLimiter
    @ObservationIgnored private let account: BandcampAccount
    @ObservationIgnored private let log: BandcampListeningLog
    @ObservationIgnored private let storeDirectory: URL
    @ObservationIgnored private var store: BandcampInfluenceStore?
    @ObservationIgnored private var releasesByPage: [Int64: [BandcampInfluenceRelease]] = [:]
    @ObservationIgnored private var seedCache: [URL: (date: Date, recommendations: [BandcampRecommendation])] = [:]
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var loadingFanID: Int64?
    @ObservationIgnored private var generation = 0

    init(
        client: BandcampClient = .shared,
        catalog: BandcampCatalog = .shared,
        limiter: BandcampRequestLimiter = .shared,
        account: BandcampAccount = .shared,
        log: BandcampListeningLog = .shared,
        storeDirectory: URL = BandcampInfluenceStore.defaultDirectory
    ) {
        self.client = client
        self.catalog = catalog
        self.limiter = limiter
        self.account = account
        self.log = log
        self.storeDirectory = storeDirectory
    }

    var isLoading: Bool {
        if case .loading = self.phase {
            return true
        }
        return false
    }

    var visibleCandidates: [BandcampInfluenceCandidate] {
        self.candidates.filter { !self.dismissed.contains($0.bandID) }
    }

    func load(fan: BandcampFan) async {
        await self.start(fan: fan, force: false)
    }

    func refresh(fan: BandcampFan) async {
        await self.start(fan: fan, force: true)
    }

    func isOwned(_ release: BandcampInfluenceRelease) -> Bool {
        self.account.collectionKeys.contains(release.details.key)
    }

    func isMarkedHeard(_ release: BandcampInfluenceRelease) -> Bool {
        self.log.isHeard(key: release.details.key, url: release.details.url)
    }

    func isHeard(_ release: BandcampInfluenceRelease) -> Bool {
        self.isOwned(release) || self.isMarkedHeard(release)
    }

    func setHeard(_ heard: Bool, release: BandcampInfluenceRelease) {
        self.log.setHeard(heard, refs: [release.ref])
    }

    func markAllHeard(_ visible: [BandcampInfluenceRelease]) -> [BandcampReleaseRef] {
        self.log.setHeard(true, refs: visible.filter { !self.isHeard($0) }.map(\.ref))
    }

    func undoHeard(_ refs: [BandcampReleaseRef]) {
        self.log.setHeard(false, refs: refs)
    }

    func isFollowing(_ candidate: BandcampInfluenceCandidate) -> Bool {
        self.newlyFollowed.contains(candidate.bandID)
            || self.account.isFollowing(bandID: candidate.bandID)
            || self.followed.contains { $0.bandID == candidate.bandID }
    }

    func canUndoFollow(_ candidate: BandcampInfluenceCandidate) -> Bool {
        self.account.isSignedIn
            && candidate.url != nil
            && self.newlyFollowed.contains(candidate.bandID)
            && self.account.isFollowing(bandID: candidate.bandID)
            && !self.followingInProgress.contains(candidate.bandID)
    }

    @discardableResult
    func follow(_ candidate: BandcampInfluenceCandidate) async -> Bool {
        let id = candidate.bandID
        guard self.account.isSignedIn,
              let url = candidate.url,
              !self.isFollowing(candidate),
              !self.followingInProgress.contains(id)
        else { return false }
        self.followingInProgress.insert(id)
        self.candidateErrors[id] = nil
        do {
            try await self.account.toggleFollow(bandID: id, bandURL: url)
        } catch {
            self.followingInProgress.remove(id)
            self.candidateErrors[id] = error.localizedDescription
            return false
        }
        self.followingInProgress.remove(id)
        self.newlyFollowed.insert(id)
        let page = BandcampFollowedPage(
            bandID: id,
            name: candidate.name,
            url: url,
            imageURL: candidate.imageURL,
            isLabel: candidate.isLabel,
            location: candidate.location
        )
        self.followed.append(page)
        self.store?.update { $0.followed = self.followed }
        Task {
            let result = await Self.scanPage(page, order: self.followed.count - 1, catalog: self.catalog, now: Date())
            guard self.followed.contains(where: { $0.bandID == id }) else { return }
            self.apply(result)
        }
        return true
    }

    @discardableResult
    func undoFollow(_ candidate: BandcampInfluenceCandidate) async -> Bool {
        let id = candidate.bandID
        guard self.canUndoFollow(candidate), let url = candidate.url else { return false }
        self.followingInProgress.insert(id)
        self.candidateErrors[id] = nil
        defer { self.followingInProgress.remove(id) }
        do {
            try await self.account.toggleFollow(bandID: id, bandURL: url)
        } catch {
            self.candidateErrors[id] = error.localizedDescription
            return false
        }
        self.newlyFollowed.remove(id)
        self.followed.removeAll { $0.bandID == id }
        self.releasesByPage[id] = nil
        self.store?.update { $0.followed = self.followed }
        self.publishReleases()
        return true
    }

    func flush() {
        self.store?.flush()
    }

    func dismiss(_ candidate: BandcampInfluenceCandidate) {
        self.dismissed.insert(candidate.bandID)
        self.saveDismissed()
    }

    func undoDismiss(_ candidate: BandcampInfluenceCandidate) {
        self.dismissed.remove(candidate.bandID)
        self.saveDismissed()
    }

    func preview(_ candidate: BandcampInfluenceCandidate) async {
        let id = candidate.bandID
        if let track = candidate.previewTrack {
            HapticService.playback()
            BandcampPlayerService.shared.play([track])
            return
        }
        guard !self.previewing.contains(id) else { return }
        self.previewing.insert(id)
        self.candidateErrors[id] = nil
        defer { self.previewing.remove(id) }
        do {
            let band = try await BandcampRequestLimiter.$isInteractive.withValue(true) {
                try await self.catalog.band(id, maxAge: BandcampCatalogCache.bandTTL)
            }
            guard band.bandID == id, let entry = BandcampFollowParser.newest(band.entries, limit: 1).first else {
                self.candidateErrors[id] = String(localized: "Nothing on this page can be streamed")
                return
            }
            let formats = band.merchFormats[entry.itemID] ?? []
            let result = try await BandcampRequestLimiter.$isInteractive.withValue(true) {
                try await self.catalog.releaseWithTracks(entry, merchFormats: formats)
            }
            let tracks = Array(result.tracks.prefix(3))
            guard !tracks.isEmpty else {
                self.candidateErrors[id] = String(localized: "Nothing on this page can be streamed")
                return
            }
            HapticService.playback()
            BandcampPlayerService.shared.play(tracks)
        } catch {
            guard !Self.isCancellation(error) else { return }
            self.candidateErrors[id] = error.localizedDescription
        }
    }

    private func start(fan: BandcampFan, force: Bool) async {
        self.log.startAutoHeard()
        if !force, self.store?.fanID == fan.id, self.loadTask == nil, case let .loaded(date) = self.phase,
           Date().timeIntervalSince(date) < Self.autoRefreshAge
        {
            return
        }
        if let existing = self.loadTask {
            if self.loadingFanID == fan.id, !force {
                await existing.value
                return
            }
            existing.cancel()
        }
        self.generation += 1
        self.throttled = false
        self.loadingFanID = fan.id
        let generation = self.generation
        let task = Task {
            await BandcampRequestLimiter.$isBackground.withValue(true) {
                await self.perform(fan: fan, generation: generation, force: force)
            }
        }
        self.loadTask = task
        await task.value
    }

    private func perform(fan: BandcampFan, generation: Int, force: Bool) async {
        defer {
            if self.generation == generation {
                self.loadTask = nil
                self.loadingFanID = nil
            }
        }
        if self.store?.fanID != fan.id {
            await self.restore(fan: fan)
            guard self.generation == generation, !Task.isCancelled else { return }
        }
        if !force, let loadedAt = self.store?.snapshot.loadedAt, Date().timeIntervalSince(loadedAt) < Self.autoRefreshAge {
            self.phase = .loaded(loadedAt)
            if self.store?.snapshot.candidatesLoadedAt == nil {
                await self.refreshCandidates(fan: fan, generation: generation)
            }
            return
        }
        await self.scan(fan: fan, generation: generation)
    }

    private func restore(fan: BandcampFan) async {
        self.store?.flush()
        let store = BandcampInfluenceStore(fanID: fan.id, directory: self.storeDirectory)
        self.store = store
        self.seedCache = [:]
        self.newlyFollowed = []
        self.candidateErrors = [:]
        let snapshot = store.snapshot
        self.followed = snapshot.followed
        self.followedLimitReached = snapshot.followedLimitReached
        self.dismissed = Set(snapshot.dismissed)
        self.candidates = snapshot.candidates
        self.lastUpdated = snapshot.loadedAt
        self.phase = snapshot.loadedAt.map { .loaded($0) } ?? .idle
        let pages = snapshot.followed
        let bands = await self.catalog.cache.bands(pages.map(\.bandID))
        let now = Date()
        var picksByPage: [Int64: [BandcampDiscographyEntry]] = [:]
        for page in pages {
            if let band = bands[page.bandID] {
                picksByPage[page.bandID] = BandcampInfluenceRanking.pickEntries(band.entries, now: now)
            }
        }
        let details = await self.catalog.cache.releases(picksByPage.values.flatMap { $0.map(\.key) })
        var byPage: [Int64: [BandcampInfluenceRelease]] = [:]
        for (order, page) in pages.enumerated() {
            let source = bands[page.bandID].map(page.updated(with:)) ?? page
            byPage[page.bandID] = (picksByPage[page.bandID] ?? []).compactMap { entry in
                details[entry.key].map { found in
                    BandcampInfluenceRelease(
                        details: found,
                        source: source,
                        releaseDate: found.releaseDate ?? entry.releaseDate,
                        order: order
                    )
                }
            }
        }
        self.releasesByPage = byPage
        self.publishReleases()
    }

    private func scan(fan: BandcampFan, generation: Int) async {
        self.phase = .loading(done: 0, total: 0)
        let monitor = self.monitorThrottle(generation: generation)
        defer { monitor.cancel() }
        let items: [BandcampItem]
        do {
            items = try await self.client.allItems(.following, fanID: fan.id, limit: Self.followedLimit)
        } catch {
            guard self.generation == generation, !Self.isCancellation(error) else { return }
            self.phase = .failed(error.localizedDescription)
            return
        }
        guard self.generation == generation, !Task.isCancelled else { return }
        let previous = Dictionary(self.followed.map { ($0.bandID, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<Int64>()
        let pages = items.compactMap(BandcampFollowedPage.init(followedItem:)).compactMap { page -> BandcampFollowedPage? in
            guard seen.insert(page.bandID).inserted else { return nil }
            guard let known = previous[page.bandID] else { return page }
            var merged = page
            merged.isLabel = known.isLabel
            merged.location = page.location ?? known.location
            merged.imageURL = page.imageURL ?? known.imageURL
            return merged
        }
        self.followed = pages
        self.followedLimitReached = items.count >= Self.followedLimit
        self.releasesByPage = self.releasesByPage.filter { seen.contains($0.key) }
        self.reorderReleases()
        self.publishReleases()

        let total = pages.count
        self.phase = .loading(done: 0, total: total)
        let catalog = self.catalog
        let now = Date()
        var done = 0
        var failures = 0
        await withTaskGroup(of: PageResult.self) { group in
            var pending = pages.enumerated().makeIterator()
            func enqueueNext() {
                guard let (order, page) = pending.next() else { return }
                group.addTask {
                    await Self.scanPage(page, order: order, catalog: catalog, now: now)
                }
            }
            for _ in 0 ..< Self.concurrentPages {
                enqueueNext()
            }
            for await result in group {
                guard !Task.isCancelled, self.generation == generation else {
                    group.cancelAll()
                    return
                }
                if result.failed {
                    failures += 1
                }
                self.apply(result)
                done += 1
                self.phase = .loading(done: done, total: total)
                enqueueNext()
            }
        }
        guard !Task.isCancelled, self.generation == generation else { return }
        monitor.cancel()
        self.throttled = false
        await self.catalog.cache.flush()
        if total > 0, failures == total {
            self.phase = .failed(String(localized: "Could not read Bandcamp \(String(localized: "artist page"))."))
            return
        }
        let finished = Date()
        self.phase = .loaded(finished)
        self.lastUpdated = finished
        self.store?.update { snapshot in
            snapshot.followed = self.followed
            snapshot.followedLimitReached = self.followedLimitReached
            snapshot.loadedAt = finished
        }
        await self.refreshCandidates(fan: fan, generation: generation)
    }

    nonisolated static func scanPage(
        _ page: BandcampFollowedPage,
        order: Int,
        catalog: BandcampCatalog,
        now: Date
    ) async -> PageResult {
        let band: BandcampBandDetails
        var failed = false
        do {
            band = try await catalog.band(page.bandID, maxAge: Self.bandMaxAge)
        } catch {
            guard let cached = await catalog.cache.band(page.bandID) else {
                if !Self.isCancellation(error) {
                    DiagnosticsLogger.api.error("Bandcamp: could not read a followed page: \(error.localizedDescription)")
                }
                return PageResult(page: page, releases: [], failed: true)
            }
            band = cached
            failed = true
        }
        let source = page.updated(with: band)
        var releases: [BandcampInfluenceRelease] = []
        for entry in BandcampInfluenceRanking.pickEntries(band.entries, now: now).prefix(Self.releasesPerPage) {
            guard !Task.isCancelled else { break }
            var details = try? await catalog.release(entry, merchFormats: band.merchFormats[entry.itemID] ?? [])
            if details == nil {
                details = await catalog.cache.release(entry.key)
            }
            guard let details else { continue }
            releases.append(BandcampInfluenceRelease(
                details: details,
                source: source,
                releaseDate: details.releaseDate ?? entry.releaseDate,
                order: order
            ))
        }
        return PageResult(page: source, releases: releases, failed: failed && releases.isEmpty)
    }

    private func monitorThrottle(generation: Int) -> Task<Void, Never> {
        let limiter = self.limiter
        return Task {
            while !Task.isCancelled {
                let paused = await limiter.isPaused
                guard !Task.isCancelled, self.generation == generation else { return }
                self.throttled = paused
                try? await Task.sleep(for: Self.throttlePollInterval)
            }
        }
    }

    private func apply(_ result: PageResult) {
        if let index = self.followed.firstIndex(where: { $0.bandID == result.page.bandID }) {
            self.followed[index] = result.page
        }
        if !result.releases.isEmpty || !result.failed {
            self.releasesByPage[result.page.bandID] = result.releases
        }
        self.publishReleases()
    }

    private func reorderReleases() {
        let orders = Dictionary(self.followed.enumerated().map { ($1.bandID, $0) }, uniquingKeysWith: { first, _ in first })
        self.releasesByPage = self.releasesByPage.mapValues { list in
            list.map { release in
                BandcampInfluenceRelease(
                    details: release.details,
                    source: release.source,
                    releaseDate: release.releaseDate,
                    order: orders[release.source.bandID] ?? release.order
                )
            }
        }
    }

    private func publishReleases() {
        let merged = BandcampInfluenceRanking.mergeReleases(self.releasesByPage.values.flatMap(\.self))
        self.releases = merged
        self.log.register(merged.map(\.ref))
    }

    private func refreshCandidates(fan: BandcampFan, generation: Int) async {
        self.candidatesLoading = true
        defer {
            if self.generation == generation {
                self.candidatesLoading = false
            }
        }
        let client = self.client
        async let purchases = try? client.library(.collection, fanID: fan.id, count: Self.purchaseSeeds)
        async let wishlist = try? client.library(.wishlist, fanID: fan.id, count: Self.wishlistSeeds)
        let (purchasePage, wishlistPage) = await (purchases, wishlist)
        guard self.generation == generation, !Task.isCancelled else { return }

        var seeds: [BandcampInfluenceSeed] = []
        var seenSeeds = Set<String>()
        func addSeed(key: String?, title: String, url: URL, kind: BandcampInfluenceSeedKind) {
            let seedKey = key ?? BandcampListeningLog.urlAlias(url)
            guard seenSeeds.insert(seedKey).inserted else { return }
            seeds.append(BandcampInfluenceSeed(key: seedKey, title: title, url: url, kind: kind))
        }
        for item in (purchasePage?.items ?? []).filter(\.kind.isRelease) {
            addSeed(key: item.tralbumKey, title: item.title, url: item.url, kind: .purchase)
        }
        for item in (wishlistPage?.items ?? []).filter(\.kind.isRelease) {
            addSeed(key: item.tralbumKey, title: item.title, url: item.url, kind: .wishlist)
        }
        let now = Date()
        let timeline = BandcampInfluenceRanking.sorted(self.releases, now: now).filter { !$0.isUpcoming(now: now) }
        for release in timeline.prefix(Self.releaseSeeds) {
            addSeed(key: release.details.key, title: release.details.title, url: release.details.url, kind: .followedRelease)
        }
        let groups = await self.recommendations(for: Array(seeds.prefix(Self.maxSeedPages)))
        guard self.generation == generation, !Task.isCancelled else { return }

        let labelPages = self.followed.filter(\.isLabel)
        let bands = await self.catalog.cache.bands(labelPages.map(\.bandID))
        let rosters = labelPages.compactMap { page -> BandcampInfluenceRoster? in
            guard let roster = bands[page.bandID]?.roster, !roster.isEmpty else { return nil }
            return BandcampInfluenceRoster(labelName: page.name, labelURL: page.url, artists: roster)
        }
        var excluded = Set(self.followed.map(\.bandID)).union(self.dismissed)
        excluded.formUnion(self.account.followingKeys.compactMap { Int64($0.dropFirst()) })
        let ranked = BandcampInfluenceRanking.candidates(
            recommendations: groups,
            rosters: rosters,
            labelCredits: BandcampInfluenceRanking.labelCredits(self.releases),
            excluded: excluded,
            limit: Self.candidateLimit + 12
        )
        let resolved = await self.resolveURLs(ranked)
        guard self.generation == generation, !Task.isCancelled else { return }
        self.candidates = Array(resolved.prefix(Self.candidateLimit))
        self.store?.update { snapshot in
            snapshot.candidates = self.candidates
            snapshot.candidatesLoadedAt = Date()
        }
    }

    private func recommendations(for seeds: [BandcampInfluenceSeed]) async -> [BandcampInfluenceSeedRecommendations] {
        let now = Date()
        var found: [URL: [BandcampRecommendation]] = [:]
        var missing: [URL] = []
        for seed in seeds {
            if let cached = self.seedCache[seed.url], now.timeIntervalSince(cached.date) < Self.seedCacheAge {
                found[seed.url] = cached.recommendations
            } else if !missing.contains(seed.url) {
                missing.append(seed.url)
            }
        }
        let client = self.client
        let fetched = await withTaskGroup(of: (URL, [BandcampRecommendation]?).self) { group in
            var pending = missing.makeIterator()
            func enqueueNext() {
                guard let url = pending.next() else { return }
                group.addTask {
                    await (url, try? client.album(at: url).recommendations)
                }
            }
            for _ in 0 ..< Self.concurrentPages {
                enqueueNext()
            }
            var results: [URL: [BandcampRecommendation]] = [:]
            for await (url, recommendations) in group {
                if let recommendations {
                    results[url] = recommendations
                }
                enqueueNext()
            }
            return results
        }
        for (url, recommendations) in fetched {
            self.seedCache[url] = (now, recommendations)
            found[url] = recommendations
        }
        return seeds.compactMap { seed in
            found[seed.url].map { BandcampInfluenceSeedRecommendations(seed: seed, recommendations: $0) }
        }
    }

    private func resolveURLs(_ candidates: [BandcampInfluenceCandidate]) async -> [BandcampInfluenceCandidate] {
        let unresolved = candidates.prefix(Self.candidateLimit).filter { $0.url == nil }.map(\.bandID)
        let catalog = self.catalog
        let bands = await withTaskGroup(of: BandcampBandDetails?.self) { group in
            var pending = unresolved.makeIterator()
            func enqueueNext() {
                guard let id = pending.next() else { return }
                group.addTask {
                    guard let band = try? await catalog.band(id, maxAge: BandcampCatalogCache.bandTTL), band.bandID == id else {
                        return nil
                    }
                    return band
                }
            }
            for _ in 0 ..< Self.concurrentPages {
                enqueueNext()
            }
            var results: [Int64: BandcampBandDetails] = [:]
            for await band in group {
                if let band {
                    results[band.bandID] = band
                }
                enqueueNext()
            }
            return results
        }
        return candidates.compactMap { candidate in
            guard candidate.url == nil else { return candidate }
            guard let band = bands[candidate.bandID] else { return nil }
            var resolved = candidate
            resolved.url = band.url
            resolved.imageURL = candidate.imageURL ?? band.imageURL
            resolved.location = candidate.location ?? band.location
            resolved.isLabel = candidate.isLabel || band.isLabel
            return resolved
        }
    }

    private func saveDismissed() {
        let dismissed = self.dismissed.sorted()
        self.store?.update { $0.dismissed = dismissed }
    }

    nonisolated static func isCancellation(_ error: any Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }
}
