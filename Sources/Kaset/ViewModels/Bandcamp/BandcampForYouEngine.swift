import Foundation

struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        self.state &+= 0x9E37_79B9_7F4A_7C15
        var value = self.state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

struct BandcampForYouFilterContext: Sendable {
    var options = BandcampForYouOptions()
    var ownedKeys: Set<String> = []
    var wishlistKeys: Set<String> = []
    var followingKeys: Set<String> = []
    var collectionHosts: Set<String> = []
    var heardKeys: Set<String> = []
    var hiddenReleases: Set<String> = []
    var hiddenArtists: Set<String> = []
    var now = Date()
}

struct BandcampForYouDetourShelf: Hashable, Sendable {
    let tag: BandcampForYouTag
    var picks: [BandcampForYouPick]
}

struct BandcampForYouLazyPools: Sendable {
    var deeper: [BandcampForYouPick]?
    var backInTime: [BandcampForYouPick]?
    var detour: [BandcampForYouDetourShelf]?
    var newForYou: [BandcampForYouPick]?
    var loading: Set<String> = []

    static let deeperID = "deeper"
    static let backInTimeID = "back"
    static let detourID = "detour"
    static let newForYouID = "new"
}

struct BandcampForYouPage: Sendable {
    var hero: [BandcampForYouPick] = []
    var sections: [BandcampForYouSection] = []

    var allPicks: [BandcampForYouPick] {
        self.hero + self.sections.flatMap(\.picks)
    }
}

struct BandcampForYouRequestPlan: Equatable, Sendable {
    var library = 0
    var followedBands = 0
    var seedAlbums = 0
    var details = 0
    var deeper = 0
    var backInTime = 0
    var detour = 0
    var newForYou = 0
    var enrichment = 0

    var base: Int {
        self.library + self.followedBands + self.seedAlbums + self.details
    }

    var total: Int {
        self.base + self.deeper + self.backInTime + self.detour + self.newForYou
    }
}

struct BandcampForYouCacheState: Equatable, Sendable {
    var libraries = 0
    var followedBands = 0
    var seedAlbums = 0
    var details = 0
    var deeper = 0
    var backInTime = 0
    var detour = 0
    var newForYou = 0

    static let cold = BandcampForYouCacheState()
    static let warm = BandcampForYouCacheState(
        libraries: .max,
        followedBands: .max,
        seedAlbums: .max,
        details: .max,
        deeper: .max,
        backInTime: .max,
        detour: .max,
        newForYou: .max
    )
}

enum BandcampForYouEngine {
    static let seedCount = 8
    static let maxFollowedSeeds = 3
    static let heroCount = 5
    static let shelfLimit = 12
    static let maxBecauseShelves = 3
    static let minShelfPicks = 4
    static let moreLimit = 36
    static let detailsBatch = 12
    static let detailsCap = 36
    static let enrichmentCap = 24
    static let requestCap = 40
    static let deeperHops = 4
    static let backInTimeArtists = 4
    static let backInTimeDetails = 7
    static let backInTimeYears = 3
    static let backInTimePerArtist = 2
    static let detourTagCount = 2
    static let discoverSize = 20
    static let newWindowDays = 60
    static let chipCount = 6
    static let jitterRange = 0.25

    static func selectSeeds(
        purchases: [BandcampItem],
        wishlist: [BandcampItem],
        options: BandcampForYouOptions,
        count: Int = Self.seedCount
    ) -> [BandcampForYouSeed] {
        if let record = options.record {
            return [BandcampForYouSeed(item: record.item, origin: .record)]
        }
        let sources = options.effectiveSources
        var lists: [[BandcampForYouSeed]] = []
        if sources.contains(.purchases) {
            lists.append(purchases.filter(\.kind.isRelease).map { BandcampForYouSeed(item: $0, origin: .purchases) })
        }
        if sources.contains(.wishlist) {
            lists.append(wishlist.filter(\.kind.isRelease).map { BandcampForYouSeed(item: $0, origin: .wishlist) })
        }
        let interleaved = Self.unique(Self.interleave(lists))
        var rng = SplitMix64(seed: options.shuffleSeed)
        switch options.range {
        case .latest:
            return Array(interleaved.prefix(count))
        case .mixed:
            let newest = Array(interleaved.prefix(count / 2))
            let rest = Array(interleaved.dropFirst(count / 2)).shuffled(using: &rng)
            return newest + rest.prefix(count - newest.count)
        case .wholeCollection:
            return Array(interleaved.shuffled(using: &rng).prefix(count))
        }
    }

    static func selectFollowed(_ followed: [BandcampItem], options: BandcampForYouOptions) -> [BandcampItem] {
        guard options.record == nil, options.effectiveSources.contains(.followed) else { return [] }
        let bands = followed.filter { $0.kind == .band || $0.kind == .label }
        switch options.range {
        case .latest:
            return Array(bands.prefix(Self.maxFollowedSeeds))
        case .mixed, .wholeCollection:
            var rng = SplitMix64(seed: options.shuffleSeed &+ 1)
            return Array(bands.shuffled(using: &rng).prefix(Self.maxFollowedSeeds))
        }
    }

    static func releaseSeedCount(followedCount: Int) -> Int {
        max(Self.seedCount - followedCount, 1)
    }

    private static func interleave(_ lists: [[BandcampForYouSeed]]) -> [BandcampForYouSeed] {
        var output: [BandcampForYouSeed] = []
        let longest = lists.map(\.count).max() ?? 0
        for index in 0 ..< longest {
            for list in lists where list.indices.contains(index) {
                output.append(list[index])
            }
        }
        return output
    }

    private static func unique(_ seeds: [BandcampForYouSeed]) -> [BandcampForYouSeed] {
        var seen = Set<String>()
        return seeds.filter { seen.insert($0.key).inserted }
    }

    static func mergePool(
        _ results: [(seed: BandcampForYouSeed, recommendations: [BandcampRecommendation])],
        excluding excluded: Set<String>,
        now: Date = .now
    ) -> [BandcampForYouPick] {
        var order: [String] = []
        var picks: [String: BandcampForYouPick] = [:]
        var positions: [String: [Int]] = [:]
        var seedTitles: [String: String] = [:]
        for (seed, recommendations) in results {
            seedTitles[seed.key] = seed.item.title
            for (candidate, position) in BandcampForYouParser.recommendationPicks(recommendations, now: now) {
                guard !excluded.contains(candidate.id) else { continue }
                if var existing = picks[candidate.id] {
                    if !existing.seedKeys.contains(seed.key) {
                        existing.seedKeys.append(seed.key)
                        existing.occurrences += 1
                    }
                    existing.supportersCount = [existing.supportersCount, candidate.supportersCount].compactMap(\.self).max()
                    if existing.preview == nil {
                        existing.preview = candidate.preview
                    }
                    if existing.quote == nil, let quote = candidate.quote {
                        existing.reasons.append(quote)
                    }
                    picks[candidate.id] = existing
                } else {
                    var pick = candidate
                    pick.seedKeys = [seed.key]
                    pick.source = .alsoBought(seedTitle: seed.item.title, seedURL: seed.item.url)
                    picks[candidate.id] = pick
                    order.append(candidate.id)
                }
                positions[candidate.id, default: []].append(position)
            }
        }
        return order.compactMap { id -> BandcampForYouPick? in
            guard var pick = picks[id] else { return nil }
            let list = positions[id] ?? [0]
            pick.averagePosition = Double(list.reduce(0, +)) / Double(max(list.count, 1))
            let titles = pick.seedKeys.compactMap { seedTitles[$0] }
            let primary: BandcampForYouReason = pick.occurrences >= 2
                ? .consensus(count: pick.occurrences, seedTitles: titles)
                : .alsoBought(seedTitle: titles.first ?? pick.item.title, fans: pick.supportersCount)
            pick.reasons = [primary] + (pick.quote.map { [$0] } ?? [])
            return pick
        }
    }

    static func deeperPicks(
        _ hops: [(via: BandcampForYouPick, recommendations: [BandcampRecommendation])],
        existing: Set<String>,
        now: Date = .now
    ) -> [BandcampForYouPick] {
        var order: [String] = []
        var picks: [String: BandcampForYouPick] = [:]
        for (via, recommendations) in hops {
            for (candidate, position) in BandcampForYouParser.recommendationPicks(recommendations, now: now) {
                guard !existing.contains(candidate.id), candidate.id != via.id else { continue }
                if var known = picks[candidate.id] {
                    known.occurrences += 1
                    known.supportersCount = [known.supportersCount, candidate.supportersCount].compactMap(\.self).max()
                    picks[candidate.id] = known
                    continue
                }
                var pick = candidate
                pick.hop = 1
                pick.averagePosition = Double(position)
                pick.seedKeys = via.seedKeys
                pick.source = .alsoBought(seedTitle: via.item.title, seedURL: via.item.url)
                picks[candidate.id] = pick
                order.append(candidate.id)
            }
        }
        return order.compactMap { id -> BandcampForYouPick? in
            guard var pick = picks[id] else { return nil }
            let viaTitle: String = if case let .alsoBought(title, _) = pick.source { title } else { pick.item.title }
            pick.reasons = [.deeper(viaTitle: viaTitle, fans: pick.supportersCount)] + (pick.quote.map { [$0] } ?? [])
            return pick
        }
    }

    static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }

    static func jitter(for id: String, seed: UInt64) -> Double {
        guard seed != 0 else { return 0 }
        var rng = SplitMix64(seed: seed ^ Self.stableHash(id))
        return Double.random(in: -Self.jitterRange ... Self.jitterRange, using: &rng)
    }

    static func mixScore(_ pick: BandcampForYouPick) -> Double {
        Double(pick.occurrences) + (pick.quote != nil ? 0.15 : 0) - 0.04 * pick.averagePosition
    }

    static func depth(_ supporters: Int?, maxSupporters: Int) -> Double {
        guard let supporters else { return 0.6 }
        guard maxSupporters > 0 else { return 1.2 }
        return 1.2 * (1 - log10(Double(supporters) + 1) / log10(Double(maxSupporters) + 1))
    }

    static func deepenScore(_ pick: BandcampForYouPick, maxSupporters: Int) -> Double {
        let depth = Self.depth(pick.supportersCount, maxSupporters: maxSupporters)
        return pick.hop == 0 ? Double(pick.occurrences) + depth : 0.6 * Double(pick.occurrences) + depth
    }

    static func rank(_ picks: [BandcampForYouPick], mode: BandcampForYouMode, shuffleSeed: UInt64) -> [BandcampForYouPick] {
        let maxSupporters = picks.compactMap(\.supportersCount).max() ?? 0
        let scored: [(offset: Int, pick: BandcampForYouPick)] = picks.enumerated().map { offset, pick in
            var copy = pick
            let jitter = Self.jitter(for: pick.id, seed: shuffleSeed)
            switch mode {
            case .mix:
                copy.score = Self.mixScore(pick) + jitter
            case .deepen:
                copy.score = Self.deepenScore(pick, maxSupporters: maxSupporters) + jitter
            case .backInTime:
                copy.score = Self.backInTimeScore(pick) + jitter * 0.01
            case .detour:
                copy.score = Double(picks.count - offset) + jitter * 4
            }
            return (offset, copy)
        }
        return scored.sorted { lhs, rhs in
            lhs.pick.score != rhs.pick.score ? lhs.pick.score > rhs.pick.score : lhs.offset < rhs.offset
        }.map(\.pick)
    }

    private static func backInTimeScore(_ pick: BandcampForYouPick) -> Double {
        let catalogueBonus: Double = if case .discography = pick.source { 1000 } else { 0 }
        guard let date = pick.releaseDate else { return catalogueBonus + Self.mixScore(pick) / 100 }
        return catalogueBonus + 100 - date.timeIntervalSince1970 / (365 * 86400)
    }

    static func passes(_ pick: BandcampForYouPick, context: BandcampForYouFilterContext) -> Bool {
        let options = context.options
        let owned = context.ownedKeys.contains(pick.id)
        if options.hideOwned, owned {
            return false
        }
        if options.hideWishlisted, context.wishlistKeys.contains(pick.id) {
            return false
        }
        if options.hideHeard, owned || context.heardKeys.contains(pick.id) || !pick.heardAliases.isDisjoint(with: context.heardKeys) {
            return false
        }
        if context.hiddenReleases.contains(pick.id) {
            return false
        }
        if let artistID = pick.artistID, context.hiddenArtists.contains(artistID) {
            return false
        }
        if options.vinylOnly, !pick.isVinyl {
            return false
        }
        if let cutoff = options.freshness.cutoff(now: context.now) {
            guard let date = pick.releaseDate, date >= cutoff else { return false }
        }
        if options.newNamesOnly {
            if let artistID = pick.artistID, context.followingKeys.contains("b\(artistID)") {
                return false
            }
            if let host = pick.item.url.host()?.lowercased(), context.collectionHosts.contains(host) {
                return false
            }
        }
        return true
    }

    static func filter(_ picks: [BandcampForYouPick], context: BandcampForYouFilterContext) -> [BandcampForYouPick] {
        picks.filter { Self.passes($0, context: context) }
    }

    static func needsMoreEnrichment(options: BandcampForYouOptions) -> Bool {
        options.vinylOnly || options.freshness != .any
    }

    static func enrichmentTargets(
        _ ranked: [BandcampForYouPick],
        alreadyEnriched: Set<String>,
        batch: Int = Self.detailsBatch
    ) -> [BandcampForYouPick] {
        Array(ranked.filter { !$0.hasDetails && !alreadyEnriched.contains($0.id) && $0.artistID != nil }.prefix(batch))
    }

    static func topArtistIDs(_ pool: [BandcampForYouPick], limit: Int = Self.backInTimeArtists) -> [Int64] {
        var counts: [String: (count: Int, order: Int)] = [:]
        for (order, pick) in pool.enumerated() {
            guard let artistID = pick.artistID else { continue }
            let existing = counts[artistID]
            counts[artistID] = ((existing?.count ?? 0) + pick.occurrences, existing?.order ?? order)
        }
        return counts
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.value.order < $1.value.order }
            .prefix(limit)
            .compactMap { Int64($0.key) }
    }

    static func backCatalogue(
        _ entries: [BandcampDiscographyEntry],
        excluding excluded: Set<String>,
        now: Date = .now,
        perArtist: Int = Self.backInTimePerArtist,
        years: Int = Self.backInTimeYears
    ) -> [BandcampDiscographyEntry] {
        let cutoff = now.addingTimeInterval(-Double(years) * 365.25 * 86400)
        var perBand: [Int64: Int] = [:]
        var output: [BandcampDiscographyEntry] = []
        let oldestFirst = entries
            .enumerated()
            .compactMap { offset, entry -> (Int, BandcampDiscographyEntry, Date)? in
                guard let date = entry.releaseDate, date <= cutoff else { return nil }
                return (offset, entry, date)
            }
            .sorted { $0.2 != $1.2 ? $0.2 < $1.2 : $0.0 < $1.0 }
        for (_, entry, _) in oldestFirst where !excluded.contains(entry.key) {
            let used = perBand[entry.bandID, default: 0]
            guard used < perArtist else { continue }
            perBand[entry.bandID] = used + 1
            output.append(entry)
        }
        return output
    }

    static func backCataloguePick(
        details: BandcampTralbumDetails,
        entry: BandcampDiscographyEntry,
        nextTo: String,
        now: Date = .now
    ) -> BandcampForYouPick {
        let item = BandcampItem(
            id: "fy-b-\(details.key)",
            kind: entry.isTrack ? .track : .album,
            title: details.title.isEmpty ? entry.title : details.title,
            artist: entry.artist.isEmpty ? details.artist : entry.artist,
            url: details.url,
            artURL: details.artURL ?? BandcampImage.art(entry.artID, size: 5),
            tralbumKey: details.key
        )
        let date = entry.releaseDate ?? details.releaseDate
        let year = date.map { String(Calendar(identifier: .gregorian).component(.year, from: $0)) } ?? "?"
        let artist = item.artist ?? details.artist
        var pick = BandcampForYouPick(
            id: details.key,
            item: item,
            artistID: String(details.bandID),
            preview: details.featured,
            reasons: [.backCatalogue(artist: artist, year: year, nextTo: nextTo)],
            source: .discography(artist: details.sellerName ?? artist, bandURL: BandcampClient.bandRoot(of: details.url)),
            previewFetchedAt: details.fetchedAt
        )
        pick.hop = 2
        pick = pick.applying(details)
        pick.releaseDate = date
        return pick
    }

    static func seedTagProfile(_ tagLists: [[BandcampForYouTag]]) -> [(tag: BandcampForYouTag, count: Int)] {
        var counts: [String: (tag: BandcampForYouTag, count: Int, order: Int)] = [:]
        var order = 0
        for list in tagLists {
            var seen = Set<String>()
            for tag in list where !tag.isLocation && seen.insert(tag.slug).inserted {
                if let existing = counts[tag.slug] {
                    counts[tag.slug] = (existing.tag, existing.count + 1, existing.order)
                } else {
                    counts[tag.slug] = (tag, 1, order)
                    order += 1
                }
            }
        }
        return counts.values
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.order < $1.order }
            .map { ($0.tag, $0.count) }
    }

    static func detourTags(
        seedTags: [[BandcampForYouTag]],
        candidateTags: [[BandcampForYouTag]],
        limit: Int = Self.detourTagCount
    ) -> [BandcampForYouTag] {
        let seedProfile = Self.seedTagProfile(seedTags)
        let seedCounts = Dictionary(seedProfile.map { ($0.tag.slug, $0.count) }, uniquingKeysWith: +)
        let seedTotal = max(seedTags.count(where: { !$0.isEmpty }), 1)
        let candidates = Self.seedTagProfile(candidateTags.map { tags in
            tags.filter { !$0.isLocation && !BandcampForYouParser.tagStoplist.contains($0.slug) }
        })
        return Array(candidates
            .filter { $0.count >= 2 && Double(seedCounts[$0.tag.slug] ?? 0) / Double(seedTotal) < 0.25 }
            .map(\.tag)
            .prefix(limit))
    }

    static func withReason(
        _ picks: [BandcampForYouPick],
        _ reason: (BandcampForYouPick) -> BandcampForYouReason
    ) -> [BandcampForYouPick] {
        picks.map { pick in
            var copy = pick
            copy.reasons = [reason(pick)] + copy.reasons.filter(\.isQuote)
            return copy
        }
    }

    static func newForYou(
        discover: [BandcampForYouPick],
        pool: [BandcampForYouPick],
        tag: BandcampForYouTag?,
        now: Date = .now
    ) -> [BandcampForYouPick] {
        let windowStart = now.addingTimeInterval(-Double(Self.newWindowDays) * 86400)
        let fresh = Self.withReason(discover) { pick in
            .newRelease(tag: tag?.name ?? "", date: pick.releaseDate)
        }
        let recentPool = pool.filter { pick in
            pick.isPreorder || (pick.releaseDate.map { $0 >= windowStart } ?? false)
        }
        var seen = Set<String>()
        return (recentPool + fresh).filter { seen.insert($0.id).inserted }
    }

    static func compose(
        ranked: [BandcampForYouPick],
        seeds: [BandcampForYouSeed],
        lazy: BandcampForYouLazyPools,
        context: BandcampForYouFilterContext,
        previousHeroID: String? = nil,
        lockedHeroIDs: [String]? = nil
    ) -> BandcampForYouPage {
        let mode = context.options.mode
        let visible = Self.filter(ranked, context: context)
        var used = Set<String>()
        var page = BandcampForYouPage()

        let heroPool: [BandcampForYouPick] = switch mode {
        case .mix, .backInTime, .deepen:
            visible
        case .detour:
            Self.filter(lazy.detour?.flatMap(\.picks) ?? [], context: context) + visible
        }
        page.hero = Self.hero(from: heroPool, previousHeroID: previousHeroID, lockedHeroIDs: lockedHeroIDs)
        used.formUnion(page.hero.map(\.id))

        func take(_ picks: [BandcampForYouPick], limit: Int) -> [BandcampForYouPick] {
            var output: [BandcampForYouPick] = []
            for pick in Self.filter(picks, context: context) where !used.contains(pick.id) {
                output.append(pick)
                used.insert(pick.id)
                if output.count >= limit {
                    break
                }
            }
            return output
        }

        func lazySection(
            _ kind: BandcampForYouSectionKind,
            id: String,
            title: String,
            picks: [BandcampForYouPick]?,
            limit: Int = Self.shelfLimit
        ) -> BandcampForYouSection {
            guard let picks else {
                let state: BandcampForYouSectionState = lazy.loading.contains(id) ? .loading : .idle
                return BandcampForYouSection(kind: kind, title: title, picks: [], state: state)
            }
            let taken = take(picks, limit: limit)
            return BandcampForYouSection(kind: kind, title: title, picks: taken, state: taken.isEmpty ? .empty : .ready)
        }

        func detourSections(limit: Int) -> [BandcampForYouSection] {
            guard let shelves = lazy.detour else {
                return [lazySection(.detour(slug: ""), id: BandcampForYouLazyPools.detourID, title: String(localized: "Detour"), picks: nil)]
            }
            if shelves.isEmpty {
                return [BandcampForYouSection(kind: .detour(slug: ""), title: String(localized: "Detour"), picks: [], state: .empty)]
            }
            return shelves.map { shelf in
                let taken = take(shelf.picks, limit: limit)
                return BandcampForYouSection(
                    kind: .detour(slug: shelf.tag.slug),
                    title: String(localized: "Detour: \(shelf.tag.name)"),
                    picks: taken,
                    state: taken.isEmpty ? .empty : .ready
                )
            }
        }

        switch mode {
        case .mix:
            var shelves = 0
            for seed in seeds where shelves < Self.maxBecauseShelves {
                let candidates = visible.filter { !used.contains($0.id) && $0.seedKeys.contains(seed.key) }
                guard candidates.count >= Self.minShelfPicks else { continue }
                let picks = take(candidates, limit: Self.shelfLimit)
                page.sections.append(BandcampForYouSection(
                    kind: .because(seedKey: seed.key),
                    title: seed.sectionTitle,
                    picks: picks,
                    state: .ready,
                    seed: seed
                ))
                shelves += 1
            }
            page.sections.append(lazySection(
                .deeper,
                id: BandcampForYouLazyPools.deeperID,
                title: String(localized: "Deeper"),
                picks: lazy.deeper
            ))
            page.sections.append(lazySection(
                .backInTime,
                id: BandcampForYouLazyPools.backInTimeID,
                title: String(localized: "Back catalogue"),
                picks: lazy.backInTime
            ))
            page.sections += detourSections(limit: Self.shelfLimit)
            page.sections.append(lazySection(
                .newForYou,
                id: BandcampForYouLazyPools.newForYouID,
                title: String(localized: "New for you"),
                picks: lazy.newForYou
            ))
            let more = take(visible, limit: Self.moreLimit)
            page.sections.append(BandcampForYouSection(
                kind: .morePicks,
                title: String(localized: "More picks"),
                picks: more,
                state: more.isEmpty ? .empty : .ready
            ))
        case .deepen:
            if lazy.deeper == nil {
                page.sections.append(lazySection(
                    .deeper,
                    id: BandcampForYouLazyPools.deeperID,
                    title: String(localized: "Deeper"),
                    picks: nil
                ))
            }
            let more = take(visible, limit: Self.moreLimit)
            page.sections.append(BandcampForYouSection(
                kind: .morePicks,
                title: String(localized: "Deeper"),
                picks: more,
                state: more.isEmpty ? .empty : .ready
            ))
        case .backInTime:
            if lazy.backInTime == nil {
                page.sections.append(lazySection(
                    .backInTime,
                    id: BandcampForYouLazyPools.backInTimeID,
                    title: String(localized: "Back catalogue"),
                    picks: nil
                ))
            }
            let more = take(visible, limit: Self.moreLimit)
            page.sections.append(BandcampForYouSection(
                kind: .morePicks,
                title: String(localized: "Back catalogue"),
                picks: more,
                state: more.isEmpty ? .empty : .ready
            ))
        case .detour:
            page.sections += detourSections(limit: Self.moreLimit)
        }
        return page
    }

    static func hero(
        from visible: [BandcampForYouPick],
        previousHeroID: String?,
        lockedHeroIDs: [String]?
    ) -> [BandcampForYouPick] {
        var seen = Set<String>()
        let unique = visible.filter { seen.insert($0.id).inserted }
        if let lockedHeroIDs, !lockedHeroIDs.isEmpty {
            let byID = Dictionary(unique.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let locked = lockedHeroIDs.compactMap { byID[$0] }
            if locked.count == lockedHeroIDs.count {
                return locked
            }
        }
        var hero = Array(unique.prefix(Self.heroCount))
        if let previousHeroID, hero.count > 1, hero.first?.id == previousHeroID {
            hero.append(hero.removeFirst())
        } else if let previousHeroID, hero.count == 1, hero.first?.id == previousHeroID, unique.count > 1 {
            hero = [unique[1], unique[0]]
        }
        return hero
    }

    static func lazyCap(_ id: String) -> Int {
        switch id {
        case BandcampForYouLazyPools.deeperID: Self.deeperHops
        case BandcampForYouLazyPools.backInTimeID: Self.backInTimeArtists + Self.backInTimeDetails
        case BandcampForYouLazyPools.detourID: Self.detourTagCount
        case BandcampForYouLazyPools.newForYouID: 1
        default: 0
        }
    }

    static func requestPlan(
        options: BandcampForYouOptions,
        cached: BandcampForYouCacheState = .cold
    ) -> BandcampForYouRequestPlan {
        let sources = options.record == nil ? options.effectiveSources : []
        let libraryCalls = sources.count
        let followed = options.record == nil && sources.contains(.followed) ? Self.maxFollowedSeeds : 0
        let releaseSeeds = options.record == nil ? Self.releaseSeedCount(followedCount: followed) : 1
        let seedAlbums = releaseSeeds + followed
        let lazy = [
            BandcampForYouLazyPools.deeperID,
            BandcampForYouLazyPools.backInTimeID,
            BandcampForYouLazyPools.detourID,
            BandcampForYouLazyPools.newForYouID,
        ].map(Self.lazyCap).reduce(0, +)
        let details = max(min(Self.detailsBatch, Self.requestCap - lazy - libraryCalls - followed - seedAlbums), 0)
        let enrichment = Self.needsMoreEnrichment(options: options) ? Self.enrichmentCap : 0
        func remaining(_ needed: Int, _ have: Int) -> Int {
            max(needed - have, 0)
        }
        return BandcampForYouRequestPlan(
            library: remaining(libraryCalls, cached.libraries),
            followedBands: remaining(followed, cached.followedBands),
            seedAlbums: remaining(seedAlbums, cached.seedAlbums),
            details: remaining(details, cached.details),
            deeper: remaining(Self.lazyCap(BandcampForYouLazyPools.deeperID), cached.deeper),
            backInTime: remaining(Self.lazyCap(BandcampForYouLazyPools.backInTimeID), cached.backInTime),
            detour: remaining(Self.lazyCap(BandcampForYouLazyPools.detourID), cached.detour),
            newForYou: remaining(Self.lazyCap(BandcampForYouLazyPools.newForYouID), cached.newForYou),
            enrichment: remaining(enrichment, cached.details)
        )
    }
}

enum BandcampForYouRanking {
    static func rank(_ lists: [[BandcampRecommendation]], excludingKeys known: Set<String>, limit: Int = 60) -> [BandcampRecommendation] {
        var tally: [String: (recommendation: BandcampRecommendation, count: Int, order: Int)] = [:]
        var order = 0
        for list in lists {
            for recommendation in list {
                if let key = recommendation.item.tralbumKey, known.contains(key) {
                    continue
                }
                order += 1
                if let existing = tally[recommendation.id] {
                    tally[recommendation.id] = (existing.recommendation, existing.count + 1, existing.order)
                } else {
                    tally[recommendation.id] = (recommendation, 1, order)
                }
            }
        }
        return tally.values
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.order < $1.order }
            .prefix(limit)
            .map(\.recommendation)
    }
}
