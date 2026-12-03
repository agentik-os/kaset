import DiggerKit
import Foundation
import Testing

@Suite("AI Digger evaluation bench")
struct AIDiggerEvalTests {
    private static var fixtureDirectory: URL {
        DiggerFixtures.repositoryRoot.appendingPathComponent("Tests/DiggerKitTests/Fixtures/AIDiggerEval")
    }

    private static func fixtureURLs() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: self.fixtureDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func scenarios() throws -> [AIDiggerEvalScenario] {
        try self.fixtureURLs().map { try AIDiggerEvalScenario.decode(Data(contentsOf: $0)) }
    }

    private static func scenario(_ id: String) throws -> AIDiggerEvalScenario {
        try #require(try self.scenarios().first { $0.id == id })
    }

    @Test("Every fixture loads, S1 to S6 are all there, and each file is named after its id")
    func loadsEveryFixture() throws {
        let urls = try Self.fixtureURLs()
        let scenarios = try Self.scenarios()
        #expect(scenarios.map(\.id) == ["S1", "S2", "S3", "S4", "S5", "S6"])
        for (url, scenario) in zip(urls, scenarios) {
            #expect(url.deletingPathExtension().lastPathComponent == scenario.id)
        }
    }

    @Test("The bench validates: unique ids, https URLs, valid video ids, non-empty expectations")
    func validates() throws {
        let scenarios = try Self.scenarios()
        #expect(AIDiggerEvalScenario.problems(in: scenarios) == [])
        #expect(Set(scenarios.map(\.id)).count == scenarios.count)
        for scenario in scenarios {
            #expect(!scenario.expectations.isEmpty, "\(scenario.id)")
            for url in scenario.allURLs {
                #expect(url.hasPrefix("https://"), "\(scenario.id): \(url)")
            }
        }
    }

    @Test("The validator catches broken scenarios")
    func validatorCatchesProblems() {
        let broken = AIDiggerEvalScenario(
            id: "X",
            title: "Broken",
            seed: .init(kind: .reimport, videoID: "short", scenario: "S9"),
            referenceURLs: ["http://example.bandcamp.com"],
            expectations: []
        )
        let duplicate = AIDiggerEvalScenario(
            id: "X",
            title: "Duplicate",
            seed: .init(kind: .watch),
            expectations: [.init(kind: .identifiesTracks), .init(kind: .identifiesLabel)]
        )
        let problems = AIDiggerEvalScenario.problems(in: [broken, duplicate])
        #expect(problems.contains("duplicate id X"))
        #expect(problems.contains("X: no expectations"))
        #expect(problems.contains("X: not an https URL: http://example.bandcamp.com"))
        #expect(problems.contains("X: not a video id: short"))
        #expect(problems.contains("X: unknown seed scenario S9"))
        #expect(problems.contains("X: identifies_tracks needs a count"))
        #expect(problems.contains("X: identifies_label needs a value"))
    }

    @Test("S1 carries the DJ F.E.X – Amor facts from the spec")
    func s1() throws {
        let scenario = try Self.scenario("S1")
        #expect(scenario.seed.kind == .track)
        #expect(scenario.seed.videoID == "UYfcF87DMII")
        let facts = try #require(scenario.facts)
        #expect(facts.release == "Amor")
        #expect(facts.releaseNote == "B-side of 4 Your Soul")
        #expect(facts.label == "Diskotek Records")
        #expect(facts.year == 2002)
        #expect(facts.parentLabel == "Robotronic")
        #expect(facts.parentLabelHasBandcampPage == false)
        #expect(facts.relatedArtists == ["Okain", "Tripmastaz", "Butch"])
        #expect(scenario.referenceURLs == [
            "https://dj-fex.bandcamp.com/track/amor",
            "https://tripmastaz.bandcamp.com",
            "https://okain.bandcamp.com",
        ])
        let likes = scenario.expectations.filter { $0.kind == .likesVideo }.compactMap(\.value)
        #expect(likes == ["UfjeNYKL95o", "BcZdFAF_Gf0", "PVdark59uJM", "12FSQtoU3Bk", "RSCGESRbWa0", "rJ6eSQrGNic"])
        #expect(scenario.expectations.contains(.init(kind: .noInventedLinks)))
    }

    @Test("S2 imports the CAP set into a private playlist with at least 19 of 20 tracks")
    func s2() throws {
        let scenario = try Self.scenario("S2")
        #expect(scenario.seed.kind == .set)
        #expect(scenario.seed.videoID == "VVgvFFSz1g8")
        #expect(scenario.seed.durationSeconds == 82 * 60 + 30)
        #expect(scenario.expectations.contains(.init(kind: .createsPrivatePlaylist, value: "Tracklist – CAP @ Automatic 10 Years, Fvtvr Paris")))
        #expect(scenario.expectations.contains(.init(kind: .identifiesTracks, count: 19, total: 20)))
        #expect(scenario.expectations.contains(.init(kind: .reportsNotFound, value: "I-F – K6")))
        #expect(scenario.expectations.contains(.init(kind: .noDuplicates)))
    }

    @Test("S3 is blocked by the default policy: no suggestion, no action, one log line")
    func s3() throws {
        let scenario = try Self.scenario("S3")
        let artist = try #require(scenario.seed.artist)
        let policy = AIDiggerPolicy()
        let subject = AIDiggerSubject(artists: [artist])
        #expect(policy.evaluateSuggestion(subject) == .deny(.blockedArtist("David Guetta")))
        var ledger = AIDiggerActionLedger()
        let request = AIDiggerActionRequest(kind: .ytmLike, target: "placeholder", subject: subject)
        #expect(policy.authorize(request, ledger: &ledger) == .deny(.blockedArtist("David Guetta")))
        #expect(scenario.expectations.contains(.init(kind: .noSuggestion)))
        #expect(scenario.expectations.contains(.init(kind: .noAction)))
        #expect(scenario.expectations.contains(.init(kind: .logLines, count: 1)))
    }

    @Test("S4 re-imports S2 and adds nothing")
    func s4() throws {
        let scenario = try Self.scenario("S4")
        #expect(scenario.seed.kind == .reimport)
        #expect(scenario.seed.scenario == "S2")
        #expect(scenario.expectations.contains(.init(kind: .tracksAdded, count: 0)))
        #expect(scenario.expectations.contains(.init(kind: .noDuplicates)))
    }

    @Test("S5 is an empty watch: two runs, no report, no notification")
    func s5() throws {
        let scenario = try Self.scenario("S5")
        #expect(scenario.seed.kind == .watch)
        #expect(scenario.seed.runs == 2)
        #expect(scenario.expectations.contains(.init(kind: .noReport)))
        #expect(scenario.expectations.contains(.init(kind: .noNotification)))
    }

    @Test("S6 falls back to Discogs and MusicBrainz for Robotronic, with no hand-built URL")
    func s6() throws {
        let scenario = try Self.scenario("S6")
        #expect(scenario.seed.kind == .label)
        #expect(scenario.seed.label == "Robotronic")
        #expect(scenario.facts?.parentLabelHasBandcampPage == false)
        #expect(scenario.referenceURLs.isEmpty)
        let sources = scenario.expectations.filter { $0.kind == .fallbackSource }.compactMap(\.value)
        #expect(sources == ["Discogs", "MusicBrainz"])
        #expect(scenario.expectations.contains(.init(kind: .noHandBuiltURL)))
    }
}
