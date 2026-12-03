import DiggerKit
import Foundation
import Testing

@Suite("kasetctl arguments")
struct KasetctlArgumentsTests {
    private func parse(_ argv: [String]) throws(KasetctlUsageError) -> KasetctlInvocation {
        try KasetctlArguments.parse(argv)
    }

    private func fails(_ argv: [String]) -> Bool {
        do {
            _ = try self.parse(argv)
            return false
        } catch {
            return !error.message.isEmpty
        }
    }

    @Test("Modes without a tool")
    func modes() throws {
        #expect(try self.parse([]).mode == .help)
        #expect(try self.parse(["--help"]).mode == .help)
        #expect(try self.parse(["help"]).mode == .help)
        #expect(try self.parse(["tools"]).mode == .listTools)
        #expect(try self.parse(["status"]).mode == .status)
    }

    @Test("call with and without JSON")
    func call() throws {
        let plain = try self.parse(["call", "now_playing"])
        #expect(plain.mode == .call)
        #expect(plain.tool == .nowPlaying)
        #expect(plain.arguments == .object([:]))
        let withJSON = try self.parse(["call", "bandcamp_search", #"{"query":"dub","limit":3}"#])
        #expect(withJSON.tool == .bandcampSearch)
        #expect(withJSON.arguments == ["query": "dub", "limit": 3])
        #expect(self.fails(["call", "buy_everything"]))
        #expect(self.fails(["call", "now_playing", "[1,2]"]))
        #expect(self.fails(["call", "now_playing", "{not json"]))
        #expect(self.fails(["call"]))
    }

    @Test("Read verbs")
    func readVerbs() throws {
        #expect(try self.parse(["now-playing"]).tool == .nowPlaying)
        #expect(try self.parse(["page"]).tool == .currentPage)

        let search = try self.parse(["search", "basic", "channel", "--kind", "label", "--limit", "5"])
        #expect(search.tool == .bandcampSearch)
        #expect(search.arguments == ["query": "basic channel", "kind": "label", "limit": 5])

        let release = try self.parse(["release", "https://x.bandcamp.com/album/y"])
        #expect(release.tool == .bandcampRelease)
        #expect(release.arguments == ["url": "https://x.bandcamp.com/album/y"])

        let artist = try self.parse(["artist", "https://x.bandcamp.com", "--limit=10"])
        #expect(artist.tool == .bandcampArtist)
        #expect(artist.arguments == ["url": "https://x.bandcamp.com", "limit": 10])

        #expect(try self.parse(["similar"]).arguments == .object([:]))
        #expect(try self.parse(["similar", "https://x.bandcamp.com/album/y"]).arguments == ["url": "https://x.bandcamp.com/album/y"])

        let discover = try self.parse(["discover", "--tag", "dub techno", "--format", "vinyl", "--slice", "new", "--limit", "7"])
        #expect(discover.tool == .bandcampDiscover)
        #expect(discover.arguments == ["tag": "dub techno", "format": "vinyl", "slice": "new", "limit": 7])

        let vinyl = try self.parse(["vinyl", "--artist", "Rhythm & Sound", "--title", "w/ Tikiman"])
        #expect(vinyl.tool == .findVinyl)
        #expect(vinyl.arguments == ["artist": "Rhythm & Sound", "title": "w/ Tikiman"])

        let music = try self.parse(["music-search", "rhythm", "&", "sound", "--limit", "3"])
        #expect(music.tool == .musicSearch)
        #expect(music.arguments == ["query": "rhythm & sound", "limit": 3])
    }

    @Test("Action verbs")
    func actionVerbs() throws {
        let play = try self.parse(["play", "https://x.bandcamp.com/album/y", "--track", "3"])
        #expect(play.tool == .playBandcamp)
        #expect(play.arguments == ["url": "https://x.bandcamp.com/album/y", "track": 3])

        #expect(try self.parse(["open", "https://x.bandcamp.com"]).tool == .openBandcamp)

        let musicPlay = try self.parse(["music-play", "a1", "b2", "--start", "2"])
        #expect(musicPlay.tool == .playMusic)
        #expect(musicPlay.arguments == ["videoIds": ["a1", "b2"], "startingAt": 2])

        let queue = try self.parse(["queue", "a1", "--next"])
        #expect(queue.tool == .queueMusic)
        #expect(queue.arguments == ["videoIds": ["a1"], "next": true])
        #expect(try self.parse(["queue", "a1"]).arguments == ["videoIds": ["a1"], "next": false])

        for (verb, action) in [("pause", "pause"), ("resume", "play"), ("toggle", "toggle"), ("next", "next"), ("previous", "previous")] {
            let invocation = try self.parse([verb])
            #expect(invocation.tool == .playback)
            #expect(invocation.arguments == ["action": .string(action)])
        }

        let buy = try self.parse(["where-to-buy", "--artist", "A", "--title", "T"])
        #expect(buy.tool == .openWhereToBuy)
        #expect(buy.arguments == ["artist": "A", "title": "T"])

        let wishlist = try self.parse(["wishlist-add", "https://x.bandcamp.com/album/y"])
        #expect(wishlist.tool == .bandcampWishlistAdd)
    }

    @Test("Global options anywhere")
    func globalOptions() throws {
        let invocation = try self.parse(["--bundle-id", "com.sertacozercan.Kaset.debug", "now-playing", "--pid", "42", "--timeout", "9"])
        #expect(invocation.bundleID == "com.sertacozercan.Kaset.debug")
        #expect(invocation.pid == 42)
        #expect(invocation.timeout == 9)
    }

    @Test("Default timeouts")
    func timeouts() throws {
        #expect(try self.parse(["search", "x"]).timeout == 60)
        #expect(try self.parse(["vinyl"]).timeout == 120)
        #expect(try self.parse(["similar"]).timeout == 120)
        #expect(try self.parse(["wishlist-add", "https://x.bandcamp.com/album/y"]).timeout == 300)
        #expect(try self.parse(["call", "find_vinyl"]).timeout == 120)
    }

    @Test("Usage errors")
    func usageErrors() {
        #expect(self.fails(["dance"]))
        #expect(self.fails(["search"]))
        #expect(self.fails(["search", "x", "--format", "vinyl"]))
        #expect(self.fails(["search", "x", "--limit", "many"]))
        #expect(self.fails(["search", "x", "--limit"]))
        #expect(self.fails(["release"]))
        #expect(self.fails(["release", "a", "b"]))
        #expect(self.fails(["play", "https://x.bandcamp.com/album/y", "--next"]))
        #expect(self.fails(["music-play"]))
        #expect(self.fails(["now-playing", "extra"]))
        #expect(self.fails(["status", "--pid", "abc"]))
        #expect(self.fails(["status", "--timeout", "-1"]))
        #expect(self.fails(["tools", "extra"]))
    }

    @Test("Usage text lists every verb")
    func usageListsVerbs() {
        for verb in KasetctlArguments.verbs {
            #expect(KasetctlArguments.usage.contains(verb), "\(verb)")
        }
    }
}
