import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp For you engine")
struct BandcampForYouEngineTests {
    private static let now = Date(timeIntervalSince1970: 1_796_000_000)

    private static func item(_ id: Int, host: String = "label", kind: BandcampItemKind = .album) -> BandcampItem {
        BandcampItem(
            id: "item-\(id)",
            kind: kind,
            title: "Record \(id)",
            artist: "Artist \(id)",
            url: URL(string: "https://\(host)\(id).bandcamp.com/album/record-\(id)") ?? URL(fileURLWithPath: "/"),
            tralbumKey: kind == .band ? "b\(id)" : "a\(id)"
        )
    }

    private static func recommendation(
        _ id: Int,
        artistID: Int? = nil,
        supporters: Int? = nil,
        comment: String? = nil,
        preview: Bool = true
    ) -> BandcampRecommendation {
        let item = Self.item(id)
        let track = preview
            ? BandcampTrack(
                id: "t\(id)",
                title: item.title,
                artist: item.artist ?? "",
                trackNumber: nil,
                duration: 0,
                streamURL: URL(string: "https://bandcamp.com/stream_redirect?track_id=\(id)"),
                albumTitle: item.title,
                albumURL: item.url,
                artURL: nil
            )
            : nil
        return BandcampRecommendation(
            item: item,
            artistID: String(artistID ?? id + 1000),
            supportersText: supporters.map { "supported by \($0) fans who also own “Seed”" },
            comment: comment,
            commentAuthor: comment == nil ? nil : "fan",
            previewTrack: track
        )
    }

    private static func seed(_ id: Int, origin: BandcampForYouSeedOrigin = .purchases) -> BandcampForYouSeed {
        BandcampForYouSeed(item: Self.item(id, host: "seed"), origin: origin)
    }

    private static func pick(
        _ id: Int,
        artistID: String? = nil,
        occurrences: Int = 1,
        supporters: Int? = nil,
        date: Date? = nil,
        vinyl: Bool = false,
        seedKeys: [String] = []
    ) -> BandcampForYouPick {
        var pick = BandcampForYouPick(
            id: "a\(id)",
            item: Self.item(id),
            artistID: artistID ?? String(id + 1000),
            preview: nil,
            supportersCount: supporters,
            seedKeys: seedKeys,
            reasons: [.alsoBought(seedTitle: "Seed", fans: supporters)],
            source: .alsoBought(seedTitle: "Seed", seedURL: Self.item(1, host: "seed").url),
            previewFetchedAt: Self.now
        )
        pick.occurrences = occurrences
        pick.releaseDate = date
        pick.isVinyl = vinyl
        return pick
    }

    @Test("Mix keeps the consensus order of the old ranking when there is no jitter")
    func mixMatchesConsensus() {
        let seedA = Self.seed(1)
        let seedB = Self.seed(2)
        let listA = [Self.recommendation(10), Self.recommendation(11), Self.recommendation(12)]
        let listB = [Self.recommendation(12), Self.recommendation(13)]
        let pool = BandcampForYouEngine.mergePool([(seedA, listA), (seedB, listB)], excluding: [], now: Self.now)
        let ranked = BandcampForYouEngine.rank(pool, mode: .mix, shuffleSeed: 0)
        let legacy = BandcampForYouRanking.rank([listA, listB], excludingKeys: [])
        #expect(ranked.map(\.item.id) == legacy.map(\.item.id))
        #expect(ranked.first?.occurrences == 2)
        #expect(ranked.first?.primaryReason == .consensus(count: 2, seedTitles: ["Record 1", "Record 2"]))
    }

    @Test("Seed keys are excluded from the pool and parsed fans feed the reason")
    func poolExclusion() {
        let pool = BandcampForYouEngine.mergePool(
            [(Self.seed(1), [Self.recommendation(10, supporters: 690), Self.recommendation(11, comment: "great")])],
            excluding: ["a11"],
            now: Self.now
        )
        #expect(pool.map(\.id) == ["a10"])
        #expect(pool.first?.reasons.first == .alsoBought(seedTitle: "Record 1", fans: 690))
        #expect(pool.first?.source == .alsoBought(seedTitle: "Record 1", seedURL: Self.seed(1).item.url))
    }

    @Test("Deepen ranks a little-known pick above a popular one, with unknown counts in between")
    func deepenOrder() {
        let picks = [
            Self.pick(1, supporters: 5000),
            Self.pick(2, supporters: nil),
            Self.pick(3, supporters: 3),
        ]
        let ranked = BandcampForYouEngine.rank(picks, mode: .deepen, shuffleSeed: 0)
        #expect(ranked.map(\.id) == ["a3", "a2", "a1"])
    }

    @Test("Second-hop picks never duplicate keys that are already in the pool")
    func deeperDedupe() {
        let via = Self.pick(10)
        let deeper = BandcampForYouEngine.deeperPicks(
            [(via, [Self.recommendation(10), Self.recommendation(20), Self.recommendation(21), Self.recommendation(20)])],
            existing: ["a21"],
            now: Self.now
        )
        #expect(deeper.map(\.id) == ["a20"])
        #expect(deeper.first?.hop == 1)
        #expect(deeper.first?.primaryReason == .deeper(viaTitle: "Record 10", fans: nil))
    }

    @Test("Back catalogue keeps releases at least three years old, two per artist, oldest first")
    func backCatalogue() {
        func entry(_ id: Int64, band: Int64, yearsAgo: Double?) -> BandcampDiscographyEntry {
            BandcampDiscographyEntry(
                itemID: id,
                isTrack: false,
                title: "Old \(id)",
                artist: "Band \(band)",
                bandID: band,
                artID: nil,
                releaseDate: yearsAgo.map { Self.now.addingTimeInterval(-$0 * 365.25 * 86400) }
            )
        }
        let entries = [
            entry(1, band: 7, yearsAgo: 1),
            entry(2, band: 7, yearsAgo: 4),
            entry(3, band: 7, yearsAgo: 10),
            entry(4, band: 7, yearsAgo: 6),
            entry(5, band: 8, yearsAgo: 5),
            entry(6, band: 8, yearsAgo: nil),
            entry(9, band: 8, yearsAgo: 12),
        ]
        let kept = BandcampForYouEngine.backCatalogue(entries, excluding: ["a9"], now: Self.now)
        #expect(kept.map(\.itemID) == [3, 4, 5])
    }

    @Test("Detour tags need two candidates and a small share in the seeds")
    func detourTags() {
        func tag(_ slug: String, location: Bool = false) -> BandcampForYouTag {
            BandcampForYouTag(name: slug.replacingOccurrences(of: "-", with: " "), slug: slug, isLocation: location)
        }
        let seeds = [[tag("deep-house"), tag("house")], [tag("deep-house")], [tag("house")], [tag("minimal")]]
        let candidates = [
            [tag("dub-techno"), tag("deep-house"), tag("berlin", location: true)],
            [tag("dub-techno"), tag("deep-house"), tag("berlin", location: true)],
            [tag("ambient"), tag("minimal")],
            [tag("minimal")],
            [tag("electronic")],
            [tag("electronic")],
        ]
        let tags = BandcampForYouEngine.detourTags(seedTags: seeds, candidateTags: candidates)
        #expect(tags.map(\.slug) == ["dub-techno"])
        #expect(BandcampForYouEngine.detourTags(seedTags: seeds, candidateTags: [[tag("ambient")]]).isEmpty)
    }

    @Test("Each filter works on its own")
    func filters() {
        let old = Self.now.addingTimeInterval(-800 * 86400)
        let recent = Self.now.addingTimeInterval(-10 * 86400)
        let picks = [
            Self.pick(1, date: recent, vinyl: true),
            Self.pick(2, date: recent),
            Self.pick(3, date: old, vinyl: true),
            Self.pick(4),
        ]
        func ids(_ configure: (inout BandcampForYouFilterContext) -> Void) -> [String] {
            var context = BandcampForYouFilterContext(now: Self.now)
            context.options.hideOwned = false
            context.options.hideWishlisted = false
            configure(&context)
            return BandcampForYouEngine.filter(picks, context: context).map(\.id)
        }
        #expect(ids { _ in } == ["a1", "a2", "a3", "a4"])
        #expect(ids { $0.options.hideOwned = true
            $0.ownedKeys = ["a1"]
        } == ["a2", "a3", "a4"])
        #expect(ids { $0.options.hideWishlisted = true
            $0.wishlistKeys = ["a2"]
        } == ["a1", "a3", "a4"])
        #expect(ids { $0.options.hideHeard = true
            $0.heardKeys = ["u:label3.bandcamp.com/album/record-3"]
        } == ["a1", "a2", "a4"])
        #expect(ids { $0.options.hideHeard = true
            $0.ownedKeys = ["a4"]
        } == ["a1", "a2", "a3"])
        #expect(ids { $0.hiddenReleases = ["a2"] } == ["a1", "a3", "a4"])
        #expect(ids { $0.hiddenArtists = ["1003"] } == ["a1", "a2", "a4"])
        #expect(ids { $0.options.vinylOnly = true } == ["a1", "a3"])
        #expect(ids { $0.options.freshness = .lastYear } == ["a1", "a2"])
        #expect(ids { $0.options.newNamesOnly = true
            $0.followingKeys = ["b1001"]
            $0.collectionHosts = ["label2.bandcamp.com"]
        } == ["a3", "a4"])
    }

    @Test("The same shuffle seed gives the same order, and a new seed never repeats the previous hero")
    func shuffleDeterminism() {
        let picks = (1 ... 20).map { Self.pick($0, occurrences: $0 % 3 + 1) }
        let first = BandcampForYouEngine.rank(picks, mode: .mix, shuffleSeed: 42)
        let again = BandcampForYouEngine.rank(picks, mode: .mix, shuffleSeed: 42)
        #expect(first.map(\.id) == again.map(\.id))
        let unshuffled = BandcampForYouEngine.rank(picks, mode: .mix, shuffleSeed: 0)
        let previousHero = unshuffled.first?.id
        for seed: UInt64 in [1, 7, 99, 12345] {
            let ranked = BandcampForYouEngine.rank(picks, mode: .mix, shuffleSeed: seed)
            let hero = BandcampForYouEngine.hero(from: ranked, previousHeroID: previousHero, lockedHeroIDs: nil)
            #expect(hero.first?.id != previousHero)
            #expect(hero.count == BandcampForYouEngine.heroCount)
        }
    }

    @Test("Composed pages give every pick a reason and a source, show each pick once and keep hero picks out of sections")
    func composeUnique() {
        let seeds = [Self.seed(1), Self.seed(2), Self.seed(3, origin: .wishlist)]
        var lists: [(seed: BandcampForYouSeed, recommendations: [BandcampRecommendation])] = []
        for (index, seed) in seeds.enumerated() {
            lists.append((seed, (0 ..< 14).map { Self.recommendation(100 + index * 10 + $0, comment: $0 == 0 ? "wow" : nil) }))
        }
        let pool = BandcampForYouEngine.mergePool(lists, excluding: [], now: Self.now)
        let ranked = BandcampForYouEngine.rank(pool, mode: .mix, shuffleSeed: 0)
        var lazy = BandcampForYouLazyPools()
        lazy.deeper = BandcampForYouEngine.deeperPicks([(ranked[0], [Self.recommendation(500), Self.recommendation(101)])], existing: Set(pool.map(\.id)))
        lazy.newForYou = Array(pool.prefix(3))
        var context = BandcampForYouFilterContext(now: Self.now)
        context.options.mode = .mix
        let page = BandcampForYouEngine.compose(ranked: ranked, seeds: seeds, lazy: lazy, context: context)
        let all = page.allPicks
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(all.allSatisfy { !$0.reasons.isEmpty && $0.source.url != nil })
        let heroIDs = Set(page.hero.map(\.id))
        #expect(page.sections.allSatisfy { $0.picks.allSatisfy { !heroIDs.contains($0.id) } })
        #expect(page.hero.count == BandcampForYouEngine.heroCount)
        #expect(page.sections.contains { if case .because = $0.kind { true } else { false } })
        #expect(page.sections.first { $0.kind == .backInTime }?.state == .idle)
        #expect(page.sections.first { $0.kind == .deeper }?.picks.map(\.id) == ["a500"])
    }

    @Test("Seeds follow the range: latest interleaves sources, mixed and whole collection follow the shuffle seed")
    func seedSelection() {
        let purchases = (1 ... 20).map { Self.item($0) }
        let wishlist = (101 ... 120).map { Self.item($0) }
        var options = BandcampForYouOptions()
        let latest = BandcampForYouEngine.selectSeeds(purchases: purchases, wishlist: wishlist, options: options)
        #expect(latest.map(\.item.id).prefix(4) == ["item-1", "item-101", "item-2", "item-102"])
        #expect(latest.count == 8)
        options.range = .mixed
        options.shuffleSeed = 5
        let mixed = BandcampForYouEngine.selectSeeds(purchases: purchases, wishlist: wishlist, options: options)
        #expect(mixed.map(\.item.id).prefix(4) == ["item-1", "item-101", "item-2", "item-102"])
        #expect(mixed == BandcampForYouEngine.selectSeeds(purchases: purchases, wishlist: wishlist, options: options))
        options.range = .wholeCollection
        let whole = BandcampForYouEngine.selectSeeds(purchases: purchases, wishlist: wishlist, options: options)
        #expect(whole.count == 8)
        options.record = BandcampForYouRecordSeed(item: Self.item(77))
        #expect(BandcampForYouEngine.selectSeeds(purchases: purchases, wishlist: wishlist, options: options).map(\.origin) == [.record])
    }

    @Test("Request plan stays inside the budget, and a warm cache costs nothing")
    func requestPlan() {
        let plan = BandcampForYouEngine.requestPlan(options: BandcampForYouOptions())
        #expect(plan.base <= 23)
        #expect(plan.total <= BandcampForYouEngine.requestCap)
        #expect(BandcampForYouEngine.requestPlan(options: BandcampForYouOptions(), cached: .warm).total == 0)
        var record = BandcampForYouOptions()
        record.record = BandcampForYouRecordSeed(item: Self.item(1))
        #expect(BandcampForYouEngine.requestPlan(options: record).library == 0)
        #expect(BandcampForYouEngine.requestPlan(options: record).seedAlbums == 1)
    }

    @Test("Every option set fits the cap, and filter enrichment has its own sub-budget")
    func requestPlanFitsEveryOptionSet() {
        let sourceSets: [[BandcampForYouSeedSource]] = [
            [.purchases], [.wishlist], [.followed], [.purchases, .wishlist],
            [.purchases, .followed], [.wishlist, .followed], [.purchases, .wishlist, .followed],
        ]
        for sources in sourceSets {
            for vinylOnly in [false, true] {
                for freshness in BandcampForYouFreshness.allCases {
                    for hasRecord in [false, true] {
                        var options = BandcampForYouOptions()
                        options.sources = sources
                        options.vinylOnly = vinylOnly
                        options.freshness = freshness
                        options.record = hasRecord ? BandcampForYouRecordSeed(item: Self.item(1)) : nil
                        let plan = BandcampForYouEngine.requestPlan(options: options)
                        #expect(plan.total <= BandcampForYouEngine.requestCap)
                        #expect(plan.details > 0)
                        let needsMore = vinylOnly || freshness != .any
                        #expect(plan.enrichment == (needsMore ? BandcampForYouEngine.enrichmentCap : 0))
                        #expect(plan.details + plan.enrichment <= BandcampForYouEngine.detailsCap)
                    }
                }
            }
        }
        var followed = BandcampForYouOptions()
        followed.sources = [.purchases, .wishlist, .followed]
        followed.vinylOnly = true
        let plan = BandcampForYouEngine.requestPlan(options: followed)
        #expect(plan.library == 3)
        #expect(plan.followedBands == 3)
        #expect(plan.seedAlbums == 8)
        #expect(plan.details == 8)
        #expect(plan.total == BandcampForYouEngine.requestCap)
    }
}
