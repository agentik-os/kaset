import DiggerKit
import Foundation
import Testing
@testable import Kaset

@Suite("DIGGER toolbox", .serialized, .tags(.service))
@MainActor
struct DiggerToolboxTests {
    private let scratch: ScratchDefaults

    init() throws {
        self.scratch = try ScratchDefaults(prefix: "digger-autonomy")
    }

    private func makeToolbox() -> (DiggerToolbox, DiggerActivityLog) {
        let log = DiggerActivityLog()
        let toolbox = DiggerToolbox(log: log)
        let autonomy = DiggerAutonomy(defaults: self.scratch.defaults)
        autonomy.isEnabled = false
        toolbox.autonomy = autonomy
        toolbox.isBandcampSignedIn = { false }
        toolbox.bandcampUnreachableReason = { nil }
        toolbox.waitForBandcampAccount = {}
        toolbox.recordWishlistFind = { _ in }
        toolbox.confirmWishlist = { _, _, _ in
            Issue.record("The confirmation must not be shown")
            return false
        }
        toolbox.fetchBandcampAlbum = { _ in
            Issue.record("No Bandcamp request expected")
            throw CancellationError()
        }
        toolbox.isBandcampWishlisted = { _ in false }
        toolbox.addToBandcampWishlist = { _ in
            Issue.record("The wishlist must not change")
        }
        toolbox.openBandcampPage = { _ in
            Issue.record("No Bandcamp page expected")
            return false
        }
        return (toolbox, log)
    }

    private static func album() -> BandcampAlbum {
        let url = URL(string: "https://x.bandcamp.com/album/y") ?? URL(fileURLWithPath: "/")
        var album = BandcampAlbum(
            title: "Y",
            artist: "X",
            url: url,
            artURL: nil,
            releaseDate: nil,
            about: nil,
            tags: [],
            tracks: [],
            packages: [],
            bandURL: nil,
            digitalPriceText: nil
        )
        album.itemID = 1
        album.itemType = "a"
        return album
    }

    private func signedInToolbox() -> (DiggerToolbox, DiggerActivityLog) {
        let (toolbox, log) = self.makeToolbox()
        toolbox.isBandcampSignedIn = { true }
        toolbox.fetchBandcampAlbum = { _ in Self.album() }
        return (toolbox, log)
    }

    private func wishlistAdd(_ toolbox: DiggerToolbox) async throws -> DiggerJSON {
        let envelope = await toolbox.execute(
            tool: "bandcamp_wishlist_add",
            argumentsJSON: #"{"url":"https://x.bandcamp.com/album/y"}"#,
            origin: .panel(.claude)
        )
        #expect(envelope.ok)
        return try #require(envelope.result)
    }

    @Test("Declining the wishlist alert returns declined and leaves the wishlist alone")
    func wishlistDeclined() async throws {
        let (toolbox, _) = self.signedInToolbox()
        var asked = 0
        toolbox.confirmWishlist = { title, artist, _ in
            asked += 1
            #expect(title == "Y")
            #expect(artist == "X")
            return false
        }
        let result = try await self.wishlistAdd(toolbox)
        #expect(result["status"] == "declined")
        #expect(asked == 1)
    }

    @Test("Confirming the wishlist alert adds the release once")
    func wishlistConfirmed() async throws {
        let (toolbox, _) = self.signedInToolbox()
        var asked = 0
        var added: [BandcampAlbum] = []
        toolbox.confirmWishlist = { _, _, _ in
            asked += 1
            return true
        }
        toolbox.addToBandcampWishlist = { added.append($0) }
        let result = try await self.wishlistAdd(toolbox)
        #expect(result["status"] == "added")
        #expect(asked == 1)
        #expect(added == [Self.album()])
    }

    @Test("A wishlist request waits for the account and records a liked find after the add")
    func wishlistWaitsAndRecords() async throws {
        let (toolbox, _) = self.makeToolbox()
        var signedIn = false
        var events: [String] = []
        toolbox.waitForBandcampAccount = {
            events.append("ready")
            signedIn = true
        }
        toolbox.isBandcampSignedIn = { signedIn }
        toolbox.fetchBandcampAlbum = { _ in Self.album() }
        toolbox.confirmWishlist = { _, _, _ in true }
        toolbox.addToBandcampWishlist = { _ in events.append("add") }
        toolbox.recordWishlistFind = { album in events.append("find \(album.tralbumKey ?? "")") }
        let result = try await self.wishlistAdd(toolbox)
        #expect(result["status"] == "added")
        #expect(events == ["ready", "add", "find a1"])
    }

    @Test("A failed wishlist add records no find")
    func wishlistFailureRecordsNothing() async {
        let (toolbox, _) = self.signedInToolbox()
        toolbox.confirmWishlist = { _, _, _ in true }
        toolbox.addToBandcampWishlist = { _ in throw BandcampError.rejected("synthetic refusal") }
        toolbox.recordWishlistFind = { _ in Issue.record("No find for a failed add") }
        let envelope = await toolbox.execute(
            tool: "bandcamp_wishlist_add",
            argumentsJSON: #"{"url":"https://x.bandcamp.com/album/y"}"#,
            origin: .external(client: "claude")
        )
        #expect(!envelope.ok)
    }

    @Test("A release already on the wishlist skips the alert")
    func wishlistAlreadyThere() async throws {
        let (toolbox, _) = self.signedInToolbox()
        toolbox.isBandcampWishlisted = { _ in true }
        let result = try await self.wishlistAdd(toolbox)
        #expect(result["status"] == "already_wishlisted")
    }

    @Test("open_bandcamp fails when App Mode hides Bandcamp")
    func openBandcampHidden() async {
        let (toolbox, _) = self.makeToolbox()
        var opened: [URL] = []
        toolbox.openBandcampPage = { url in
            opened.append(url)
            return false
        }
        let envelope = await toolbox.execute(
            tool: "open_bandcamp",
            argumentsJSON: #"{"url":"https://x.bandcamp.com/album/y"}"#,
            origin: .external(client: "grok")
        )
        #expect(!envelope.ok)
        #expect(envelope.error?.code == "bandcamp_hidden")
        #expect(opened.count == 1)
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

    @Test("A wishlist request while Bandcamp is unreachable returns the reason without an alert or a request")
    func wishlistUnreachable() async throws {
        let (toolbox, _) = self.makeToolbox()
        toolbox.bandcampUnreachableReason = { "synthetic HTTP 429" }
        let envelope = await toolbox.execute(
            tool: "bandcamp_wishlist_add",
            argumentsJSON: #"{"url":"https://x.bandcamp.com/album/y"}"#,
            origin: .external(client: "claude")
        )
        #expect(envelope.ok)
        let result = try #require(envelope.result)
        #expect(result["status"] == "unreachable")
        #expect(result["message"]?.stringValue?.contains("synthetic HTTP 429") == true)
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
