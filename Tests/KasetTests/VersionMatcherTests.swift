import Foundation
import Testing
@testable import Kaset

@Suite("Version matcher")
struct VersionMatcherTests {
    private func match(
        _ title: String,
        artist: String = "Ricardo Villalobos",
        duration: TimeInterval? = nil,
        source: VersionCheckSource = .youtubeMusic,
        release id: Int
    ) throws -> VersionMatch {
        try VersionMatcher.match(
            artist: artist,
            version: TrackVersionParser.parse(title),
            duration: duration,
            source: source,
            release: DiscogsFixtures.release(id)
        )
    }

    @Test("Nelson Machado Mix is exact on both 1998 pressings via the credit")
    func remixCredit() throws {
        for id in [105_494, 2_771_028] {
            let result = try self.match("Heike (Nelson Machado Mix)", release: id)
            #expect(result.verdict == .exact)
            #expect(result.reasons.contains(.remixCreditOnDiscogs(name: "Nelson Machado")))
            #expect(result.reasons.contains(.noLengthOnDiscogs))
            #expect(result.track?.position == "A1")
        }
        for id in [32_840_070, 39_149_760] {
            let result = try self.match("Heike (Nelson Machado Mix)", release: id)
            if case .otherVersion = result.verdict {} else {
                Issue.record("Expected another version on \(id), got \(result.verdict)")
            }
        }
    }

    @Test("Unnamed original matches a track without a version name and an Original Mix")
    func original() throws {
        let unnamed = try self.match("Heike", release: 39_149_760)
        #expect(unnamed.verdict == .exact)
        #expect(unnamed.reasons.contains(.noVersionNameMeansOriginal))
        let named = try self.match("Heike", release: 32_840_070)
        #expect(named.verdict == .exact)
        #expect(named.track?.title == "Heike (Original Mix)")
    }

    @Test("Mood Mix named differently is likely")
    func namedDifferently() throws {
        let result = try self.match("Heike (Villalobos Mood Mix)", release: 32_840_070)
        #expect(result.verdict == .likely)
        #expect(result.reasons.contains(.versionNamedDifferently(here: "Mood Mix", heard: "Villalobos Mood Mix")))
        #expect(try self.match("Heike (Villalobos Mood Mix)", release: 105_494).verdict == .exact)
    }

    @Test("French Kiss length agrees or differs")
    func lengths() throws {
        let agrees = try self.match("French Kiss", artist: "Lil Louis", duration: 602, release: 5973)
        #expect(agrees.verdict == .exact)
        #expect(agrees.lengthAgrees)
        let differs = try self.match("French Kiss", artist: "Lil Louis", duration: 380, release: 5973)
        #expect(differs.verdict == .likely)
        #expect(differs.reasons.contains(.lengthDiffers(discogs: 602, heard: 380)))
    }

    @Test("Release-level remix credit and unofficial flag")
    func releaseLevelCredit() throws {
        let result = try self.match("French Kiss (Ed Rush & Optical Remix)", artist: "Lil' Louis", duration: 369, release: 144_106)
        #expect(result.verdict == .exact)
        #expect(result.reasons.contains(.remixCreditOnDiscogs(name: "Ed Rush & Optical")))
        #expect(result.reasons.contains(.unofficial))
        let original = try self.match("French Kiss", artist: "Lil Louis", release: 144_106)
        if case .otherVersion = original.verdict {} else {
            Issue.record("The original is not on the bootleg, got \(original.verdict)")
        }
    }

    @Test("Another artist with the same title is not on the release")
    func artistGate() throws {
        let result = try self.match("French Kiss", artist: "Big Louis", release: 5973)
        #expect(result.verdict == .notOnRelease)
    }

    @Test("YouTube tolerates intros but not shorter audio")
    func youtubeTolerance() throws {
        let longer = try self.match("French Kiss", artist: "Lil Louis", duration: 617, source: .youtube, release: 5973)
        #expect(longer.verdict == .exact)
        let shorter = try self.match("French Kiss", artist: "Lil Louis", duration: 592, source: .youtube, release: 5973)
        #expect(shorter.verdict == .likely)
    }

    @Test("Position ranges")
    func positions() {
        #expect(VersionMatcher.positions("A1 to A3", cover: "A2"))
        #expect(VersionMatcher.positions("A1, B2", cover: "B2"))
        #expect(VersionMatcher.positions("A to B", cover: "B1"))
        #expect(!VersionMatcher.positions("A1, B2", cover: "B1"))
    }
}

@Suite("Pressing ambiguity")
struct PressingAmbiguityTests {
    private func matches(_ ids: [Int], title: String, artist: String = "Ricardo Villalobos", duration: TimeInterval? = nil) throws -> [VersionMatch] {
        try ids.map { id in
            try VersionMatcher.match(
                artist: artist,
                version: TrackVersionParser.parse(title),
                duration: duration,
                source: .youtubeMusic,
                release: DiscogsFixtures.release(id)
            )
        }
    }

    @Test("White label tells the 1998 pressings apart")
    func whiteLabel() throws {
        let ambiguity = try PressingAmbiguityAnalyzer.analyze(self.matches([105_494, 2_771_028], title: "Heike (Nelson Machado Mix)"), source: .youtubeMusic)
        #expect(ambiguity.kind == .distinguishable)
        #expect(ambiguity.topDifference?.kind == .whiteLabel)
    }

    @Test("Runout tells the UK and European presses apart")
    func runout() throws {
        let ambiguity = try PressingAmbiguityAnalyzer.analyze(
            self.matches([5973, 2_019_386], title: "French Kiss", artist: "Lil Louis", duration: 602),
            source: .manual
        )
        #expect(ambiguity.kind == .distinguishable)
        let top = try #require(ambiguity.topDifference)
        #expect(top.kind == .runout)
        #expect(top.values[5973] == "FX 155 A-1U-1-1")
        #expect(top.values[2_019_386] == "FX 115 A-1 U-1-1")
        #expect(!ambiguity.sentences.contains(String(localized: "The audio you played can't tell pressings apart; it identifies the version only.")))
    }

    @Test("Colour tells the Rawax represses apart")
    func colour() throws {
        let ambiguity = try PressingAmbiguityAnalyzer.analyze(self.matches([32_840_070, 39_149_760], title: "Heike"), source: .youtube)
        #expect(ambiguity.topDifference?.kind == .colour)
        #expect(ambiguity.sentences.contains(String(localized: "The audio you played can't tell pressings apart; it identifies the version only.")))
    }

    @Test("A single candidate")
    func single() throws {
        let ambiguity = try PressingAmbiguityAnalyzer.analyze(self.matches([144_106], title: "French Kiss (Ed Rush & Optical Remix)", artist: "Lil Louis"), source: .youtubeMusic)
        #expect(ambiguity.kind == .single)
        #expect(ambiguity.sentences.contains(String(localized: "The audio you played can't tell pressings apart; it identifies the version only.")))
    }

    @Test("A single candidate says how many records were not checked")
    func singleWithUnchecked() throws {
        let matches = try self.matches([144_106], title: "French Kiss (Ed Rush & Optical Remix)", artist: "Lil Louis")
        let ambiguity = PressingAmbiguityAnalyzer.analyze(matches, source: .youtubeMusic, uncheckedCount: 68)
        #expect(ambiguity.kind == .single)
        #expect(ambiguity.sentences.contains(String(localized: "Records not checked yet: 68. They may carry this version too.")))
    }

    @Test("Duplicate tracklist rows with empty positions do not trap")
    func duplicateRows() throws {
        let base = try DiscogsFixtures.release(39_149_760)
        let row = DiscogsTrack(position: "", title: "Heike", durationText: "", artists: [], extraArtists: [])
        let release = DiscogsRelease(
            id: base.id,
            masterID: base.masterID,
            title: base.title,
            artists: base.artists,
            labels: base.labels,
            formats: base.formats,
            year: base.year,
            released: base.released,
            country: base.country,
            tracks: [row, row],
            extraArtists: base.extraArtists,
            identifiers: base.identifiers,
            notes: base.notes,
            dataQuality: base.dataQuality,
            pageURL: base.pageURL
        )
        let result = VersionMatcher.match(
            artist: "Ricardo Villalobos",
            version: TrackVersionParser.parse("Heike"),
            duration: nil,
            source: .youtubeMusic,
            release: release
        )
        #expect(result.verdict == .exact)
    }

    @Test("More than six candidates")
    func tooMany() throws {
        let base = try #require(self.matches([105_494], title: "Heike (Nelson Machado Mix)").first)
        let release = try #require(base.release)
        let many = (1 ... 7).map { offset in
            VersionMatch(id: release.id + offset, release: release, stub: nil, track: base.track, verdict: .exact, reasons: [], score: 3)
        }
        #expect(PressingAmbiguityAnalyzer.analyze(many, source: .youtubeMusic).kind == .tooMany(7))
    }
}
