import DiggerKit
import Foundation
import Testing

@Suite("DIGGER digging tool arguments")
struct DiggerDiggingArgumentsTests {
    private static let findID = "6B1F2C64-0F4B-4E43-9E3C-1A2B3C4D5E6F"
    private static let otherID = "0D7E3B39-6C1E-4F42-8A58-55A0E1C2B3D4"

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

    @Test("memory_search defaults, filters and the 50-result cap")
    func memorySearch() throws {
        #expect(try self.parse("memory_search", .null) == .memorySearch(DiggerMemoryQuery()))
        let id = try #require(UUID(uuidString: Self.findID))
        let call = try self.parse("memory_search", [
            "query": " dub ",
            "status": "TO_RELISTEN",
            "use": "home_listening",
            "crate_id": .string(Self.findID),
            "include_crates": false,
            "limit": 99,
        ])
        #expect(call == .memorySearch(DiggerMemoryQuery(
            query: "dub",
            status: .toRelisten,
            use: .homeListening,
            crateID: id,
            includeCrates: false,
            limit: 50
        )))
        #expect(self.errorCode("memory_search", ["status": "favourite"]) == DiggerToolError.Code.invalidArgument)
        #expect(self.errorCode("memory_search", ["crate_id": "abc"]) == DiggerToolError.Code.invalidArgument)
    }

    @Test("memory_save needs one target, a reason and a source")
    func memorySave() throws {
        let call = try self.parse("memory_save", ["video_id": "abc_DEF-1", "title": "Track", "reason": "Deep", "source": "music_search"])
        #expect(call == .memorySave(DiggerMemorySave(target: .videoID("abc_DEF-1"), title: "Track", reason: "Deep", source: "music_search")))
        let nowPlaying = try self.parse("memory_save", ["from_now_playing": true, "reason": "r", "source": "s"])
        #expect(nowPlaying == .memorySave(DiggerMemorySave(target: .nowPlaying, reason: "r", source: "s")))
        let note = try self.parse("memory_save", ["find_id": .string(Self.findID), "reason": "r", "source": "s"])
        #expect(try note == .memorySave(DiggerMemorySave(target: .existing(#require(UUID(uuidString: Self.findID))), reason: "r", source: "s")))

        #expect(self.errorCode("memory_save", ["from_now_playing": true, "source": "s"]) == DiggerToolError.Code.missingArgument)
        #expect(self.errorCode("memory_save", ["from_now_playing": true, "reason": "r"]) == DiggerToolError.Code.missingArgument)
        #expect(self.errorCode("memory_save", ["reason": "r", "source": "s"]) == DiggerToolError.Code.invalidArgument)
        #expect(self.errorCode("memory_save", ["from_now_playing": true, "video_id": "abc", "reason": "r", "source": "s"])
            == DiggerToolError.Code.invalidArgument)
        #expect(self.errorCode("memory_save", ["video_id": "a b", "reason": "r", "source": "s"]) == DiggerToolError.Code.invalidArgument)
        let longReason = DiggerJSON.string(String(repeating: "x", count: 501))
        #expect(self.errorCode("memory_save", ["from_now_playing": true, "reason": longReason, "source": "s"]) == DiggerToolError.Code.invalidArgument)
    }

    @Test("memory_save accepts Bandcamp, YouTube, YouTube Music and Discogs URLs only")
    func memorySaveURLs() throws {
        let bandcamp = try self.parse("memory_save", ["url": "https://x.bandcamp.com/album/y?from=search#t", "reason": "r", "source": "s"])
        #expect(try bandcamp == .memorySave(DiggerMemorySave(
            target: .url(#require(URL(string: "https://x.bandcamp.com/album/y"))),
            reason: "r",
            source: "s"
        )))
        for url in ["https://music.youtube.com/watch?v=abc", "https://www.youtube.com/watch?v=abc", "https://youtu.be/abc", "https://www.discogs.com/release/123-X"] {
            #expect(self.errorCode("memory_save", ["url": .string(url), "reason": "r", "source": "s"]) == nil, "\(url)")
        }
        for url in ["http://x.bandcamp.com/album/y", "https://evil.example/album/y", "https://www.youtube.com.evil.example/watch?v=a", "javascript:alert(1)"] {
            #expect(self.errorCode("memory_save", ["url": .string(url), "reason": "r", "source": "s"]) == DiggerToolError.Code.invalidArgument, "\(url)")
        }
    }

    @Test("Memory URLs give video and Discogs ids")
    func memoryURLIDs() throws {
        #expect(try DiggerMemoryURL.videoID(in: #require(URL(string: "https://music.youtube.com/watch?v=abc_1&list=x"))) == "abc_1")
        #expect(try DiggerMemoryURL.videoID(in: #require(URL(string: "https://youtu.be/xyz"))) == "xyz")
        #expect(try DiggerMemoryURL.videoID(in: #require(URL(string: "https://x.bandcamp.com/track/y"))) == nil)
        #expect(try DiggerMemoryURL.discogsReleaseID(in: #require(URL(string: "https://www.discogs.com/release/27035937-Various-Capitulo-II"))) == 27_035_937)
        #expect(try DiggerMemoryURL.isMusicHost(#require(URL(string: "https://music.youtube.com/watch?v=a"))))
    }

    @Test("crate_suggest takes a crate id or a new name and 1 to 25 find ids")
    func crateSuggest() throws {
        let find = try #require(UUID(uuidString: Self.findID))
        let crate = try #require(UUID(uuidString: Self.otherID))
        let existing = try self.parse("crate_suggest", [
            "crate_id": .string(Self.otherID),
            "find_ids": [.string(Self.findID), .string(Self.findID)],
            "reason": "r",
            "source": "s",
        ])
        #expect(existing == .crateSuggest(DiggerCrateSuggestion(crate: .existing(crate), findIDs: [find], reason: "r", source: "s")))
        let new = try self.parse("crate_suggest", ["new_crate_name": "Sunday", "find_ids": .string(Self.findID), "reason": "r", "source": "s"])
        #expect(new == .crateSuggest(DiggerCrateSuggestion(crate: .new(name: "Sunday"), findIDs: [find], reason: "r", source: "s")))

        #expect(self.errorCode("crate_suggest", ["find_ids": [.string(Self.findID)], "reason": "r", "source": "s"]) == DiggerToolError.Code.missingArgument)
        #expect(self.errorCode("crate_suggest", ["new_crate_name": "x", "find_ids": [], "reason": "r", "source": "s"]) == DiggerToolError.Code.invalidArgument)
        #expect(self.errorCode("crate_suggest", ["new_crate_name": "x", "find_ids": ["nope"], "reason": "r", "source": "s"]) == DiggerToolError.Code.invalidArgument)
        let tooMany = DiggerJSON.array((0 ..< 26).map { _ in .string(UUID().uuidString) })
        #expect(self.errorCode("crate_suggest", ["new_crate_name": "x", "find_ids": tooMany, "reason": "r", "source": "s"]) == DiggerToolError.Code.invalidArgument)
        #expect(self.errorCode("crate_suggest", [
            "crate_id": .string(Self.otherID),
            "new_crate_name": "x",
            "find_ids": [.string(Self.findID)],
            "reason": "r",
            "source": "s",
        ]) == DiggerToolError.Code.invalidArgument)
    }

    @Test("like_current ignores nothing and needs nothing")
    func likeCurrent() throws {
        #expect(try self.parse("like_current", .null) == .likeCurrent)
        #expect(try self.parse("like_current", [:]) == .likeCurrent)
    }

    @Test("influence_list and foryou_list defaults")
    func lists() throws {
        #expect(try self.parse("influence_list", .null) == .influenceList(DiggerInfluenceQuery()))
        #expect(try self.parse("influence_list", ["section": "influences", "unheard_only": false, "refresh": "true", "limit": 80])
            == .influenceList(DiggerInfluenceQuery(section: .influences, unheardOnly: false, refresh: true, limit: 50)))
        #expect(try self.parse("foryou_list", .null) == .foryouList(limit: 20, refresh: false))
        #expect(try self.parse("foryou_list", ["limit": 5, "refresh": true]) == .foryouList(limit: 5, refresh: true))
    }

    @Test("data_chores needs a chore")
    func chores() throws {
        #expect(try self.parse("data_chores", ["chore": "rank", "goal": "peak time"])
            == .dataChores(DiggerChoreRequest(chore: .rank, goal: "peak time")))
        #expect(try self.parse("data_chores", ["chore": "dedup", "scope": "foryou", "engine": "builtin", "limit": 60])
            == .dataChores(DiggerChoreRequest(chore: .dedup, scope: .foryou, engine: .builtin, limit: 50)))
        #expect(self.errorCode("data_chores", .null) == DiggerToolError.Code.missingArgument)
        #expect(self.errorCode("data_chores", ["chore": "delete"]) == DiggerToolError.Code.invalidArgument)
    }
}
