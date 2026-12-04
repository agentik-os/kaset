import Foundation

extension SceneRepository {
    func nextNights(
        seeds: [SceneSeed],
        places: [SceneHomePlace],
        scope: SceneScope,
        force: Bool,
        refresh: Bool = true
    ) async -> SceneNextNightsResult {
        let sources = self.sources
        let today = self.today
        let horizon = SceneSettings.horizonDays
        var possible: [ScenePossibleMatch] = []
        var listingIDs = Set<String>()
        if refresh, sources.contains(.bandcamp) {
            await self.refreshBandcampShows(seeds: seeds, force: force)
        }
        if refresh, sources.contains(.musicBrainz) {
            await self.refreshMusicBrainzEvents(seeds: seeds, force: force)
        }
        if sources.contains(.residentAdvisor) {
            if refresh {
                possible = await self.residentAdvisorNights(seeds: seeds, force: force)
                listingIDs = await self.refreshListings(places: places, force: force, horizon: horizon)
            } else {
                listingIDs = await self.cachedListingIDs(places: places)
            }
        }
        let query = await NextNightsQuery(
            places: places,
            scope: scope,
            radiusKm: SceneSettings.radiusKm,
            today: today,
            horizonDays: horizon,
            cityListingIDs: listingIDs,
            identities: self.seedIdentities(seeds)
        )
        let events = await self.store.allEvents().filter { $0.isUpcoming(today: today) }
        let plan = NextNightsPlanner.matches(events: events, seeds: seeds, query: query)
        return SceneNextNightsResult(
            plan: plan,
            possible: Self.merge(Self.inScope(possible, query: query), plan.possible),
            sourcesSearched: SceneSource.allCases.filter { sources.contains($0) && $0 != .discogs },
            seeds: seeds,
            raRefused: self.residentAdvisor.wasRefused
        )
    }

    func seedIdentities(_ seeds: [SceneSeed]) async -> [String: NextNightsSeedIdentity] {
        var identities: [String: NextNightsSeedIdentity] = [:]
        for seed in seeds {
            let key = seed.artist.key
            let artist = await self.store.artist(key)
            let trusted = artist.map { $0.confidence != .nameOnly } ?? false
            let pinnedRA = await self.store.pinnedID(key, source: .residentAdvisor)
            let pinnedMB = await self.store.pinnedID(key, source: .musicBrainz)
            let pinnedDiscogs = await self.store.pinnedID(key, source: .discogs).flatMap(Int.init)
            var ref = SceneArtistRef(name: seed.artist.name, bandcampURL: seed.artist.bandcampURL)
            ref.raSlug = pinnedRA ?? (trusted ? artist?.raSlug : nil)
            ref.raID = pinnedRA == nil && trusted ? artist?.raID : nil
            ref.mbid = pinnedMB ?? (trusted ? artist?.mbid : nil)
            ref.discogsID = pinnedDiscogs ?? (trusted ? artist?.discogsID : nil)
            var marked = Set<String>()
            if ref.raSlug != nil, let mark = await self.store.fetchMark(key, source: .residentAdvisor) {
                marked.formUnion(mark.upcoming)
            }
            if ref.mbid != nil, let mark = await self.store.fetchMark(key, source: .musicBrainz) {
                marked.formUnion(mark.upcoming)
            }
            if let own = seed.artist.bandcampURL, Self.sameBandcamp(own, artist?.bandcampURL ?? own),
               let mark = await self.store.fetchMark(key, source: .bandcamp)
            {
                marked.formUnion(mark.upcoming)
            }
            identities[key] = await NextNightsSeedIdentity(ref: ref, markedEventIDs: marked, rejected: self.store.rejectedTokens(key))
        }
        return identities
    }

    static func sameBandcamp(_ lhs: URL, _ rhs: URL) -> Bool {
        SceneIdentityResolver.normalizedURL(BandcampClient.bandRoot(of: lhs).absoluteString)
            == SceneIdentityResolver.normalizedURL(BandcampClient.bandRoot(of: rhs).absoluteString)
    }

    static func merge(_ lhs: [ScenePossibleMatch], _ rhs: [ScenePossibleMatch]) -> [ScenePossibleMatch] {
        var order: [String] = []
        var byID: [String: ScenePossibleMatch] = [:]
        for match in lhs + rhs {
            if let existing = byID[match.id] {
                let known = Set(existing.events.map(\.id))
                let events = existing.events + match.events.filter { !known.contains($0.id) }
                byID[match.id] = ScenePossibleMatch(seed: existing.seed, candidate: existing.candidate, events: events)
            } else {
                order.append(match.id)
                byID[match.id] = match
            }
        }
        return order.compactMap { byID[$0] }
    }

    static func inScope(_ possible: [ScenePossibleMatch], query: NextNightsQuery) -> [ScenePossibleMatch] {
        possible.compactMap { match in
            let scoped = match.events.filter { event in
                guard NextNightsPlanner.isInScope(event, places: query.places, scope: query.scope, radiusKm: query.radiusKm),
                      let offset = event.day?.days(from: query.today, calendar: SceneEventMerger.calendar)
                else { return false }
                return offset <= query.horizonDays
            }
            return scoped.isEmpty ? nil : ScenePossibleMatch(seed: match.seed, candidate: match.candidate, events: scoped)
        }
    }

    func refreshBandcampShows(seeds: [SceneSeed], force: Bool) async {
        var budget = Self.bandcampShowBudget
        for seed in seeds {
            guard let url = seed.artist.bandcampURL else { continue }
            let key = seed.artist.key
            let mark = await self.store.fetchMark(key, source: .bandcamp)
            if !force, await self.store.isFresh(mark?.fetchedAt, ttl: SceneTTL.bandcampShows) {
                continue
            }
            var cached: BandcampBandDetails?
            if let bandID = seed.bandcampBandID {
                cached = await self.bandcamp.cache.band(bandID, maxAge: SceneTTL.bandcampShows)
            }
            if cached == nil {
                guard budget > 0 else { continue }
                budget -= 1
            }
            if let events = await self.bandcampShows(for: seed.artist, url: url, bandID: seed.bandcampBandID) {
                await self.store.upsert(events)
                await self.store.mark(key, source: .bandcamp, upcoming: events.map(\.id), past: [])
            }
        }
    }

    func refreshMusicBrainzEvents(seeds: [SceneSeed], force: Bool) async {
        var budget = Self.musicBrainzResolveBudget
        for seed in seeds {
            var artist = await self.store.artist(seed.artist.key)
            let resolvedRecently = await self.store.isFresh(artist?.resolvedAt, ttl: SceneTTL.musicBrainz)
            if artist?.mbid == nil, budget > 0, !resolvedRecently {
                budget -= 1
                var fresh = artist ?? SceneArtist(ref: seed.artist, resolvedAt: .distantPast)
                fresh.bandcampURL = fresh.bandcampURL ?? seed.artist.bandcampURL
                fresh = await self.resolveMusicBrainz(fresh)
                fresh.resolvedAt = self.now()
                await self.store.upsert(fresh)
                artist = fresh
            }
            guard let artist, let mbid = artist.mbid else { continue }
            let mark = await self.store.fetchMark(artist.id, source: .musicBrainz)
            if !force, await self.store.isFresh(mark?.fetchedAt, ttl: SceneTTL.musicBrainz) {
                continue
            }
            await self.storeMusicBrainzEvents(mbid: mbid, artist: artist)
        }
    }

    func storeMusicBrainzEvents(mbid: String, artist: SceneArtist) async {
        guard let events = try? await self.musicBrainz.events(artistMBID: mbid, fetchedAt: self.now()) else { return }
        let today = self.today
        let attached = Self.attach(events, to: artist.ref)
        await self.store.upsert(attached)
        await self.store.mark(
            artist.id,
            source: .musicBrainz,
            upcoming: attached.filter { $0.isUpcoming(today: today) }.map(\.id),
            past: attached.filter { !$0.isUpcoming(today: today) }.map(\.id)
        )
    }

    func cachedListingIDs(places: [SceneHomePlace]) async -> Set<String> {
        var ids = Set<String>()
        for place in places {
            guard let areaID = place.raAreaID, let mark = await self.store.listingMark("ra:\(areaID)") else { continue }
            ids.formUnion(mark.upcoming)
        }
        return ids
    }

    func refreshListings(places: [SceneHomePlace], force: Bool, horizon: Int) async -> Set<String> {
        let today = self.today
        guard let start = today.date(in: .current),
              let horizonEnd = Calendar.current.date(byAdding: .day, value: horizon, to: start)
        else { return [] }
        let end = SceneDay(date: horizonEnd, calendar: .current)
        var ids = Set<String>()
        for place in places {
            guard let areaID = place.raAreaID else { continue }
            let listingKey = "ra:\(areaID)"
            if !force, let mark = await self.store.listingMark(listingKey),
               await self.store.isFresh(mark.fetchedAt, ttl: SceneTTL.cityListings)
            {
                ids.formUnion(mark.upcoming)
                continue
            }
            guard let events = try? await self.residentAdvisor.listings(areaID: areaID, from: today, to: end, fetchedAt: self.now()) else {
                continue
            }
            await self.store.upsert(events)
            await self.store.setListing(listingKey, ids: events.map(\.id))
            ids.formUnion(events.map(\.id))
        }
        return ids
    }

    func residentAdvisorNights(seeds: [SceneSeed], force: Bool) async -> [ScenePossibleMatch] {
        var known: [SceneKnownSlug] = []
        var unknown: [SceneSeed] = []
        for seed in seeds {
            let artist = await self.store.artist(seed.artist.key)
            if let pinned = await self.store.pinnedID(seed.artist.key, source: .residentAdvisor) {
                known.append(SceneKnownSlug(seed: seed, slug: pinned))
            } else if let slug = artist?.raSlug, artist?.confidence != .nameOnly {
                known.append(SceneKnownSlug(seed: seed, slug: slug))
            } else if force || artist?.candidates.contains(where: { $0.source == .residentAdvisor }) != true {
                unknown.append(seed)
            }
        }
        let possible = await self.matchUnknownOnResidentAdvisor(unknown)
        await self.refreshKnownOnResidentAdvisor(known, force: force)
        return possible
    }

    func matchUnknownOnResidentAdvisor(_ unknown: [SceneSeed]) async -> [ScenePossibleMatch] {
        guard !unknown.isEmpty, let hits = try? await self.residentAdvisor.search(terms: unknown.map(\.artist.name)) else { return [] }
        var slugToSeed: [String: SceneSeed] = [:]
        for seed in unknown {
            let exact = (hits[seed.artist.name] ?? []).filter { $0.type == "ARTIST" && SceneIdentity.sameName($0.value, seed.artist.name) }
            guard exact.count == 1, let slug = exact.first?.slug,
                  await !self.store.isRejected(seed.artist.key, source: .residentAdvisor, externalID: slug)
            else { continue }
            slugToSeed[slug] = seed
        }
        let found = await (try? self.residentAdvisor.artistEvents(slugs: Array(slugToSeed.keys), kind: .upcoming)) ?? [:]
        var possible: [ScenePossibleMatch] = []
        for (slug, result) in found.sorted(by: { $0.key < $1.key }) {
            guard let seed = slugToSeed[slug] else { continue }
            if let match = await self.apply(result, slug: slug, to: seed) {
                possible.append(match)
            }
        }
        return possible
    }

    private func apply(_ result: ResidentAdvisorArtistEvents, slug: String, to seed: SceneSeed) async -> ScenePossibleMatch? {
        var artist = await self.store.artist(seed.artist.key) ?? SceneArtist(ref: seed.artist, resolvedAt: .distantPast)
        let decision = SceneIdentityResolver.decideResidentAdvisor(
            seedName: seed.artist.name,
            candidate: SceneRACandidate(name: result.artist.name, bandcamp: result.artist.bandcamp, slug: slug),
            knownBandcamp: seed.artist.bandcampURL,
            linkedSlugs: Set([artist.raSlug].compactMap(\.self))
        )
        let candidate = SceneArtistCandidate(
            source: .residentAdvisor,
            externalID: slug,
            name: result.artist.name,
            detail: result.artist.countryCode,
            url: result.artist.pageURL
        )
        guard case let .accept(confidence) = decision else {
            Self.addCandidate(&artist, candidate)
            await self.store.upsert(artist)
            return ScenePossibleMatch(seed: seed, candidate: candidate, events: Self.attach(result.events, to: result.artist.ref))
        }
        artist.raSlug = slug
        artist.raID = result.artist.id
        artist.confidence = max(artist.confidence, confidence)
        await self.store.upsert(artist)
        let attached = Self.attach(result.events, to: seed.artist.merged(with: result.artist.ref))
        await self.store.upsert(attached)
        await self.store.mark(seed.artist.key, source: .residentAdvisor, upcoming: attached.map(\.id))
        return nil
    }

    func refreshKnownOnResidentAdvisor(_ known: [SceneKnownSlug], force: Bool) async {
        var stale: [SceneKnownSlug] = []
        for entry in known {
            let mark = await self.store.fetchMark(entry.seed.artist.key, source: .residentAdvisor)
            if force {
                stale.append(entry)
            } else if await !self.store.isFresh(mark?.fetchedAt, ttl: SceneTTL.upcomingList) {
                stale.append(entry)
            }
        }
        guard !stale.isEmpty, let found = try? await self.residentAdvisor.artistEvents(slugs: stale.map(\.slug), kind: .upcoming) else { return }
        for entry in stale {
            guard let result = found[entry.slug] else { continue }
            let attached = Self.attach(result.events, to: entry.seed.artist.merged(with: result.artist.ref))
            await self.store.upsert(attached)
            await self.store.mark(entry.seed.artist.key, source: .residentAdvisor, upcoming: attached.map(\.id))
        }
    }
}

struct SceneKnownSlug: Sendable {
    let seed: SceneSeed
    let slug: String
}
