import DiggerKit
import Foundation
import Testing

@Suite("DIGGER version, scene and follow tools")
struct DiggerSceneToolsTests {
    private func parse(_ tool: DiggerTool, _ arguments: DiggerJSON) throws(DiggerToolError) -> DiggerToolCall {
        try DiggerToolCall.parse(tool: tool.rawValue, arguments: arguments)
    }

    private func error(_ tool: DiggerTool, _ arguments: DiggerJSON) -> DiggerToolError? {
        do {
            _ = try self.parse(tool, arguments)
            return nil
        } catch {
            return error
        }
    }

    @Test("version_check defaults to the current track and checks its format")
    func versionCheck() throws {
        #expect(try self.parse(.versionCheck, [:]) == .versionCheck(DiggerVersionQuery()))
        let call = try self.parse(.versionCheck, ["artist": "Ricardo Villalobos", "title": "Heike (Nelson Machado Mix)", "format": "vinyl", "limit": 5])
        #expect(call == .versionCheck(DiggerVersionQuery(artist: "Ricardo Villalobos", title: "Heike (Nelson Machado Mix)", format: .vinyl, limit: 5)))
        #expect(call.tool == .versionCheck)
        #expect(self.error(.versionCheck, ["format": "cassette"])?.code == DiggerToolError.Code.invalidArgument)
        #expect(try self.parse(.versionCheck, ["limit": 99]) == .versionCheck(DiggerVersionQuery(limit: DiggerVersionQuery.maxCandidates)))
    }

    @Test("scene_search needs a query of two characters or more")
    func sceneSearch() throws {
        #expect(try self.parse(.sceneSearch, ["query": "Chain Reaction"]) == .sceneSearch(query: "Chain Reaction", limit: 10))
        #expect(self.error(.sceneSearch, [:])?.code == DiggerToolError.Code.missingArgument)
        #expect(self.error(.sceneSearch, ["query": "a"])?.code == DiggerToolError.Code.invalidArgument)
        #expect(self.error(.sceneSearch, ["query": .string(String(repeating: "x", count: 201))])?.code == DiggerToolError.Code.invalidArgument)
    }

    @Test("scene_artist takes a name and validated ids from scene_search")
    func sceneArtist() throws {
        let call = try self.parse(.sceneArtist, [
            "name": "Rhythm & Sound",
            "bandcamp_url": "https://rhythmandsound.bandcamp.com",
            "discogs_id": 12,
            "ra_slug": "rhythm-and-sound",
            "mbid": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
        ])
        guard case let .sceneArtist(subject) = call else {
            Issue.record("Expected scene_artist")
            return
        }
        #expect(subject.name == "Rhythm & Sound")
        #expect(subject.bandcampURL?.host() == "rhythmandsound.bandcamp.com")
        #expect(subject.discogsID == 12)
        #expect(subject.raSlug == "rhythm-and-sound")
        #expect(subject.mbid == "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")
        #expect(self.error(.sceneArtist, ["name": "X", "ra_slug": "../etc"])?.code == DiggerToolError.Code.invalidArgument)
        #expect(self.error(.sceneArtist, ["name": "X", "mbid": "nope"])?.code == DiggerToolError.Code.invalidArgument)
        #expect(self.error(.sceneArtist, ["name": "X", "bandcamp_url": "https://example.com"]) != nil)
        #expect(self.error(.sceneArtist, [:])?.code == DiggerToolError.Code.missingArgument)
    }

    @Test("scene_label takes no artist ids")
    func sceneLabel() throws {
        let call = try self.parse(.sceneLabel, ["name": "Chain Reaction", "discogs_id": 5])
        #expect(call == .sceneLabel(DiggerSceneSubject(name: "Chain Reaction", discogsID: 5)))
        #expect(try self.parse(.sceneLabel, ["name": "Chain Reaction", "ra_slug": "x", "mbid": "y"]) == .sceneLabel(DiggerSceneSubject(name: "Chain Reaction")))
    }

    @Test("scene_next_nights and bandcamp_follow")
    func nightsAndFollow() throws {
        #expect(try self.parse(.sceneNextNights, [:]) == .sceneNextNights(limit: 20, refresh: false))
        #expect(try self.parse(.sceneNextNights, ["refresh": true, "limit": 5]) == .sceneNextNights(limit: 5, refresh: true))
        let follow = try self.parse(.bandcampFollow, ["url": "https://x.bandcamp.com/album/y"])
        #expect(follow.tool == .bandcampFollow)
        #expect(self.error(.bandcampFollow, ["url": "https://example.com/artist"])?.code == DiggerToolError.Code.notBandcampURL)
        #expect(self.error(.bandcampFollow, [:])?.code == DiggerToolError.Code.missingArgument)
    }

    @Test("Results decode into their card payloads")
    func payloads() throws {
        let versions = try DiggerJSON(encoding: DiggerVersionCheck(status: DiggerVersionStatus.needsToken, artist: "A", title: "T"))
        guard case .versions? = DiggerToolPayload(tool: .versionCheck, result: versions) else {
            Issue.record("version_check payload")
            return
        }
        let nights = try DiggerJSON(encoding: DiggerSceneNights(status: "empty"))
        guard case .sceneNights? = DiggerToolPayload(tool: .sceneNextNights, result: nights) else {
            Issue.record("scene_next_nights payload")
            return
        }
        let search = try DiggerJSON(encoding: DiggerSceneSearch(query: "q"))
        guard case .sceneSearch? = DiggerToolPayload(tool: .sceneSearch, result: search) else {
            Issue.record("scene_search payload")
            return
        }
        let follow = try DiggerJSON(encoding: DiggerActionResult(status: DiggerFollowStatus.followed, title: "Label"))
        guard case .action? = DiggerToolPayload(tool: .bandcampFollow, result: follow) else {
            Issue.record("bandcamp_follow payload")
            return
        }
    }

    @Test("kasetctl verbs for versions, scenes, nights and follow")
    func kasetctl() throws {
        let versions = try KasetctlArguments.parse(["versions", "--artist", "A", "--title", "T", "--format", "vinyl"])
        #expect(versions.tool == .versionCheck)
        #expect(versions.arguments == ["artist": "A", "title": "T", "format": "vinyl"])
        #expect(versions.timeout == 180)

        let search = try KasetctlArguments.parse(["scene-search", "basic", "channel", "--limit", "5"])
        #expect(search.tool == .sceneSearch)
        #expect(search.arguments == ["query": "basic channel", "limit": 5])

        let artist = try KasetctlArguments.parse(["scene-artist", "Rhythm", "&", "Sound", "--discogs-id", "12", "--ra-slug", "rs"])
        #expect(artist.tool == .sceneArtist)
        #expect(artist.arguments == ["name": "Rhythm & Sound", "discogs_id": 12, "ra_slug": "rs"])

        let label = try KasetctlArguments.parse(["scene-label", "Chain", "Reaction", "--bandcamp-url", "https://x.bandcamp.com"])
        #expect(label.tool == .sceneLabel)
        #expect(label.arguments == ["name": "Chain Reaction", "bandcamp_url": "https://x.bandcamp.com"])

        let nights = try KasetctlArguments.parse(["nights", "--refresh"])
        #expect(nights.tool == .sceneNextNights)
        #expect(nights.arguments == ["refresh": true])

        let follow = try KasetctlArguments.parse(["follow", "https://x.bandcamp.com"])
        #expect(follow.tool == .bandcampFollow)
        #expect(follow.arguments == ["url": "https://x.bandcamp.com"])
        #expect(follow.timeout == 300)

        #expect(throws: KasetctlUsageError.self) { try KasetctlArguments.parse(["scene-artist"]) }
        #expect(throws: KasetctlUsageError.self) { try KasetctlArguments.parse(["scene-label", "X", "--ra-slug", "y"]) }
        #expect(throws: KasetctlUsageError.self) { try KasetctlArguments.parse(["versions", "loose"]) }
    }

    @Test("The prompts describe autonomy, the quotas and the new tools")
    func prompts() {
        #expect(DiggerPrompts.systemPrompt.contains("daily quotas"))
        #expect(DiggerPrompts.systemPrompt.contains("version_check"))
        #expect(DiggerPrompts.systemPrompt.contains("scene_next_nights"))
        #expect(!DiggerPrompts.systemPrompt.contains("no tools to buy, follow"))
        #expect(DiggerPrompts.codexToolGuide.contains("bandcamp_follow"))
    }
}
