import Foundation
import Testing
@testable import Kaset

enum DiscogsFixtures {
    struct Missing: Error {
        let name: String
    }

    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else { throw Missing(name: name) }
        return try Data(contentsOf: url)
    }

    static func release(_ id: Int) throws -> DiscogsRelease {
        try #require(DiscogsCatalogParser.release(from: self.data("discogs_release_\(id)")))
    }
}

@Suite("Track version parser")
struct TrackVersionParserTests {
    @Test("Remix credit in brackets")
    func nelsonMachadoMix() {
        let version = TrackVersionParser.parse("Heike (Nelson Machado Mix)")
        #expect(version.baseTitle == "Heike")
        #expect(version.kind == .mix)
        #expect(version.primaryCredit == "Nelson Machado")
        #expect(version.displayVersion == "Nelson Machado Mix")
    }

    @Test("Mood mix keeps the credit words")
    func moodMix() {
        let version = TrackVersionParser.parse("Heike (Villalobos Mood Mix)")
        #expect(version.kind == .mix)
        #expect(version.primaryCredit == "Villalobos Mood")
    }

    @Test("No version and original mix")
    func originals() {
        #expect(TrackVersionParser.parse("Heike").kind == .unspecified)
        let original = TrackVersionParser.parse("Heike (Original Mix)")
        #expect(original.kind == .original)
        #expect(original.creditNames.isEmpty)
    }

    @Test("Ampersand credits stay whole first")
    func ampersandCredit() {
        let version = TrackVersionParser.parse("French Kiss (Ed Rush & Optical Remix)")
        #expect(version.kind == .remix)
        #expect(version.creditNames.first == "Ed Rush & Optical")
        #expect(version.creditNames.contains("Optical"))
    }

    @Test("Stacked version groups")
    func stacked() {
        let version = TrackVersionParser.parse("French Kiss (Re-layed) (Innocent Until Proven Guilty Vocal Mix)")
        #expect(version.baseTitle == "French Kiss")
        #expect(version.descriptors.count == 2)
        #expect(version.kind == .mix)
    }

    @Test("Bare remix and other keywords")
    func keywords() {
        let remix = TrackVersionParser.parse("Wargames (Remix)")
        #expect(remix.kind == .remix)
        #expect(remix.creditNames.isEmpty)
        #expect(TrackVersionParser.parse("Song (Radio Edit)").kind == .radio)
        #expect(TrackVersionParser.parse("Song (Dub)").kind == .dub)
        #expect(TrackVersionParser.parse("Song [VIP]").kind == .vip)
    }

    @Test("Dashed suffix and featuring")
    func dashedAndFeaturing() {
        let dashed = TrackVersionParser.parse("Heike - Nelson Machado Remix")
        #expect(dashed.baseTitle == "Heike")
        #expect(dashed.kind == .remix)
        #expect(dashed.primaryCredit == "Nelson Machado")
        let featuring = TrackVersionParser.parse("Song feat. Someone (Dub Mix)")
        #expect(featuring.baseTitle == "Song")
        #expect(featuring.kind == .dub)
    }

    @Test("Remastered is not a version")
    func remastered() {
        let version = TrackVersionParser.parse("Song (Remastered 2019)")
        #expect(version.kind == .unspecified)
        #expect(version.isRemastered)
    }

    @Test("Title normalizer folds names")
    func normalizer() {
        #expect(TitleNormalizer.artist("Lil Louis*") == "lil louis")
        #expect(TitleNormalizer.artist("Lil' Louis") == "lil louis")
        #expect(TitleNormalizer.artist("Pasquale (2)") == "pasquale")
        #expect(TitleNormalizer.normalize("Rhythm & Sound") == TitleNormalizer.normalize("Rhythm and Sound"))
        #expect(TitleNormalizer.normalize("The Persuader") == "persuader")
    }
}

@Suite("Discogs catalogue parser")
struct DiscogsCatalogParserTests {
    @Test("Release fields and master id")
    func releaseFields() throws {
        let release = try DiscogsFixtures.release(105_494)
        #expect(release.masterID == 194_211)
        #expect(release.catalogNumbers == ["Lo-Fi 005"])
        #expect(release.tracks.count == 3)
        #expect(release.tracks[0].extraArtists.first?.isRemix == true)
        #expect(release.needsVote)
        #expect(release.pageURL.absoluteString.hasPrefix("https://www.discogs.com/release/105494"))
    }

    @Test("Absent master id parses as nil")
    func ungrouped() throws {
        let release = try DiscogsFixtures.release(39_149_760)
        #expect(release.masterID == nil)
        #expect(release.colourText == "Transparent Purple")
    }

    @Test("Durations, runouts, barcodes")
    func identifiers() throws {
        let release = try DiscogsFixtures.release(5973)
        #expect(release.tracks.first?.duration == 602)
        #expect(release.runouts.first?.value == "FX 155 A-1U-1-1")
        #expect(release.normalizedBarcodes == ["042288667513"])
        #expect(try DiscogsFixtures.release(105_494).tracks.first?.duration == nil)
    }

    @Test("Format flags")
    func flags() throws {
        #expect(try DiscogsFixtures.release(2_771_028).isWhiteLabel)
        let rawax = try DiscogsFixtures.release(32_840_070)
        #expect(rawax.isReissue)
        #expect(rawax.isRemastered)
        #expect(rawax.colourText == "Baby Blue")
        let bootleg = try DiscogsFixtures.release(144_106)
        #expect(bootleg.isUnofficial)
        #expect(bootleg.extraArtists.first?.isRemix == true)
    }

    @Test("Credit display names")
    func creditNames() {
        let numbered = DiscogsCredit(name: "Pasquale (2)", anv: "", role: "Remix", tracks: "", id: nil)
        #expect(numbered.displayName == "Pasquale")
        let variation = DiscogsCredit(name: "Lil' Louis", anv: "Lil Louis*", role: "", tracks: "", id: nil)
        #expect(variation.displayName == "Lil Louis")
    }

    @Test("Master and versions")
    func master() throws {
        let master = try #require(DiscogsCatalogParser.master(from: DiscogsFixtures.data("discogs_master_194211")))
        #expect(master.mainReleaseID == 105_494)
        #expect(master.tracks.count == 3)
        let page = try DiscogsCatalogParser.masterVersions(from: DiscogsFixtures.data("discogs_master_194211_versions"))
        #expect(page.totalItems == 7)
        let lofi = try #require(page.versions.first { $0.id == 804_439 })
        #expect(lofi.catnos == ["LOFI STEREO 038", "LOFI STEREO #038"])
    }

    @Test("Search hits map master id 0 to nil")
    func searchHits() throws {
        let hits = try DiscogsCatalogParser.searchHits(from: DiscogsFixtures.data("discogs_search_heike_artist"))
        #expect(hits.count == 10)
        #expect(hits.first { $0.id == 39_149_760 }?.masterID == nil)
        #expect(hits.first { $0.id == 2_771_028 }?.masterID == 194_211)
    }

    @Test("Synthetic index row with sub tracks flattens and headings drop")
    func syntheticIndexRow() {
        let rows: [[String: Any]] = [
            ["type_": "heading", "position": "", "title": "Side A"],
            ["type_": "index", "position": "", "title": "Suite", "sub_tracks": [
                ["type_": "track", "position": "A1a", "title": "Part One", "duration": "3:10"],
                ["type_": "track", "position": "A1b", "title": "Part Two", "duration": "1:02:03"],
            ]],
        ]
        let tracks = DiscogsCatalogParser.tracks(rows)
        #expect(tracks.map(\.title) == ["Suite - Part One", "Suite - Part Two"])
        #expect(tracks.last?.duration == 3723)
    }
}
