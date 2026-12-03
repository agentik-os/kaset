import DiggerKit
import Foundation
import Testing
@testable import Kaset

@Suite("DIGGER toolbox", .serialized, .tags(.service))
@MainActor
struct DiggerToolboxTests {
    private func makeToolbox() -> (DiggerToolbox, DiggerActivityLog) {
        let log = DiggerActivityLog()
        let toolbox = DiggerToolbox(log: log)
        toolbox.isBandcampSignedIn = { false }
        toolbox.confirmWishlist = { _, _, _ in
            Issue.record("The confirmation must not be shown")
            return false
        }
        return (toolbox, log)
    }

    @Test("Unknown tool gives an ok:false envelope and a log entry")
    func unknownTool() async {
        let (toolbox, log) = self.makeToolbox()
        let envelope = await toolbox.execute(tool: "buy_record", arguments: [:], origin: .external(client: "grok"))
        #expect(!envelope.ok)
        #expect(envelope.error?.code == "unknown_tool")
        #expect(log.entries.count == 1)
        #expect(log.entries.first?.origin == .external(client: "grok"))
        #expect(log.entries.first?.isRunning == false)
        #expect(log.entries.first?.envelope == envelope)
    }

    @Test("Bad arguments and bad JSON give ok:false envelopes")
    func badArguments() async {
        let (toolbox, log) = self.makeToolbox()
        let missing = await toolbox.execute(tool: "bandcamp_search", arguments: [:], origin: .panel(.ollama))
        #expect(missing.error?.code == "missing_argument")
        let domain = await toolbox.execute(
            tool: "bandcamp_release",
            arguments: ["url": "https://shop.example.com/album/x"],
            origin: .panel(.claude)
        )
        #expect(domain.error?.code == "not_bandcamp_url")
        let json = await toolbox.execute(tool: "bandcamp_search", argumentsJSON: "{oops", origin: .external)
        #expect(json.error?.code == "invalid_json")
        #expect(json.tool == "bandcamp_search")
        #expect(log.entries.map(\.origin) == [.panel(.ollama), .panel(.claude), .external])
        #expect(log.entries.allSatisfy { !$0.isRunning })
    }

    @Test("A wishlist request while signed out returns not_signed_in without an alert or a request")
    func wishlistSignedOut() async throws {
        let (toolbox, _) = self.makeToolbox()
        let envelope = await toolbox.execute(
            tool: "bandcamp_wishlist_add",
            argumentsJSON: #"{"url":"https://x.bandcamp.com/album/y"}"#,
            origin: .external(client: "claude")
        )
        #expect(envelope.ok)
        let result = try #require(envelope.result)
        #expect(result["status"] == "not_signed_in")
        let reply = try DiggerToolEnvelope(jsonString: envelope.jsonString)
        #expect(reply == envelope)
    }

    @Test("Music tools respect a missing player")
    func musicWithoutPlayer() async {
        let (toolbox, _) = self.makeToolbox()
        let envelope = await toolbox.execute(tool: "queue_music", arguments: ["videoIds": ["abc"]], origin: .panel(.ollama))
        #expect(!envelope.ok)
        #expect(["not_configured", "music_disabled"].contains(envelope.error?.code ?? ""))
    }

    @Test("The activity log keeps the last 200 entries")
    func ringBuffer() {
        let log = DiggerActivityLog()
        for index in 0 ..< 205 {
            log.begin(tool: "t\(index)", arguments: [:], origin: .external)
        }
        #expect(log.entries.count == DiggerActivityLog.capacity)
        #expect(log.entries.first?.tool == "t5")
    }

    @Test("Argument summaries are short and readable")
    func summaries() {
        #expect(DiggerActivityLog.summary(of: ["query": "dub", "limit": 3]) == "limit: 3 · query: dub")
        #expect(DiggerActivityLog.summary(of: ["videoIds": ["a", "b"]]) == "videoIds: a, b")
        #expect(DiggerActivityLog.summary(of: [:]).isEmpty)
    }
}
