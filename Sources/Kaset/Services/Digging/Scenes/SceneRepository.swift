import Foundation

struct SceneArtistPage: Sendable {
    var artist: SceneArtist
    var upcoming: [SceneEvent]
    var past: [SceneEvent]
    var close: [SceneProximity]
    var sources: Set<SceneSource>
}

struct SceneLabelRosterEntry: Hashable, Sendable, Identifiable {
    let name: String
    let releases: Int
    let latestYear: Int?

    var id: String {
        SceneIdentity.key(for: self.name)
    }
}

struct SceneLabelPage: Sendable {
    var label: SceneLabelRef
    var discogs: DiscogsSceneLabel?
    var releases: [DiscogsSceneRelease]
    var roster: [SceneLabelRosterEntry]
    var showcases: [SceneEvent]
}

struct SceneEventPage: Sendable {
    var event: SceneEvent
    var edition: SceneFestivalEdition
    var otherEditions: [SceneEvent]
    var suggestions: [SceneProximity]
    var alsoOnLineup: [SceneArtistRef]
}

struct SceneEventList: Sendable {
    var title: String
    var upcoming: [SceneEvent]
    var past: [SceneEvent]
    var topArtists: [SceneArtistRef]
    var website: URL?
    var sourceURL: URL?
}

struct ScenePossibleMatch: Hashable, Sendable, Identifiable {
    let seed: SceneSeed
    let candidate: SceneArtistCandidate
    let events: [SceneEvent]

    var id: String {
        "\(self.seed.id)|\(self.candidate.id)"
    }
}

struct SceneNextNightsResult: Sendable {
    var plan: NextNightsPlan
    var possible: [ScenePossibleMatch]
    var sourcesSearched: [SceneSource]
    var seeds: [SceneSeed]
    var raRefused: Bool
}

struct SceneSearchResults: Sendable {
    var artists: [SceneArtistCandidate] = []
    var labels: [SceneLabelRef] = []
    var promoters: [ScenePromoter] = []
    var venues: [SceneVenue] = []

    var isEmpty: Bool {
        self.artists.isEmpty && self.labels.isEmpty && self.promoters.isEmpty && self.venues.isEmpty
    }
}

struct SceneRepository: Sendable {
    static let shared = SceneRepository(
        store: .shared,
        musicBrainz: .shared,
        residentAdvisor: .shared,
        discogs: .shared,
        bandcamp: BandcampCatalog.shared
    )

    static let detailBudget = 12
    static let bandcampShowBudget = 20
    static let musicBrainzResolveBudget = 10
    static let similarShowBudget = 6
    static let rosterLookupBudget = 6
    static let labelmateLabelBudget = 2

    let store: SceneStore
    let musicBrainz: MusicBrainzClient
    let residentAdvisor: ResidentAdvisorClient
    let discogs: DiscogsClient
    let bandcamp: BandcampCatalog
    var now: @Sendable () -> Date = { Date() }

    var today: SceneDay {
        SceneDay(date: self.now(), calendar: .current)
    }

    var sources: Set<SceneSource> {
        var sources = SceneSettings.enabledSources
        if !self.residentAdvisor.isAvailable {
            sources.remove(.residentAdvisor)
        }
        return sources
    }

    func discogsToken() async -> String? {
        guard SceneSettings.isDiscogsEnabled else { return nil }
        return await MainActor.run { DiscogsTokenStore.shared.token }
    }

    func artistPage(_ ref: SceneArtistRef, force: Bool = false, enrich: Bool = true) async -> SceneArtistPage {
        let artist = await self.resolve(ref, force: force)
        await self.store.noteRecent(artist.ref)
        let events = await self.artistEvents(artist, force: force, enrich: enrich)
        return await self.page(for: artist, events: events)
    }

    func cachedArtistPage(_ ref: SceneArtistRef) async -> SceneArtistPage? {
        let cached = await self.store.artist(ref.key)
        let events = await self.store.events(featuring: ref.key)
        guard cached != nil || !events.isEmpty else { return nil }
        return await self.page(for: cached ?? SceneArtist(ref: ref, resolvedAt: .distantPast), events: events)
    }

    func enrichedArtistPage(_ artist: SceneArtist) async -> SceneArtistPage {
        await self.enrich(featuring: artist.id)
        return await self.page(for: artist, events: self.store.events(featuring: artist.id))
    }

    private func page(for artist: SceneArtist, events: [SceneEvent]) async -> SceneArtistPage {
        let today = self.today
        let upcoming = SceneEventMerger.dedupe(events.filter { $0.isUpcoming(today: today) }).sorted { ($0.day ?? today) < ($1.day ?? today) }
        let past = SceneEventMerger.dedupe(events.filter { !$0.isUpcoming(today: today) }).sorted { ($0.day ?? today) > ($1.day ?? today) }
        let close = await self.closeInScene(artist)
        return SceneArtistPage(artist: artist, upcoming: upcoming, past: past, close: close, sources: self.sources)
    }

    func artistEvents(_ artist: SceneArtist, force: Bool = false, enrich: Bool = true) async -> [SceneEvent] {
        let sources = self.sources
        let key = artist.id
        let ref = artist.ref
        let today = self.today
        if sources.contains(.musicBrainz), let mbid = artist.mbid {
            let mark = await self.store.fetchMark(key, source: .musicBrainz)
            let isFresh = await self.store.isFresh(mark?.fetchedAt, ttl: SceneTTL.musicBrainz)
            if force || !isFresh, let events = try? await self.musicBrainz.events(artistMBID: mbid, fetchedAt: self.now()) {
                let attached = Self.attach(events, to: ref)
                await self.store.upsert(attached)
                await self.store.mark(
                    key,
                    source: .musicBrainz,
                    upcoming: attached.filter { $0.isUpcoming(today: today) }.map(\.id),
                    past: attached.filter { !$0.isUpcoming(today: today) }.map(\.id)
                )
            }
        }
        if sources.contains(.residentAdvisor), let slug = artist.raSlug {
            let mark = await self.store.fetchMark(key, source: .residentAdvisor)
            let upcomingFresh = await self.store.isFresh(mark?.fetchedAt, ttl: SceneTTL.upcomingList)
            let pastFresh = await self.store.isFresh(mark?.fetchedAt, ttl: SceneTTL.past) && !(mark?.past.isEmpty ?? true)
            var upcomingIDs = mark?.upcoming
            var pastIDs = mark?.past
            if force || !upcomingFresh, let result = try? await self.residentAdvisor.artistEvents(slugs: [slug], kind: .upcoming)[slug] {
                let attached = Self.attach(result.events, to: ref.merged(with: result.artist.ref))
                await self.store.upsert(attached)
                upcomingIDs = attached.map(\.id)
            }
            if force || !pastFresh, let result = try? await self.residentAdvisor.artistEvents(slugs: [slug], kind: .past, limit: 50)[slug] {
                let attached = Self.attach(result.events, to: ref.merged(with: result.artist.ref))
                await self.store.upsert(attached)
                pastIDs = attached.map(\.id)
            }
            await self.store.mark(key, source: .residentAdvisor, upcoming: upcomingIDs, past: pastIDs)
        }
        if sources.contains(.bandcamp), let bandcampURL = artist.bandcampURL {
            let mark = await self.store.fetchMark(key, source: .bandcamp)
            let isFresh = await self.store.isFresh(mark?.fetchedAt, ttl: SceneTTL.bandcampShows)
            if force || !isFresh, let events = await self.bandcampShows(for: ref, url: bandcampURL, bandID: nil) {
                await self.store.upsert(events)
                await self.store.mark(key, source: .bandcamp, upcoming: events.map(\.id), past: [])
            }
        }
        if enrich {
            await self.enrich(featuring: key)
        }
        return await self.store.events(featuring: key)
    }

    func bandcampShows(for ref: SceneArtistRef, url: URL, bandID: Int64?) async -> [SceneEvent]? {
        let root = BandcampClient.bandRoot(of: url)
        if let bandID, let details = try? await self.bandcamp.band(bandID, maxAge: SceneTTL.bandcampShows), let shows = details.shows {
            return BandcampShowsParser.events(from: shows, artist: ref.merged(with: SceneArtistRef(name: ref.name, bandcampURL: root)), pageURL: root, fetchedAt: self.now())
        }
        guard let html = try? await self.bandcamp.client.getHTML(root) else { return nil }
        let shows = BandcampShowsParser.shows(html: html, today: self.today)
        return BandcampShowsParser.events(from: shows, artist: ref.merged(with: SceneArtistRef(name: ref.name, bandcampURL: root)), pageURL: root, fetchedAt: self.now())
    }

    func enrich(featuring key: String) async {
        let sources = self.sources
        let events = await self.store.events(featuring: key)
        let today = self.today
        let targets = events.filter { event in
            !event.hasFullLineup && (event.id.hasPrefix("ra:") ? sources.contains(.residentAdvisor) : event.id.hasPrefix("mb:") && sources.contains(.musicBrainz))
        }.sorted { lhs, rhs in
            if lhs.isFestival != rhs.isFestival {
                return !lhs.isFestival
            }
            return (lhs.day ?? today) > (rhs.day ?? today)
        }
        for event in targets.prefix(Self.detailBudget) {
            _ = await self.fetchDetail(event.id)
        }
    }

    @discardableResult
    func fetchDetail(_ id: String) async -> SceneEvent? {
        let fetchedAt = self.now()
        var detail: SceneEvent?
        if id.hasPrefix("ra:"), self.sources.contains(.residentAdvisor) {
            detail = try? await self.residentAdvisor.event(id: String(id.dropFirst(3)), fetchedAt: fetchedAt)
        } else if id.hasPrefix("mb:"), self.sources.contains(.musicBrainz) {
            detail = try? await self.musicBrainz.event(id: String(id.dropFirst(3)), fetchedAt: fetchedAt)
        }
        guard var detail else { return await self.store.event(id) }
        detail.hasFullLineup = true
        await self.store.upsert([detail])
        return await self.store.event(id)
    }

    func eventPage(_ id: String, origin: SceneArtistRef?, force: Bool = false) async -> SceneEventPage? {
        var event = await self.store.event(id)
        let today = self.today
        let ttl = (event?.isUpcoming(today: today) ?? true) ? SceneTTL.upcomingDetail : SceneTTL.past
        let detailFresh = await self.store.isFresh(event?.fetchedAt, ttl: ttl)
        if force || event == nil || !(event?.hasFullLineup ?? false) || !detailFresh {
            event = await self.fetchDetail(id) ?? event
        }
        guard let event else { return nil }
        var lookup: [String: SceneEvent] = [:]
        var budget = Self.detailBudget * 2
        var queue = event.childIDs
        while let childID = queue.first, budget > 0 {
            queue.removeFirst()
            var child = await self.store.event(childID)
            if child == nil || !(child?.hasFullLineup ?? false) {
                budget -= 1
                child = await self.fetchDetail(childID) ?? child
            }
            if let child {
                lookup[childID] = child
                queue += child.childIDs.filter { lookup[$0] == nil }
            }
        }
        let edition = SceneLineupBuilder.edition(for: event, lookup: lookup)
        let others = await self.otherEditions(of: event)
        let seeds = await self.knownSeedRefs() + [origin].compactMap(\.self)
        let contexts = await self.allContexts()
        var flattened = event
        if flattened.lineup.isEmpty {
            flattened.lineup = edition.days.flatMap { $0.stages.flatMap(\.slots) }
        }
        let suggestions = SceneProximityEngine.lineupSuggestions(
            event: flattened,
            seeds: seeds,
            contexts: contexts,
            hideOmnipresent: SceneSettings.hideOmnipresent
        )
        return SceneEventPage(
            event: event,
            edition: edition,
            otherEditions: others,
            suggestions: suggestions.ranked,
            alsoOnLineup: suggestions.alsoOnLineup
        )
    }

    func otherEditions(of event: SceneEvent) async -> [SceneEvent] {
        guard event.isFestival else { return [] }
        if let promoter = event.promoters.first(where: \.isFestival) ?? event.promoters.first, promoter.id.hasPrefix("ra:"),
           self.sources.contains(.residentAdvisor),
           let list = try? await self.residentAdvisor.promoter(id: String(promoter.id.dropFirst(3)), fetchedAt: self.now())
        {
            let editions = (list.upcoming + list.past).filter { $0.id != event.id && $0.isFestival }
            await self.store.upsert(editions)
            return editions.sorted { ($0.day ?? self.today) > ($1.day ?? self.today) }
        }
        let series = SceneProximityEngine.seriesName(event.parentTitle ?? event.title)
        guard !series.isEmpty else { return [] }
        let all = await self.store.allEvents()
        return all.filter { other in
            other.id != event.id && other.isFestival && other.parentID == nil && other.stageName == nil
                && SceneProximityEngine.seriesName(other.title) == series
        }.sorted { ($0.day ?? self.today) > ($1.day ?? self.today) }
    }

    func knownSeedRefs() async -> [SceneArtistRef] {
        await self.store.seeds().seeds.map(\.artist)
    }

    func allContexts() async -> [SceneContext] {
        let events = await self.store.allEvents()
        var contexts = events.flatMap(SceneProximityEngine.contexts(from:))
        contexts += await self.labelContexts()
        return contexts
    }

    func labelContexts() async -> [SceneContext] {
        let releases = await self.store.knownArtistReleases()
        var labels: [SceneLabelRef: [SceneArtistRef]] = [:]
        for (discogsID, rows) in releases {
            guard let artist = await self.store.discogsArtist(discogsID) else { continue }
            let ref = SceneArtistRef(name: artist.name, discogsID: discogsID)
            let names = Set(rows.filter { $0.role == nil || $0.role == "Main" }.flatMap(\.labels).filter { !DiscogsSceneParser.isVarious($0) })
            for name in names {
                labels[SceneLabelRef(name: name), default: []].append(ref)
            }
        }
        return SceneProximityEngine.labelContexts(labels: labels)
    }

    func closeInScene(_ artist: SceneArtist) async -> [SceneProximity] {
        var contexts = await self.allContexts()
        if !artist.related.isEmpty {
            contexts += SceneProximityEngine.relatedContexts(
                subject: artist.ref,
                related: artist.related,
                source: .residentAdvisor,
                url: artist.raSlug.flatMap { URL(string: "https://ra.co/dj/\($0)") }
            )
        }
        return SceneProximityEngine.rank(seeds: [artist.ref], contexts: contexts, hideOmnipresent: SceneSettings.hideOmnipresent)
    }

    func venueList(_ venue: SceneVenue) async -> SceneEventList {
        let today = self.today
        if let raID = venue.raID, self.sources.contains(.residentAdvisor),
           let list = try? await self.residentAdvisor.venue(id: raID, fetchedAt: self.now())
        {
            await self.store.upsert(list.upcoming + list.past)
            return SceneEventList(
                title: list.venue?.name ?? venue.name,
                upcoming: list.upcoming,
                past: list.past,
                topArtists: list.topArtists,
                website: nil,
                sourceURL: URL(string: "https://ra.co/clubs/\(raID)")
            )
        }
        let events = await self.store.allEvents().filter { event in
            guard let other = event.venue else { return false }
            return other.key == venue.key || (SceneIdentity.sameName(other.name, venue.name)
                && SceneIdentity.normalize(other.city ?? "") == SceneIdentity.normalize(venue.city ?? ""))
        }
        return Self.list(title: venue.name, events: events, today: today)
    }

    func promoterList(_ promoter: ScenePromoter) async -> SceneEventList {
        let today = self.today
        if promoter.id.hasPrefix("ra:"), self.sources.contains(.residentAdvisor),
           let list = try? await self.residentAdvisor.promoter(id: String(promoter.id.dropFirst(3)), fetchedAt: self.now())
        {
            await self.store.upsert(list.upcoming + list.past)
            return SceneEventList(
                title: list.promoter?.name ?? promoter.name,
                upcoming: list.upcoming,
                past: list.past,
                topArtists: [],
                website: list.website,
                sourceURL: promoter.url
            )
        }
        let events = await self.store.allEvents().filter { $0.promoters.contains { $0.id == promoter.id } }
        return Self.list(title: promoter.name, events: events, today: today)
    }

    static func list(title: String, events: [SceneEvent], today: SceneDay) -> SceneEventList {
        let deduped = SceneEventMerger.dedupe(events)
        return SceneEventList(
            title: title,
            upcoming: deduped.filter { $0.isUpcoming(today: today) }.sorted { ($0.day ?? today) < ($1.day ?? today) },
            past: deduped.filter { !$0.isUpcoming(today: today) }.sorted { ($0.day ?? today) > ($1.day ?? today) },
            topArtists: [],
            website: nil,
            sourceURL: nil
        )
    }

    func search(_ query: String) async -> SceneSearchResults {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return SceneSearchResults() }
        var results = SceneSearchResults()
        let sources = self.sources
        if sources.contains(.residentAdvisor), let hits = try? await self.residentAdvisor.search(terms: [trimmed])[trimmed] {
            for hit in hits {
                switch hit.type {
                case "ARTIST":
                    if let slug = hit.slug {
                        results.artists.append(SceneArtistCandidate(
                            source: .residentAdvisor,
                            externalID: slug,
                            name: hit.value,
                            detail: hit.countryCode,
                            url: URL(string: "https://ra.co/dj/\(slug)")
                        ))
                    }
                case "PROMOTER":
                    results.promoters.append(ScenePromoter(
                        id: "ra:\(hit.id)",
                        name: hit.value,
                        isFestival: false,
                        source: .residentAdvisor,
                        url: URL(string: "https://ra.co/promoters/\(hit.id)")
                    ))
                case "CLUB":
                    results.venues.append(SceneVenue(name: hit.value, city: hit.areaName, raID: hit.id))
                default:
                    break
                }
            }
        }
        if sources.contains(.musicBrainz), let candidates = try? await self.musicBrainz.searchArtists(name: trimmed, limit: 8) {
            for candidate in candidates where !results.artists.contains(where: { SceneIdentity.sameName($0.name, candidate.name) && $0.source == .musicBrainz }) {
                results.artists.append(SceneArtistCandidate(
                    source: .musicBrainz,
                    externalID: candidate.mbid,
                    name: candidate.name,
                    detail: [candidate.disambiguation, candidate.countryCode].compactMap(\.self).joined(separator: " · "),
                    url: URL(string: "https://musicbrainz.org/artist/\(candidate.mbid)")
                ))
            }
        }
        if let token = await self.discogsToken(), let hits = try? await self.discogs.sceneSearch(trimmed, type: "label", token: token, perPage: 8) {
            results.labels = hits.map { SceneLabelRef(name: DiscogsSceneParser.cleanName($0.title), discogsID: $0.id) }
        }
        return results
    }

    func confirm(_ candidate: SceneArtistCandidate, for artistKey: String) async {
        await self.store.pin(artistKey, source: candidate.source, externalID: candidate.externalID)
        if var artist = await self.store.artist(artistKey) {
            artist.resolvedAt = .distantPast
            await self.store.upsert(artist)
        }
    }

    func reject(_ candidate: SceneArtistCandidate, for artistKey: String) async {
        await self.store.reject(artistKey, source: candidate.source, externalID: candidate.externalID)
    }

    func areas(matching term: String) async -> [SceneHomePlace] {
        guard self.sources.contains(.residentAdvisor) else { return [] }
        return await (try? self.residentAdvisor.areas(matching: term)) ?? []
    }

    static func attach(_ events: [SceneEvent], to ref: SceneArtistRef) -> [SceneEvent] {
        events.map { event in
            var event = event
            if !event.lineupKeys.contains(ref.key) {
                event.lineup.append(SceneSlot(artist: ref, order: event.lineup.count))
            }
            return event
        }
    }

    static func addCandidate(_ artist: inout SceneArtist, _ candidate: SceneArtistCandidate) {
        guard !artist.candidates.contains(where: { $0.id == candidate.id }) else { return }
        artist.candidates.append(candidate)
    }

    static func addAlias(_ artist: inout SceneArtist, _ alias: SceneAlias) {
        guard !SceneIdentity.sameName(alias.name, artist.name), !artist.aliases.contains(where: { $0.id == alias.id }) else { return }
        artist.aliases.append(alias)
    }

    static func addLink(_ artist: inout SceneArtist, _ title: String, _ url: URL?) {
        guard let url, !artist.links.contains(where: { $0.url == url }) else { return }
        artist.links.append(SceneLink(title: title, url: url))
    }
}

extension SceneConfidence: Comparable {
    private var rank: Int {
        switch self {
        case .nameOnly: 0
        case .corroborated: 1
        case .linked: 2
        case .pinned: 3
        }
    }

    static func < (lhs: SceneConfidence, rhs: SceneConfidence) -> Bool {
        lhs.rank < rhs.rank
    }
}
