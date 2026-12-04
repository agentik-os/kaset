import Foundation
import Testing
@testable import Kaset

private func slot(_ name: String, order: Int, stage: String? = nil, start: String? = nil, group: Int? = nil, live: Bool = false) -> SceneSlot {
    SceneSlot(artist: SceneArtistRef(name: name), stage: stage, start: start, isLive: live, b2bGroup: group, order: order)
}

private func event(
    _ id: String,
    title: String = "Night",
    day: SceneDay = SceneDay(year: 2026, month: 5, day: 1),
    lineup: [String],
    festival: Bool = false,
    promoter: String? = nil,
    venue: SceneVenue = SceneVenue(name: "Club", city: "Berlin", countryCode: "DE"),
    source: SceneSource = .residentAdvisor,
    stage: String? = nil
) -> SceneEvent {
    SceneEvent(
        id: id,
        title: title,
        day: day,
        datePrecision: .localDay,
        venue: venue,
        promoters: promoter.map { [ScenePromoter(id: $0, name: $0, isFestival: festival, source: source, url: nil)] } ?? [],
        isFestival: festival,
        lineup: lineup.enumerated().map { slot($1, order: $0, stage: stage) },
        hasFullLineup: true,
        artistCount: lineup.count,
        sources: [SceneSourceRecord(source: source, url: nil, fetchedAt: Date(timeIntervalSince1970: 0))]
    )
}

@Suite("Scene proximity engine")
struct SceneProximityEngineTests {
    @Test("Size factor follows 1 / (1 + ln(n − 1))")
    func sizeFactor() {
        #expect(abs(SceneProximityEngine.sizeFactor(2) - 1.0) < 0.001)
        #expect(abs(SceneProximityEngine.sizeFactor(6) - 0.383) < 0.001)
        #expect(abs(SceneProximityEngine.sizeFactor(16) - 0.270) < 0.001)
        #expect(abs(SceneProximityEngine.sizeFactor(200) - 0.159) < 0.001)
    }

    @Test("Contexts from the same promoter count once, at their best weight")
    func independence() {
        let first = event("ra:1", lineup: ["Seed", "Close"], promoter: "ra:p1")
        let second = event("ra:2", day: SceneDay(year: 2026, month: 6, day: 1), lineup: ["Seed", "Close", "A", "B", "C"], promoter: "ra:p1")
        let contexts = [first, second].flatMap(SceneProximityEngine.contexts(from:))
        let results = SceneProximityEngine.rank(
            seeds: [SceneArtistRef(name: "Seed")],
            contexts: contexts,
            hideOmnipresent: false
        )
        #expect(results.isEmpty)
        let third = event("ra:3", lineup: ["Seed", "Close"], promoter: "ra:p2")
        let more = (contexts + SceneProximityEngine.contexts(from: third))
        let ranked = SceneProximityEngine.rank(seeds: [SceneArtistRef(name: "Seed")], contexts: more, hideOmnipresent: false)
        let close = ranked.first { $0.candidate.name == "Close" }
        #expect(close?.independentContexts == 2)
    }

    @Test("One festival context is not enough, one B2B is")
    func threshold() {
        let festival = event("mb:f", lineup: ["Seed", "Other"] + (0 ..< 40).map { "F\($0)" }, festival: true)
        let none = SceneProximityEngine.rank(
            seeds: [SceneArtistRef(name: "Seed")],
            contexts: SceneProximityEngine.contexts(from: festival),
            hideOmnipresent: false
        )
        #expect(none.isEmpty)
        var b2b = event("ra:b", lineup: [], promoter: "ra:x")
        b2b.lineup = [slot("Seed", order: 0, group: 1), slot("Partner", order: 1, group: 1), slot("Third", order: 2)]
        let ranked = SceneProximityEngine.rank(
            seeds: [SceneArtistRef(name: "Seed")],
            contexts: SceneProximityEngine.contexts(from: b2b),
            hideOmnipresent: false
        )
        #expect(ranked.map(\.candidate.name) == ["Partner"])
        #expect(SceneProximityEngine.reason(for: ranked[0]).hasPrefix("B2B with Seed at Night"))
    }

    @Test("An omnipresent headliner ranks below a niche artist with precise contexts")
    func omnipresence() {
        var events: [SceneEvent] = []
        for index in 0 ..< 3 {
            events.append(event(
                "ra:n\(index)",
                day: SceneDay(year: 2026, month: index + 1, day: 2),
                lineup: ["Seed", "Niche", "X\(index)"],
                promoter: "ra:np\(index)"
            ))
        }
        for index in 0 ..< 3 {
            events.append(event(
                "mb:f\(index)",
                title: "Festival \(index) 2026",
                lineup: ["Seed", "Headliner"] + (0 ..< 30).map { "Filler\(index)-\($0)" },
                festival: true,
                promoter: "fest\(index)"
            ))
        }
        for index in 0 ..< 30 {
            events.append(event(
                "mb:h\(index)",
                title: "Big \(index) 2025",
                lineup: ["Headliner"] + (0 ..< 30).map { "Other\(index)-\($0)" },
                festival: true,
                promoter: "big\(index)"
            ))
        }
        let contexts = events.flatMap(SceneProximityEngine.contexts(from:))
        let ranked = SceneProximityEngine.rank(seeds: [SceneArtistRef(name: "Seed")], contexts: contexts, hideOmnipresent: false)
        let names = ranked.map(\.candidate.name)
        let niche = names.firstIndex(of: "Niche")
        let headliner = names.firstIndex(of: "Headliner")
        #expect(niche != nil)
        if let niche, let headliner {
            #expect(niche < headliner)
        }
    }

    @Test("Reason text is deterministic")
    func deterministicReason() {
        var night = event("ra:1", title: "FOLD", day: SceneDay(year: 2026, month: 12, day: 12), lineup: [])
        night.lineup = [slot("Ben UFO", order: 0, group: 3), slot("Jane Fitz", order: 1, group: 3)]
        let contexts = SceneProximityEngine.contexts(from: night)
        let first = SceneProximityEngine.rank(seeds: [SceneArtistRef(name: "Ben UFO")], contexts: contexts, hideOmnipresent: true)
        let second = SceneProximityEngine.rank(seeds: [SceneArtistRef(name: "Ben UFO")], contexts: contexts.reversed(), hideOmnipresent: true)
        #expect(first.map(SceneProximityEngine.reason(for:)) == second.map(SceneProximityEngine.reason(for:)))
    }

    @Test("Stage times create adjacent-slot contexts")
    func adjacentSlots() {
        var stage = event("mb:s", lineup: [], festival: false)
        stage.lineup = [
            slot("A", order: 0, stage: "Room 1", start: "23:00"),
            slot("B", order: 1, stage: "Room 1", start: "01:00"),
            slot("C", order: 2, stage: "Room 2", start: "23:00"),
        ]
        let kinds = SceneProximityEngine.contexts(from: stage).map(\.kind)
        #expect(kinds.contains(.adjacentSlot))
        #expect(kinds.contains(.sameRoomNight))
    }

    @Test("Lineup suggestions separate ranked artists from the rest of the bill")
    func lineupSuggestions() {
        let current = event("ra:now", lineup: ["Seed", "Friend", "Stranger"], promoter: "ra:now")
        var b2b = event("ra:old", lineup: [], promoter: "ra:old")
        b2b.lineup = [slot("Seed", order: 0, group: 1), slot("Friend", order: 1, group: 1)]
        let suggestions = SceneProximityEngine.lineupSuggestions(
            event: current,
            seeds: [SceneArtistRef(name: "Seed")],
            contexts: SceneProximityEngine.contexts(from: b2b),
            hideOmnipresent: true
        )
        #expect(suggestions.ranked.map(\.candidate.name) == ["Friend"])
        #expect(suggestions.alsoOnLineup.map(\.name) == ["Stranger"])
    }

    @Test("Unlinked line-up names are never suggested or linked")
    func unlinkedNamesStayUnlinked() {
        var current = event("ra:now", lineup: ["Seed", "Friend"], promoter: "ra:now")
        current.lineup.append(SceneSlot(unlinkedName: "Mystery Guest", order: 2))
        var b2b = event("ra:old", lineup: [], promoter: "ra:old")
        b2b.lineup = [slot("Seed", order: 0, group: 1), slot("Mystery Guest", order: 1, group: 1)]
        let suggestions = SceneProximityEngine.lineupSuggestions(
            event: current,
            seeds: [SceneArtistRef(name: "Seed")],
            contexts: SceneProximityEngine.contexts(from: b2b),
            hideOmnipresent: true
        )
        #expect(!suggestions.ranked.contains { $0.candidate.name == "Mystery Guest" })
        #expect(!suggestions.alsoOnLineup.contains { $0.name == "Mystery Guest" })
    }
}

@Suite("Scene event merging")
struct SceneEventMergerTests {
    @Test("Same day ±1 at the same venue merges across sources and keeps both badges")
    func dedupe() {
        let ra = event("ra:1", day: SceneDay(year: 2026, month: 12, day: 12), lineup: ["A", "B"], venue: SceneVenue(name: "FOLD", city: "London"))
        let bc = event(
            "sk:9",
            day: SceneDay(year: 2026, month: 12, day: 13),
            lineup: ["C"],
            venue: SceneVenue(name: "Fold", city: "London"),
            source: .bandcamp
        )
        let merged = SceneEventMerger.dedupe([bc, ra])
        #expect(merged.count == 1)
        #expect(merged[0].id == "ra:1")
        #expect(Set(merged[0].sources.map(\.source)) == [.residentAdvisor, .bandcamp])
        #expect(merged[0].lineupKeys == ["a", "b", "c"])
    }

    @Test("Coordinates under 300 m count as the same place")
    func coordinates() {
        let lhs = event("ra:1", lineup: ["A"], venue: SceneVenue(name: "Berghain", city: "Berlin", latitude: 52.5112, longitude: 13.4433))
        let rhs = event("mb:2", lineup: ["B"], venue: SceneVenue(name: "Berghain / Panorama Bar", latitude: 52.5110, longitude: 13.4430))
        let far = event("mb:3", lineup: ["B"], venue: SceneVenue(name: "Berghain", latitude: 52.53, longitude: 13.40))
        #expect(SceneEventMerger.isSameEvent(lhs, rhs))
        #expect(!SceneEventMerger.isSameEvent(lhs, far))
    }
}

@Suite("Scene identity")
struct SceneIdentityTests {
    @Test("Normalization drops YouTube topics, Discogs numbers and diacritics")
    func normalization() {
        #expect(SceneIdentity.normalize("Bjørk - Topic") == SceneIdentity.normalize("bjørk"))
        #expect(SceneIdentity.normalize("Shed (8)") == "shed")
        #expect(SceneIdentity.normalize("Âme") == "ame")
        #expect(SceneIdentity.normalize("Floating Points & Friends") == SceneIdentity.normalize("floating points and friends"))
    }

    @Test("Locations split into city and country code")
    func locations() {
        #expect(SceneIdentity.split(location: "Berlin, Germany") == ("Berlin", "DE"))
        #expect(SceneIdentity.split(location: "Roswell, NM") == ("Roswell", "US"))
        #expect(SceneIdentity.split(location: "London, UK") == ("London", "GB"))
        #expect(SceneIdentity.countryCode(fromRA: "UK") == "GB")
    }

    @Test("A name-only MusicBrainz match is never accepted on its own")
    func nameOnly() {
        let candidates = [
            SceneMusicBrainzCandidate(mbid: "1", name: "Shed", score: 100, countryCode: "DE", disambiguation: nil),
            SceneMusicBrainzCandidate(mbid: "2", name: "Shed", score: 90, countryCode: "GB", disambiguation: nil),
        ]
        #expect(SceneIdentityResolver.decideMusicBrainz(seedName: "Shed", candidates: candidates, knownCountryCode: nil).decision == .ambiguous)
        let corroborated = SceneIdentityResolver.decideMusicBrainz(
            seedName: "Shed",
            candidates: candidates,
            knownCountryCode: nil,
            linkedURLs: ["2": ["https://shed.bandcamp.com/"]],
            knownURLs: ["https://shed.bandcamp.com"]
        )
        #expect(corroborated.candidate?.mbid == "2")
        #expect(corroborated.decision == .accept(.corroborated))
    }

    @Test("Resident Advisor and Discogs need a Bandcamp corroboration")
    func corroboration() {
        let bandcamp = URL(string: "https://nowtmusicberlin.bandcamp.com")
        #expect(SceneIdentityResolver.decideResidentAdvisor(
            seedName: "Shed",
            candidate: SceneRACandidate(name: "Shed", bandcamp: "https://nowtmusicberlin.bandcamp.com/", slug: "shed"),
            knownBandcamp: bandcamp,
            linkedSlugs: []
        ) == .accept(.corroborated))
        #expect(SceneIdentityResolver.decideResidentAdvisor(
            seedName: "Shed",
            candidate: SceneRACandidate(name: "Shed", bandcamp: nil, slug: "shed"),
            knownBandcamp: nil,
            linkedSlugs: []
        ) == .ambiguous)
        #expect(SceneIdentityResolver.decideDiscogs(
            seedName: "Shed",
            artistName: "Shed",
            artistURLs: ["http://nowtmusicberlin.bandcamp.com"],
            knownBandcamp: bandcamp,
            nameVariations: []
        ) == .accept(.corroborated))
        #expect(SceneIdentityResolver.raSlug(fromURL: "https://ra.co/dj/benufo") == "benufo")
        #expect(SceneIdentityResolver.discogsArtistID(fromURL: "https://www.discogs.com/artist/97364-Shed") == 97364)
        #expect(SceneIdentityResolver.discogsArtistID(fromURL: "https://www.discogs.com/artist/Shed") == nil)
    }
}

@Suite("Next nights planner")
struct NextNightsPlannerTests {
    private static let today = SceneDay(year: 2026, month: 12, day: 3)

    private static func seed(_ name: String, _ origin: SceneSeedOrigin) -> SceneSeed {
        SceneSeed(artist: SceneArtistRef(name: name), origin: origin, weight: origin.weight)
    }

    @Test("My cities matches by name or radius; my countries by code")
    func scope() {
        let berlin = event("ra:1", day: SceneDay(year: 2026, month: 12, day: 5), lineup: ["A"], venue: SceneVenue(name: "X", city: "Berlin", countryCode: "DE"))
        let potsdam = event(
            "ra:2",
            day: SceneDay(year: 2026, month: 12, day: 6),
            lineup: ["A"],
            venue: SceneVenue(name: "Y", city: "Potsdam", countryCode: "DE", latitude: 52.39, longitude: 13.06)
        )
        let paris = event("ra:3", day: SceneDay(year: 2026, month: 12, day: 7), lineup: ["A"], venue: SceneVenue(name: "Z", city: "Paris", countryCode: "FR"))
        let places = [SceneHomePlace(name: "Berlin", countryCode: "DE", latitude: 52.52, longitude: 13.40)]
        #expect(NextNightsPlanner.isInScope(berlin, places: places, scope: .myCities, radiusKm: 50))
        #expect(NextNightsPlanner.isInScope(potsdam, places: places, scope: .myCities, radiusKm: 50))
        #expect(!NextNightsPlanner.isInScope(potsdam, places: places, scope: .myCities, radiusKm: 10))
        #expect(!NextNightsPlanner.isInScope(paris, places: places, scope: .myCities, radiusKm: 50))
        #expect(NextNightsPlanner.isInScope(potsdam, places: places, scope: .myCountries, radiusKm: 1))
        #expect(!NextNightsPlanner.isInScope(paris, places: places, scope: .myCountries, radiusKm: 1))
        #expect(NextNightsPlanner.isInScope(paris, places: [], scope: .myCities, radiusKm: 1))
    }

    @Test("Horizon, seed weights and festivals")
    func ranking() {
        let soon = event("ra:1", day: SceneDay(year: 2026, month: 12, day: 5), lineup: ["Wish", "Other"], venue: SceneVenue(name: "A", city: "Berlin"))
        let same = event("ra:2", day: SceneDay(year: 2026, month: 12, day: 5), lineup: ["Follow", "Library"], venue: SceneVenue(name: "B", city: "Berlin"))
        let late = event("ra:3", day: SceneDay(year: 2027, month: 6, day: 1), lineup: ["Follow"], venue: SceneVenue(name: "C", city: "Berlin"))
        let past = event("ra:4", day: SceneDay(year: 2026, month: 11, day: 1), lineup: ["Follow"], venue: SceneVenue(name: "D", city: "Berlin"))
        let fest = event("ra:5", day: SceneDay(year: 2026, month: 12, day: 20), lineup: ["Follow"], festival: true, venue: SceneVenue(name: "E", city: "Berlin"))
        let seeds = [Self.seed("Wish", .bandcampWishlist), Self.seed("Follow", .bandcampFollowing), Self.seed("Library", .ytmLibrary)]
        let marked: Set = ["ra:1", "ra:2", "ra:3", "ra:4", "ra:5"]
        let plan = NextNightsPlanner.matches(
            events: [soon, same, late, past, fest],
            seeds: seeds,
            query: NextNightsQuery(
                places: [],
                scope: .anywhere,
                radiusKm: 50,
                today: Self.today,
                horizonDays: 60,
                identities: Dictionary(uniqueKeysWithValues: seeds.map {
                    ($0.artist.key, NextNightsSeedIdentity(ref: $0.artist, markedEventIDs: marked))
                })
            )
        )
        #expect(plan.nights.map(\.event.id) == ["ra:2", "ra:1"])
        #expect(plan.festivals.map(\.event.id) == ["ra:5"])
        #expect(plan.nights[0].seeds.count == 2)
        #expect(plan.nights[0].reason.contains("Follow (you follow on Bandcamp)"))
    }

    private static func raEvent(_ id: String, slug: String?, name: String = "Shed") -> SceneEvent {
        var night = event(id, day: SceneDay(year: 2026, month: 12, day: 5), lineup: [], venue: SceneVenue(name: "Club", city: "Paris", countryCode: "FR"))
        night.lineup = [
            SceneSlot(artist: SceneArtistRef(name: name, raSlug: slug), order: 0),
            SceneSlot(artist: SceneArtistRef(name: "Other", raSlug: "other"), order: 1),
        ]
        return night
    }

    private static func query(_ identities: [String: NextNightsSeedIdentity]) -> NextNightsQuery {
        NextNightsQuery(
            places: [SceneHomePlace(name: "Paris", countryCode: "FR")],
            scope: .myCities,
            radiusKm: 50,
            today: self.today,
            horizonDays: 60,
            cityListingIDs: ["ra:listing"],
            identities: identities
        )
    }

    @Test("A rejected Resident Advisor slug in a city listing never feeds Next nights")
    func rejectedNamesake() {
        let seed = Self.seed("Shed", .ytmLibrary)
        let identity = NextNightsSeedIdentity(ref: seed.artist, rejected: ["residentAdvisor:shed"])
        let plan = NextNightsPlanner.matches(events: [Self.raEvent("ra:listing", slug: "shed")], seeds: [seed], query: Self.query(["shed": identity]))
        #expect(plan.nights.isEmpty)
        #expect(plan.possible.isEmpty)
    }

    @Test("A name-only line-up match goes to possible matches, not to the nights")
    func nameOnlyIsPossible() {
        let seed = Self.seed("Shed", .ytmLibrary)
        let plan = NextNightsPlanner.matches(
            events: [Self.raEvent("ra:listing", slug: "shed"), Self.raEvent("ra:plain", slug: nil)],
            seeds: [seed],
            query: Self.query([:])
        )
        #expect(plan.nights.isEmpty)
        #expect(plan.possible.map(\.candidate.externalID) == ["shed"])
        #expect(plan.possible.first?.events.map(\.id) == ["ra:listing"])
    }

    @Test("Resolved identifiers and the seed's own fetches are strong matches; a different slug is not")
    func strongMatches() {
        let seed = Self.seed("Shed", .bandcampFollowing)
        let resolved = NextNightsSeedIdentity(ref: SceneArtistRef(name: "Shed", raSlug: "shed"))
        var plan = NextNightsPlanner.matches(events: [Self.raEvent("ra:listing", slug: "shed")], seeds: [seed], query: Self.query(["shed": resolved]))
        #expect(plan.nights.map(\.event.id) == ["ra:listing"])
        plan = NextNightsPlanner.matches(events: [Self.raEvent("ra:listing", slug: "shed-uk")], seeds: [seed], query: Self.query(["shed": resolved]))
        #expect(plan.nights.isEmpty)
        #expect(plan.possible.isEmpty)
        let marked = NextNightsSeedIdentity(ref: seed.artist, markedEventIDs: ["ra:plain"])
        plan = NextNightsPlanner.matches(events: [Self.raEvent("ra:plain", slug: nil)], seeds: [seed], query: Self.query(["shed": marked]))
        #expect(plan.nights.map(\.event.id) == ["ra:plain"])
    }

    @Test("Only auto-generated Topic channels become artist seeds")
    func topicChannels() {
        #expect(SceneSeedCollector.artistName(fromChannel: "Shed - Topic") == "Shed")
        #expect(SceneSeedCollector.artistName(fromChannel: "Boiler Room") == nil)
        #expect(SceneSeedCollector.artistName(fromChannel: " - Topic") == nil)
    }

    @Test("History seeds need two plays and merge across origins")
    func seedRanking() {
        let seeds = SceneSeedRanker.seeds(from: [
            SceneSeedCandidate(name: "Once", origin: .ytmHistory),
            SceneSeedCandidate(name: "Twice", origin: .ytmHistory),
            SceneSeedCandidate(name: "Twice", origin: .ytmHistory),
            SceneSeedCandidate(name: "Shed", origin: .bandcampWishlist),
            SceneSeedCandidate(name: "Shed", origin: .bandcampFollowing, bandcampURL: URL(string: "https://shed.bandcamp.com"), bandcampBandID: 7),
            SceneSeedCandidate(name: "Various Artists", origin: .bandcampPurchases),
        ], enabled: Set(SceneSeedOrigin.allCases))
        #expect(seeds.map(\.artist.name) == ["Shed", "Twice"])
        #expect(seeds[0].origin == .bandcampFollowing)
        #expect(seeds[0].bandcampBandID == 7)
        #expect(abs(seeds[1].weight - 0.7) < 0.001)
    }
}

@Suite("Scene line-up builder")
struct SceneLineupBuilderTests {
    @Test("A MusicBrainz edition builds days and stages from its parts")
    func edition() {
        var parent = event("mb:ed", title: "Dekmantel 2026", lineup: [], festival: true)
        parent.lineup = []
        parent.childIDs = ["mb:day5"]
        var day = event("mb:day5", title: "Dekmantel 2026, Day 5", day: SceneDay(year: 2026, month: 8, day: 2), lineup: [], festival: true)
        day.childIDs = ["mb:ufo2", "mb:main"]
        var ufo = event("mb:ufo2", title: "Dekmantel 2026, Day 5: UFO II", day: SceneDay(year: 2026, month: 8, day: 2), lineup: [], festival: true)
        ufo.stageName = "UFO II"
        ufo.lineup = [slot("B", order: 0, stage: "UFO II", start: "01:00"), slot("A", order: 1, stage: "UFO II", start: "22:00")]
        var main = event("mb:main", title: "Dekmantel 2026, Day 5: Main", day: SceneDay(year: 2026, month: 8, day: 2), lineup: ["C"], festival: true)
        main.stageName = "Main"
        let edition = SceneLineupBuilder.edition(for: parent, lookup: ["mb:day5": day, "mb:ufo2": ufo, "mb:main": main])
        #expect(edition.days.count == 1)
        #expect(edition.days[0].title == "Day 5")
        #expect(edition.days[0].stages.map(\.name) == ["Main", "UFO II"])
        #expect(edition.days[0].stages[1].slots.map(\.displayName) == ["A", "B"])
    }

    @Test("A night without stages becomes one line-up")
    func night() {
        let night = event("ra:1", lineup: ["A", "B"])
        let edition = SceneLineupBuilder.edition(for: night, lookup: [:])
        #expect(edition.days.count == 1)
        #expect(edition.days[0].stages.count == 1)
    }
}

@Suite("Scene similarity engine")
struct SceneSimilarityEngineTests {
    @Test("Labels sharing two roster artists are similar, with the reason")
    func sharedRoster() {
        let result = SceneSimilarityEngine.similar(SceneSimilarInput(
            subjectName: "Hessle Audio",
            subjectIsLabel: true,
            roster: ["Pangaea", "Pearson Sound", "Ben UFO"],
            rosterLabels: [
                "Pangaea": ["Hemlock", "Hessle Audio", "Pangaea"],
                "Pearson Sound": ["Hemlock", "Pearson Sound"],
                "Ben UFO": ["Melodies International"],
            ]
        ))
        #expect(result.labels.map(\.name) == ["Hemlock"])
        #expect(result.labels[0].oneLine.contains("2 artists"))
    }

    @Test("Bandcamp recommendation overlap and co-releases make similar artists; a label mate alone does not")
    func artists() {
        let seller = BandcampSimilarSeller(
            item: BandcampItem(id: "seller-x", kind: .band, title: "Joy Orbison", url: URL(fileURLWithPath: "/joy")),
            occurrences: 3
        )
        let label = BandcampSimilarSeller(
            item: BandcampItem(id: "seller-y", kind: .label, title: "Hinge Finger", url: URL(fileURLWithPath: "/hinge")),
            occurrences: 2
        )
        let result = SceneSimilarityEngine.similar(SceneSimilarInput(
            subjectName: "Pearson Sound",
            subjectIsLabel: false,
            recommendations: [seller, label],
            subjectReleases: [DiscogsSceneRelease(id: 1, title: "Split", artist: "Pearson Sound & Pangaea", labels: ["Hessle Audio"], role: "Main", year: 2025, catalogNumber: nil)],
            labelmates: ["Hessle Audio": ["Bruce"]]
        ))
        #expect(Set(result.artists.map(\.name)) == ["Joy Orbison", "Pangaea"])
        #expect(result.labels.map(\.name) == ["Hinge Finger"])
        #expect(result.artists.first { $0.name == "Pangaea" }?.oneLine == "Co-release: Split")
    }

    @Test("Label showcases come from titles and promoters")
    func showcases() {
        let today = SceneDay(year: 2026, month: 12, day: 3)
        let night = event("ra:1", title: "Hessle Audio Showcase", day: SceneDay(year: 2026, month: 12, day: 10), lineup: ["A"])
        let promoted = event("ra:2", title: "Night", day: SceneDay(year: 2026, month: 12, day: 11), lineup: ["A"], promoter: "Hessle Audio")
        let old = event("ra:3", title: "Hessle Audio", day: SceneDay(year: 2025, month: 1, day: 1), lineup: ["A"])
        let other = event("ra:4", title: "Hessleaudio fans", day: SceneDay(year: 2026, month: 12, day: 12), lineup: ["A"])
        let found = SceneSimilarityEngine.labelShowcases(label: "Hessle Audio", events: [old, other, promoted, night], today: today)
        #expect(found.map(\.id) == ["ra:1", "ra:2"])
    }
}
