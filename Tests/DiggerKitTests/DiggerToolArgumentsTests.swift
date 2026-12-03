import DiggerKit
import Foundation
import Testing

@Suite("DIGGER tool arguments")
struct DiggerToolArgumentsTests {
    private func parse(_ tool: String, _ arguments: DiggerJSON) throws(DiggerToolError) -> DiggerToolCall {
        try DiggerToolCall.parse(tool: tool, arguments: arguments)
    }

    private func errorCode(_ tool: String, _ arguments: DiggerJSON) -> String? {
        do {
            _ = try self.parse(tool, arguments)
            return nil
        } catch {
            return error.code
        }
    }

    @Test("Search defaults and clamping")
    func searchDefaults() throws {
        #expect(try self.parse("bandcamp_search", ["query": " basic channel "]) == .bandcampSearch(query: "basic channel", kind: .any, limit: 10))
        #expect(try self.parse("bandcamp_search", ["query": "x", "kind": "label", "limit": 99]) == .bandcampSearch(query: "x", kind: .label, limit: 25))
        #expect(try self.parse("bandcamp_search", ["query": "x", "limit": 0]) == .bandcampSearch(query: "x", kind: .any, limit: 1))
        #expect(try self.parse("bandcamp_search", ["query": "x", "limit": "5"]) == .bandcampSearch(query: "x", kind: .any, limit: 5))
    }

    @Test("Discover defaults")
    func discoverDefaults() throws {
        #expect(try self.parse("bandcamp_discover", .null) == .bandcampDiscover(tag: nil, format: .all, slice: .top, limit: 20))
        #expect(try self.parse("bandcamp_discover", ["tag": "dub", "format": "vinyl", "slice": "new"]) ==
            .bandcampDiscover(tag: "dub", format: .vinyl, slice: .new, limit: 20))
    }

    @Test("Artist limit defaults to 25")
    func artistDefault() throws {
        let url = try #require(URL(string: "https://label.bandcamp.com"))
        #expect(try self.parse("bandcamp_artist", ["url": "https://label.bandcamp.com"]) == .bandcampArtist(url: url, limit: 25))
    }

    @Test("Error codes")
    func errorCodes() {
        #expect(self.errorCode("nope", [:]) == "unknown_tool")
        #expect(self.errorCode("bandcamp_search", [:]) == "missing_argument")
        #expect(self.errorCode("bandcamp_search", ["query": 5]) == "invalid_argument")
        #expect(self.errorCode("bandcamp_search", ["query": "x", "kind": "fan"]) == "invalid_argument")
        #expect(self.errorCode("bandcamp_search", ["query": "x", "limit": true]) == "invalid_argument")
        #expect(self.errorCode("bandcamp_search", "not an object") == "invalid_argument")
        #expect(self.errorCode("playback", [:]) == "missing_argument")
        #expect(self.errorCode("playback", ["action": "stop"]) == "invalid_argument")
        #expect(self.errorCode("play_bandcamp", ["url": "https://x.bandcamp.com/album/y", "track": 0]) == "invalid_argument")
    }

    @Test("Bandcamp URLs: accepted, normalized and stripped")
    func bandcampURLAccepted() throws {
        let call = try self.parse("bandcamp_release", ["url": "https://Artist.Bandcamp.com/album/name?from=search#t1"])
        #expect(try call == .bandcampRelease(url: #require(URL(string: "https://artist.bandcamp.com/album/name"))))
        #expect(try DiggerBandcampURL.validate("https://bandcamp.com/somefan").absoluteString == "https://bandcamp.com/somefan")
    }

    @Test("Bandcamp URLs: rejected")
    func bandcampURLRejected() {
        #expect(self.errorCode("bandcamp_release", ["url": "http://x.bandcamp.com/album/y"]) == "not_bandcamp_url")
        #expect(self.errorCode("bandcamp_release", ["url": "https://music.example.com/album/y"]) == "not_bandcamp_url")
        #expect(self.errorCode("bandcamp_release", ["url": "https://evilbandcamp.com/album/y"]) == "not_bandcamp_url")
        #expect(self.errorCode("bandcamp_release", ["url": "https://x.bandcamp.com.evil.com/album/y"]) == "not_bandcamp_url")
        #expect(self.errorCode("bandcamp_release", ["url": "https://user@x.bandcamp.com/album/y"]) == "not_bandcamp_url")
        #expect(self.errorCode("bandcamp_release", ["url": "file:///etc/hosts"]) == "not_bandcamp_url")
        #expect(self.errorCode("bandcamp_release", [:]) == "missing_argument")
    }

    @Test("Similar URL is optional")
    func similarOptional() throws {
        #expect(try self.parse("bandcamp_similar", [:]) == .bandcampSimilar(url: nil))
        #expect(try self.parse("bandcamp_similar", ["url": ""]) == .bandcampSimilar(url: nil))
    }

    @Test("Video IDs: charset, clamping, single string and start index")
    func videoIDs() throws {
        #expect(try self.parse("play_music", ["videoIds": ["abc_DEF-1"]]) == .playMusic(videoIDs: ["abc_DEF-1"], startingAt: 1))
        #expect(try self.parse("queue_music", ["videoIds": "abc", "next": true]) == .queueMusic(videoIDs: ["abc"], next: true))
        let many = DiggerJSON.array((0 ..< 60).map { .string("id\($0)") })
        guard case let .playMusic(ids, _) = try self.parse("play_music", ["videoIds": many]) else {
            Issue.record("Expected playMusic")
            return
        }
        #expect(ids.count == 50)
        #expect(self.errorCode("play_music", ["videoIds": ["bad id"]]) == "invalid_argument")
        #expect(self.errorCode("play_music", ["videoIds": ["../x"]]) == "invalid_argument")
        #expect(self.errorCode("play_music", ["videoIds": []]) == "invalid_argument")
        #expect(self.errorCode("play_music", ["videoIds": ["a", "b"], "startingAt": 3]) == "invalid_argument")
        #expect(self.errorCode("play_music", [:]) == "missing_argument")
        #expect(self.errorCode("queue_music", ["videoIds": ["a"], "next": "maybe"]) == "invalid_argument")
    }

    @Test("Playback and vinyl")
    func playbackAndVinyl() throws {
        #expect(try self.parse("playback", ["action": "Next"]) == .playback(action: .next))
        #expect(try self.parse("find_vinyl", [:]) == .findVinyl(artist: nil, title: nil))
        #expect(try self.parse("open_where_to_buy", ["artist": "Rhythm & Sound", "title": " "]) ==
            .openWhereToBuy(artist: "Rhythm & Sound", title: nil))
    }

    @Test("Wishlist needs a Bandcamp URL")
    func wishlist() throws {
        let url = try #require(URL(string: "https://x.bandcamp.com/track/y"))
        #expect(try self.parse("bandcamp_wishlist_add", ["url": "https://x.bandcamp.com/track/y"]) == .bandcampWishlistAdd(url: url))
        #expect(self.errorCode("bandcamp_wishlist_add", ["url": "https://shop.example.com/x"]) == "not_bandcamp_url")
    }

    @Test("Envelope JSON round-trip")
    func envelope() throws {
        let failure = DiggerToolEnvelope.failure(tool: "x", error: .unknownTool("x"))
        let decoded = try DiggerToolEnvelope(jsonString: failure.jsonString)
        #expect(decoded == failure)
        #expect(!decoded.ok)
        let success = DiggerToolEnvelope.success(tool: "now_playing", payload: DiggerNowPlaying.nothing)
        #expect(success.ok)
        #expect(success.result?["source"] == "none")
        let payload = try #require(success.result.flatMap { DiggerToolPayload(tool: .nowPlaying, result: $0) })
        #expect(payload == .nowPlaying(.nothing))
    }
}
