import Foundation
import Synchronization
import Testing
@testable import Kaset

private final class BandcampForYouStubProtocol: URLProtocol {
    static let state = Mutex<(status: Int, count: Int)>((500, 0))

    static var requestCount: Int {
        self.state.withLock { $0.count }
    }

    static func reset(status: Int) {
        self.state.withLock { $0 = (status, 0) }
    }

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let status = Self.state.withLock { value -> Int in
            value.count += 1
            return value.status
        }
        guard let url = self.request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        else {
            self.client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: Data())
        self.client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Bandcamp For you model", .serialized)
@MainActor
struct BandcampForYouModelTests {
    private static let fan = BandcampFan(id: 4242, username: "tester", imageID: nil)

    private struct Harness {
        let model: BandcampForYouModel
        let cache: BandcampForYouCache
        let cooldown: BandcampForYouCooldown
        let snapshots: BandcampForYouSnapshotStore
        let lanes: BandcampLaneRecorder
    }

    private static func harness(status: Int = 500) -> Harness {
        BandcampForYouStubProtocol.reset(status: status)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BandcampForYouStubProtocol.self]
        let lanes = BandcampLaneRecorder()
        let limiter = BandcampRequestLimiter(
            configuration: BandcampRequestLimiter.Configuration(retries: 0),
            sleep: { _ in },
            onRequest: { lanes.record(interactive: $0, background: $1) }
        )
        let client = BandcampClient(session: URLSession(configuration: configuration), limiter: limiter)
        let cache = BandcampForYouCache()
        let cooldown = BandcampForYouCooldown()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("kaset-foryou-\(UUID().uuidString)")
        let snapshots = BandcampForYouSnapshotStore(directory: directory)
        let suite = "BandcampForYouModelTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let model = BandcampForYouModel(
            client: client,
            cache: cache,
            store: BandcampForYouStore(defaults: defaults),
            listeningLog: BandcampListeningLog(fileURL: nil),
            snapshots: snapshots,
            cooldown: cooldown
        )
        return Harness(model: model, cache: cache, cooldown: cooldown, snapshots: snapshots, lanes: lanes)
    }

    private static func item(_ id: Int, host: String = "label") -> BandcampItem {
        BandcampItem(
            id: "item-\(id)",
            kind: .album,
            title: "Record \(id)",
            artist: "Artist \(id)",
            url: URL(string: "https://\(host)\(id).bandcamp.com/album/record-\(id)") ?? URL(fileURLWithPath: "/"),
            tralbumKey: "a\(id)"
        )
    }

    private static func pick(_ id: Int, seedKey: String) -> BandcampForYouPick {
        BandcampForYouPick(
            id: "a\(id)",
            item: self.item(id),
            artistID: String(id + 1000),
            preview: nil,
            supportersCount: nil,
            seedKeys: [seedKey],
            reasons: [.alsoBought(seedTitle: "Seed", fans: nil)],
            source: .alsoBought(seedTitle: "Seed", seedURL: self.item(1, host: "seed").url),
            previewFetchedAt: Date()
        )
    }

    private static func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 250 where !condition() {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private static func freshSnapshot(for model: BandcampForYouModel) -> BandcampForYouSnapshot {
        let seed = BandcampForYouSeed(item: Self.item(1, host: "seed"), origin: .purchases)
        let recommendation = BandcampRecommendation(
            item: Self.item(50, host: "newlabel"),
            artistID: "9050",
            supportersText: nil,
            comment: nil,
            commentAuthor: nil,
            previewTrack: nil
        )
        return BandcampForYouSnapshot(
            fanID: Self.fan.id,
            createdAt: Date(),
            optionsKey: model.options.seedKey,
            seeds: [seed],
            pool: (10 ..< 20).map { Self.pick($0, seedKey: seed.key) },
            heroIDs: [],
            recommendations: [recommendation]
        )
    }

    @Test("A lazy shelf asked for before the page is ready loads once it is ready")
    func lazyShelfLoadsAfterReady() async throws {
        let harness = Self.harness()
        let model = harness.model
        let placeholder = BandcampForYouSection(kind: .newForYou, title: "New for you", picks: [], state: .idle)
        model.ensureLazySection(placeholder)
        #expect(model.phase != .ready)
        let before = model.readyGeneration
        try harness.snapshots.save(Self.freshSnapshot(for: model))
        model.appear(fan: Self.fan)
        #expect(model.phase == .ready)
        #expect(model.readyGeneration > before)
        let section = try #require(model.sections.first { $0.kind == .newForYou })
        #expect(section.state == .idle)
        model.ensureLazySection(section)
        await Self.waitUntil {
            model.sections.first { $0.kind == .newForYou }.map { $0.state != .idle && $0.state != .loading } ?? false
        }
        let loaded = try #require(model.sections.first { $0.kind == .newForYou })
        #expect(loaded.state == .empty || loaded.state == .ready)
    }

    @Test("A cold launch from a fresh snapshot restores the artists and labels row")
    func snapshotRestoresSellers() throws {
        let harness = Self.harness()
        try harness.snapshots.save(Self.freshSnapshot(for: harness.model))
        harness.model.appear(fan: Self.fan)
        #expect(harness.model.sellers.map { $0.item.url.host() } == ["newlabel50.bandcamp.com"])
        #expect(BandcampForYouStubProtocol.requestCount == 0)
    }

    @Test("Seed albums that all fail show a failure with Retry, not an empty filter result")
    func albumFailuresFail() async {
        let harness = Self.harness(status: 500)
        let model = harness.model
        let count = model.options.range.libraryCount
        await harness.cache.store(library: [Self.item(1, host: "seed")], for: "collection-\(count)-\(Self.fan.id)")
        await harness.cache.store(library: [Self.item(2, host: "seed")], for: "wishlist-\(count)-\(Self.fan.id)")
        model.appear(fan: Self.fan)
        await Self.waitUntil { model.updatedAt != nil }
        #expect(model.phase == .failed(String(localized: "Could not reach Bandcamp.")))
        #expect(BandcampForYouStubProtocol.requestCount == 2)
        #expect(await !harness.cooldown.isActive)
    }

    @Test("The For you scan sends its requests in the background lane")
    func scanUsesBackgroundLane() async {
        let harness = Self.harness(status: 500)
        let model = harness.model
        let count = model.options.range.libraryCount
        await harness.cache.store(library: [Self.item(1, host: "seed")], for: "collection-\(count)-\(Self.fan.id)")
        await harness.cache.store(library: [Self.item(2, host: "seed")], for: "wishlist-\(count)-\(Self.fan.id)")
        model.appear(fan: Self.fan)
        await Self.waitUntil { model.updatedAt != nil }
        #expect(!harness.lanes.lanes.isEmpty)
        #expect(harness.lanes.lanes.allSatisfy { $0.background && !$0.interactive })
    }

    @Test("A 429 starts a cooldown that the next reload respects")
    func rateLimitCoolsDownAcrossReloads() async {
        let harness = Self.harness(status: 429)
        let model = harness.model
        let count = model.options.range.libraryCount
        await harness.cache.store(library: [Self.item(1, host: "seed")], for: "collection-\(count)-\(Self.fan.id)")
        await harness.cache.store(library: [Self.item(2, host: "seed")], for: "wishlist-\(count)-\(Self.fan.id)")
        model.appear(fan: Self.fan)
        await Self.waitUntil { model.updatedAt != nil }
        #expect(model.phase == .failed(String(localized: "Bandcamp is slowing down requests. Try again in a minute.")))
        #expect(await harness.cooldown.isActive)
        let sent = BandcampForYouStubProtocol.requestCount
        let stamp = model.updatedAt
        model.refresh()
        await Self.waitUntil { model.updatedAt != stamp }
        #expect(BandcampForYouStubProtocol.requestCount == sent)
        #expect(model.phase == .failed(String(localized: "Bandcamp is slowing down requests. Try again in a minute.")))
    }

    @Test("Clicking a seed source while a record is active leaves record mode and keeps that source")
    func toggleSourceLeavesRecordMode() {
        let model = Self.harness().model
        model.dig(fromRecord: BandcampForYouRecordSeed(item: Self.item(7)))
        #expect(model.options.sources == [.purchases, .wishlist])
        model.toggleSource(.purchases)
        #expect(model.options.record == nil)
        #expect(model.options.sources == [.purchases, .wishlist])

        var single = model.options
        single.sources = [.purchases]
        model.options = single
        model.dig(fromRecord: BandcampForYouRecordSeed(item: Self.item(8)))
        model.toggleSource(.purchases)
        #expect(model.options.record == nil)
        #expect(model.options.sources == [.purchases])

        model.dig(fromRecord: BandcampForYouRecordSeed(item: Self.item(9)))
        model.toggleSource(.followed)
        #expect(model.options.record == nil)
        #expect(model.options.sources == [.purchases, .followed])
        model.toggleSource(.followed)
        #expect(model.options.sources == [.purchases])
    }

    @Test("Hiding an artist names the seller that will be hidden")
    func hideArtistNamesSeller() throws {
        let model = Self.harness().model
        var pick = Self.pick(30, seedKey: "a1")
        pick.item = try BandcampItem(
            id: "item-30",
            kind: .album,
            title: "5 Years Of Shall Not Fade LP",
            artist: "Various Artists",
            url: #require(URL(string: "https://shallnotfade.bandcamp.com/album/5-years")),
            tralbumKey: "a30"
        )
        model.hide(pick, scope: .artist)
        #expect(model.lastHidden?.title == "Shallnotfade")
        model.undoHide()
        pick.sellerName = "Shall Not Fade"
        model.hide(pick, scope: .artist)
        #expect(model.lastHidden?.title == "Shall Not Fade")
        #expect(model.lastHidden?.entry.value == "1030")
        model.undoHide()
    }

    @Test("Hide heard reads the shared listening log by key and by URL")
    func hideHeardUsesSharedLog() {
        let log = BandcampListeningLog(fileURL: nil)
        let byKey = Self.pick(40, seedKey: "a1")
        let byURL = Self.pick(41, seedKey: "a1")
        let unheard = Self.pick(42, seedKey: "a1")
        log.setHeard(true, key: "a40", url: nil)
        log.setHeard(true, key: nil, url: byURL.item.url)
        var context = BandcampForYouFilterContext()
        context.options.hideHeard = true
        context.heardKeys = Set(log.entries.keys)
        #expect(BandcampForYouEngine.filter([byKey, byURL, unheard], context: context).map(\.id) == ["a42"])
        #expect(byURL.heardAliases == [BandcampListeningLog.urlAlias(byURL.item.url)])
    }

    @Test("The cooldown doubles up to a cap and resets only after a quiet spell")
    func cooldownBackoff() async {
        let clock = Mutex(Date(timeIntervalSince1970: 1_000_000))
        let cooldown = BandcampForYouCooldown { clock.withLock { $0 } }
        #expect(await !cooldown.isActive)
        await cooldown.noteLimited()
        #expect(await cooldown.isActive)
        #expect(await cooldown.delay == 60)
        await cooldown.noteLimited()
        #expect(await cooldown.delay == 60)
        clock.withLock { $0 += 31 }
        #expect(await !cooldown.isActive)
        await cooldown.noteSuccess()
        #expect(await cooldown.delay == 60)
        await cooldown.noteLimited()
        #expect(await cooldown.delay == 120)
        for _ in 0 ..< 6 {
            clock.withLock { $0 += BandcampForYouCooldown.maxDelay + 1 }
            await cooldown.noteLimited()
        }
        #expect(await cooldown.delay == BandcampForYouCooldown.maxDelay)
        clock.withLock { $0 += BandcampForYouCooldown.maxDelay * 3 }
        await cooldown.noteSuccess()
        #expect(await cooldown.delay == BandcampForYouCooldown.initialDelay)
        #expect(await cooldown.until == nil)
    }

    @Test("A budget refuses past its cap and during a cooldown, and says why")
    func budgetRefusals() async {
        let cooldown = BandcampForYouCooldown()
        let budget = BandcampForYouBudget(cap: 1, cooldown: cooldown)
        #expect(await budget.reserve())
        #expect(await !budget.reserve())
        #expect(await budget.wasExhausted)
        #expect(await !budget.isRateLimited)
        await budget.record(BandcampError.badResponse(429))
        let fresh = BandcampForYouBudget(cap: 5, cooldown: cooldown)
        #expect(await !fresh.reserve())
        #expect(await fresh.isRateLimited)
        #expect(await !fresh.wasExhausted)
    }
}
