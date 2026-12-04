import Foundation
import Testing
@testable import Kaset

@Suite("Scene source parsers", .tags(.parser))
struct SceneParserTests {
    private static let fetchedAt = Date(timeIntervalSince1970: 1_796_000_000)

    private static func json(_ text: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(text.utf8))
    }

    @Test("MusicBrainz URL lookup returns the linked artist")
    func musicBrainzURLLookup() throws {
        let json = try Self.json("""
        {"relations":[{"type":"bandcamp","direction":"backward","artist":{"id":"61b94735-8bb8-4c25-b263-b3c95f472d8b",
        "name":"Kaitlyn Aurelia Smith","country":"US","disambiguation":""}}],"resource":"https://kaitlynaureliasmith.bandcamp.com/"}
        """)
        let artists = MusicBrainzParser.urlLookupArtists(json)
        #expect(artists.map(\.mbid) == ["61b94735-8bb8-4c25-b263-b3c95f472d8b"])
        #expect(artists.first?.countryCode == "US")
        #expect(try MusicBrainzParser.urlLookupArtists(Self.json(#"{"error":"Not Found"}"#)).isEmpty)
    }

    @Test("MusicBrainz artist detail reads url-rels, persons and event slots")
    func musicBrainzArtistDetail() throws {
        let json = try Self.json("""
        {"id":"d355730f-895c-4a9a-951b-d36c3b16a8a2","name":"Ben UFO","country":"GB","aliases":[],"relations":[
        {"type":"is person","direction":"backward","artist":{"name":"Ben Thomson"}},
        {"type":"main performer","direction":"forward","attribute-values":{"time":"16:00 - 18:00"},
         "event":{"id":"116faa4d-20a3-4f55-9a40-183244c6fd92","name":"Magma Festival 2025: Valley Stage","life-span":{"begin":"2025-08-30"}}},
        {"type":"discogs","direction":"forward","url":{"resource":"https://www.discogs.com/artist/2071352"}},
        {"type":"other databases","direction":"forward","url":{"resource":"https://ra.co/dj/benufo"}},
        {"type":"songkick","direction":"forward","url":{"resource":"https://www.songkick.com/artists/2529421"}}]}
        """)
        let detail = try #require(MusicBrainzParser.artistDetail(json))
        #expect(detail.raSlug == "benufo")
        #expect(detail.discogsID == 2_071_352)
        #expect(detail.personNames == ["Ben Thomson"])
        #expect(detail.songkickURL?.absoluteString == "https://www.songkick.com/artists/2529421")
        #expect(detail.events.first?.time == "16:00 - 18:00")
        #expect(detail.events.first?.day == SceneDay(year: 2025, month: 8, day: 30))
    }

    @Test("MusicBrainz festival stage event becomes timed slots on one stage")
    func musicBrainzStageEvent() throws {
        let json = try Self.json("""
        {"id":"116faa4d","name":"Magma Festival 2025: Valley Stage","type":"Festival","life-span":{"begin":"2025-08-30","end":"2025-08-30"},
        "relations":[
        {"type":"main performer","direction":"backward","attribute-values":{"time":"16:00 - 18:00"},"artist":{"id":"d355","name":"Ben UFO"}},
        {"type":"main performer","direction":"backward","attribute-values":{"time":"14:15 - 14:45"},"artist":{"id":"8036","name":"Alias Error"}},
        {"type":"parts","direction":"backward","event":{"id":"99a79c63","name":"Magma Festival 2025"}},
        {"type":"held at","direction":"forward","place":{"id":"741c","name":"RSO","coordinates":null,
         "area":{"name":"Berlin","iso-3166-2-codes":["DE-BE"]}}},
        {"type":"other databases","direction":"forward","url":{"resource":"https://ra.co/events/2186036"}}]}
        """)
        let event = try #require(MusicBrainzParser.event(json, fetchedAt: Self.fetchedAt))
        #expect(event.id == "mb:116faa4d")
        #expect(event.isFestival)
        #expect(event.parentID == "mb:99a79c63")
        #expect(event.stageName == "Valley Stage")
        #expect(event.lineup.map(\.displayName) == ["Alias Error", "Ben UFO"])
        #expect(event.lineup.first?.start == "14:15")
        #expect(event.lineup.first?.end == "14:45")
        #expect(event.lineup.allSatisfy { $0.stage == "Valley Stage" })
        #expect(event.venue?.city == "Berlin")
        #expect(event.venue?.countryCode == "DE")
        #expect(event.infoURL?.absoluteString == "https://ra.co/events/2186036")
    }

    @Test("Resident Advisor batch keeps found artists and skips null aliases")
    func residentAdvisorBatch() throws {
        let json = try Self.json("""
        {"data":{"a0":{"id":"3559","name":"Shed","urlSafeName":"shed","aliases":"EQD, Head High, WK7, WAX, Wax",
        "discogs":"https://www.discogs.com/artist/Shed","bandcamp":"https://nowtmusicberlin.bandcamp.com","image":null,
        "country":{"urlCode":"DE"},"events":[{"id":"2557116","title":"Shed","date":"2026-12-05T00:00:00.000",
        "startTime":"2026-12-05T23:00:00.000","endTime":"2026-12-06T03:00:00.000","isFestival":false,"isMultiDayEvent":false,
        "contentUrl":"/events/2557116","venue":{"id":"201196","name":"The Racket Space","location":{"latitude":53.364,"longitude":-6.271092},
        "area":{"id":"386","name":"Dublin","country":{"urlCode":"IE"}}},"promoters":[{"id":"342","name":"Subject","isFestival":false}]}]},
        "a1":null}}
        """)
        let results = ResidentAdvisorParser.artistEvents(json, count: 2, fetchedAt: Self.fetchedAt)
        #expect(results.count == 1)
        let shed = try #require(results[0])
        #expect(shed.artist.slug == "shed")
        #expect(shed.artist.aliases == ["EQD", "Head High", "WK7", "WAX"])
        let event = try #require(shed.events.first)
        #expect(event.id == "ra:2557116")
        #expect(event.day == SceneDay(year: 2026, month: 12, day: 5))
        #expect(event.endDay == SceneDay(year: 2026, month: 12, day: 6))
        #expect(event.startTime == "23:00")
        #expect(event.venue?.countryCode == "IE")
        #expect(event.venue?.latitude == 53.364)
        #expect(!event.hasFullLineup)
        #expect(event.promoters.first?.id == "ra:342")
    }

    @Test("Resident Advisor event detail reads the line-up and detects festivals")
    func residentAdvisorEventDetail() throws {
        let json = try Self.json("""
        {"data":{"event":{"id":"2556827","title":"Transmissions x Sustain Release 22 hrs","date":"2026-12-12T00:00:00.000",
        "startTime":"2026-12-12T14:00:00.000","endTime":"2026-12-13T12:00:00.000","isFestival":false,"isMultiDayEvent":false,
        "contentUrl":"/events/2556827","lineup":"<artist id=\\"16587\\">Ben UFO</artist> \\n<artist id=\\"76638\\">Spekki Webu</artist> (live) \\n",
        "venue":{"id":"155399","name":"FOLD","location":{"latitude":51.519032,"longitude":0.003758},"area":{"id":"13","name":"London","country":{"urlCode":"UK"}}},
        "promoters":[{"id":"46269","name":"Sustain-Release","isFestival":true}],
        "artists":[{"id":"16587","name":"Ben UFO","urlSafeName":"benufo"},{"id":"76638","name":"Spekki Webu","urlSafeName":"spekkiwebu"}],
        "setTimes":{"status":"NONE","lineup":null}}}}
        """)
        let event = try #require(ResidentAdvisorParser.eventDetail(json, fetchedAt: Self.fetchedAt))
        #expect(event.hasFullLineup)
        #expect(event.isFestival)
        #expect(event.venue?.countryCode == "GB")
        #expect(event.lineup.map(\.displayName) == ["Ben UFO", "Spekki Webu"])
        #expect(event.lineup[1].isLive)
        #expect(event.lineup[0].artist?.raSlug == "benufo")
    }

    @Test("Resident Advisor big multi-day line-up counts as a festival and TBA venues lose fake coordinates")
    func residentAdvisorFestivalAndTBA() throws {
        let artists = (0 ..< 45).map { #"{"id":"\#($0)","name":"Artist \#($0)","urlSafeName":"artist\#($0)"}"# }.joined(separator: ",")
        let json = try Self.json("""
        {"data":{"event":{"id":"2600329","title":"Dekmantel Festival 2027","date":"2027-07-28T00:00:00.000","isFestival":false,
        "isMultiDayEvent":false,"contentUrl":"/events/2600329","venue":{"id":"297816","name":"TBA","location":{"latitude":0,"longitude":0},
        "area":{"id":"29","name":"Amsterdam","country":{"urlCode":"NL"}}},"promoters":[],"artists":[\(artists)]}}}
        """)
        let event = try #require(ResidentAdvisorParser.eventDetail(json, fetchedAt: Self.fetchedAt))
        #expect(event.isFestival)
        #expect(event.venue?.latitude == nil)
        #expect(event.lineup.count == 45)
    }

    @Test("Resident Advisor listings and areas")
    func residentAdvisorListingsAndAreas() throws {
        let listings = try Self.json("""
        {"data":{"eventListings":{"totalResults":99,"data":[{"listingDate":"2026-12-04T00:00:00.000","event":{"id":"2548413",
        "title":"Labyrinth presents","date":"2026-12-04T00:00:00.000","isFestival":false,"isMultiDayEvent":false,"contentUrl":"/events/2548413",
        "venue":{"id":"186122","name":"Hackney Church","location":{"latitude":51.549282,"longitude":-0.053364},
        "area":{"id":"13","name":"London","country":{"urlCode":"UK"}}},"promoters":[],"artists":[{"id":"465","name":"Royksopp","urlSafeName":"royksopp"}]}}]}}}
        """)
        let parsed = ResidentAdvisorParser.listings(listings, fetchedAt: Self.fetchedAt)
        #expect(parsed.total == 99)
        #expect(parsed.events.first?.lineup.first?.displayName == "Royksopp")
        let areas = try ResidentAdvisorParser.areas(Self.json(#"{"data":{"areas":[{"id":"44","name":"Paris","country":{"name":"France","urlCode":"FR"}}]}}"#))
        #expect(areas == [SceneHomePlace(name: "Paris", countryCode: "FR", raAreaID: 44)])
    }

    @Test("Bandcamp band_details shows use the UTC date and keep the Songkick link without tracking")
    func bandcampShowsJSON() {
        let json: [String: Any] = [
            "shows": [
                [
                    "loc": "Berlin, Germany", "date": "Jan 22", "venue": "Berghain", "utc_date": 1_800_576_000,
                    "uri": "https://www.songkick.com/festivals/339638-ctm/id/43501291-ctm-festival-2027?utm_source=1471&utm_medium=partner",
                ],
                ["loc": "Roswell, NM", "date": "May 06", "venue": "Twistflower Nuclear Missile Silo", "utc_date": 1_809_561_600],
            ],
        ]
        let shows = BandcampShowsParser.shows(json: json)
        #expect(shows.count == 2)
        #expect(shows[0].day == SceneDay(year: 2027, month: 1, day: 22))
        #expect(shows[0].precision == .localDay)
        #expect(shows[0].infoURL?.query() == nil)
        #expect(shows[0].isFestival)
        #expect(shows[0].songkickID == "43501291")
        let events = BandcampShowsParser.events(
            from: shows,
            artist: SceneArtistRef(name: "Kaitlyn Aurelia Smith"),
            pageURL: URL(fileURLWithPath: "/"),
            fetchedAt: Self.fetchedAt
        )
        #expect(events[0].id == "sk:43501291")
        #expect(events[0].venue?.countryCode == "DE")
        #expect(events[1].venue?.countryCode == "US")
        #expect(events[1].venue?.city == "Roswell")
        #expect(BandcampShowsParser.shows(json: [:]).isEmpty)
    }

    @Test("Bandcamp showography HTML infers the year and rolls over")
    func bandcampShowsHTML() {
        let html = """
        <div id="showography" >
        <h3 class="title">shows</h3>
        <ul>
            <li>
                <div class="showDate secondaryText">Dec 20</div>
                <div class="showVenue"><a target="_blank" href="https://www.songkick.com/concerts/123-a?utm_source=1&amp;utm_medium=partner">Club &amp; Bar</a></div>
                <div class="showLoc secondaryText">L&#39;Hospitalet de Llobregat, Spain</div>
            </li>
            <li>
                <div class="showDate secondaryText">Jan 22</div>
                <div class="showVenue"><a href="https://www.songkick.com/festivals/339638-ctm/id/43501291-ctm">Berghain</a></div>
                <div class="showLoc secondaryText">Berlin, Germany</div>
            </li>
        </ul>
        </div>
        """
        let shows = BandcampShowsParser.shows(html: html, today: SceneDay(year: 2026, month: 12, day: 3))
        #expect(shows.map(\.day) == [SceneDay(year: 2026, month: 12, day: 20), SceneDay(year: 2027, month: 1, day: 22)])
        #expect(shows.allSatisfy { $0.precision == .inferredYear })
        #expect(shows[0].venue == "Club & Bar")
        #expect(shows[0].location == "L'Hospitalet de Llobregat, Spain")
        #expect(shows[0].infoURL?.query() == nil)
        #expect(!shows[0].isFestival)
        #expect(shows[1].isFestival)
        #expect(BandcampShowsParser.shows(html: "<div>no shows</div>", today: SceneDay(year: 2026, month: 12, day: 3)).isEmpty)
    }

    @Test("Bandcamp showography past first date rolls into next year")
    func bandcampShowsPastDate() {
        let html = """
        <div id="showography"><ul><li><div class="showDate">Jan 5</div><div class="showVenue"><a href="x">A</a></div></li></ul></div>
        """
        let shows = BandcampShowsParser.shows(html: html, today: SceneDay(year: 2026, month: 12, day: 3))
        #expect(shows.first?.day == SceneDay(year: 2027, month: 1, day: 5))
    }

    @Test("Discogs artist, releases and search")
    func discogs() {
        let artist = DiscogsSceneParser.artist(Data("""
        {"id":97364,"name":"Shed","realname":"René Pawlowitz","namevariations":["Shed."],
        "aliases":[{"id":761984,"name":"STP (4)"},{"id":1010128,"name":"EQD"}],"groups":[],"members":[],
        "urls":["http://shedofficial.bandcamp.com","http://www.nowt.de"]}
        """.utf8))
        #expect(artist?.aliases.map(\.name) == ["STP", "EQD"])
        #expect(artist?.realName == "René Pawlowitz")
        let releases = DiscogsSceneParser.releases(Data("""
        {"releases":[{"id":1,"title":"Melodies Record Club 002","role":"Main","label":"Melodies International",
        "artist":"Ben UFO Selects Laurie Spiegel / Olof Dreijer","year":2021},
        {"id":2,"title":"Split","artist":"Pangaea (4) & Pearson Sound","catno":"HES 001","year":2025}]}
        """.utf8))
        #expect(releases.count == 2)
        #expect(releases[0].labels == ["Melodies International"])
        #expect(releases[1].creditedArtists == ["Pangaea", "Pearson Sound"])
        let hits = DiscogsSceneParser.search(Data("""
        {"results":[{"id":5,"title":"Pearson Sound - Clutch","type":"release","year":"2012",
        "label":["Hessle Audio","Metropolis Mastering","Hessle Audio"]}]}
        """.utf8))
        #expect(hits.first?.labels == ["Hessle Audio", "Metropolis Mastering"])
        #expect(hits.first?.year == 2012)
        #expect(DiscogsSceneParser.splitCredit("Various") == [])
    }

    @Test("Name-only Discogs release searches count only exact, repeated credits")
    func exactReleaseCredits() {
        let hits = [
            DiscogsSceneSearchHit(id: 1, title: "Shed - Shedding The Past", type: "release", labels: ["Ostgut Ton"], year: 2008),
            DiscogsSceneSearchHit(id: 2, title: "Shed* - The Traveller", type: "release", labels: ["50 Weapons"], year: 2012),
            DiscogsSceneSearchHit(id: 3, title: "Shed (2) - Garden Songs", type: "release", labels: ["Folk Label"], year: 1999),
            DiscogsSceneSearchHit(id: 4, title: "Shed & Friend - Split", type: "release", labels: ["Other"], year: 2015),
            DiscogsSceneSearchHit(id: 5, title: "Shedding - Untitled", type: "release", labels: ["Elsewhere"], year: 2001),
        ]
        #expect(SceneRepository.exactArtistLabels(hits, name: "Shed") == ["Ostgut Ton", "50 Weapons"])
        #expect(SceneRepository.exactArtistLabels(Array(hits.prefix(1)), name: "Shed").isEmpty)
    }

    @Test("Discogs label exposes its Bandcamp root")
    func discogsLabel() {
        let label = DiscogsSceneParser.label(Data("""
        {"id":148054,"name":"Dekmantel","urls":["http://dekmantel.com","http://dekmantel.bandcamp.com"],
        "sublabels":[{"id":897300,"name":"Dekmantel Podcast"}],"parent_label":null}
        """.utf8))
        #expect(label?.bandcampURL?.absoluteString == "https://dekmantel.bandcamp.com")
        #expect(label?.sublabels.first?.name == "Dekmantel Podcast")
        #expect(label?.parent == nil)
    }
}
