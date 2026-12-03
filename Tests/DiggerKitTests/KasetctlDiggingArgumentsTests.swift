import DiggerKit
import Foundation
import Testing

@Suite("kasetctl digging verbs")
struct KasetctlDiggingArgumentsTests {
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

    @Test("memory joins the query and maps its flags")
    func memory() throws {
        let invocation = try self.parse(["memory", "basic", "channel", "--status", "liked", "--use", "peak", "--crate", "ID", "--limit", "5"])
        #expect(invocation.tool == .memorySearch)
        #expect(invocation.arguments == ["query": "basic channel", "status": "liked", "use": "peak", "crate_id": "ID", "limit": 5])
        #expect(try self.parse(["memory"]).arguments == .object([:]))
        #expect(invocation.timeout == 60)
    }

    @Test("memory-save maps switches and options")
    func memorySave() throws {
        let nowPlaying = try self.parse(["memory-save", "--now-playing", "--reason", "deep dub", "--source", "now_playing"])
        #expect(nowPlaying.tool == .memorySave)
        #expect(nowPlaying.arguments == ["from_now_playing": true, "reason": "deep dub", "source": "now_playing"])
        let video = try self.parse(["memory-save", "--video-id", "abc", "--title", "T", "--artist", "A", "--reason", "r", "--source", "s"])
        #expect(video.arguments == ["video_id": "abc", "title": "T", "artist": "A", "reason": "r", "source": "s"])
        let note = try self.parse(["memory-save", "--find", "ID", "--reason", "r", "--source", "s"])
        #expect(note.arguments == ["find_id": "ID", "reason": "r", "source": "s"])
        #expect(self.fails(["memory-save", "loose", "--reason", "r"]))
    }

    @Test("crate-suggest takes a crate id or --new, then find ids")
    func crateSuggest() throws {
        let existing = try self.parse(["crate-suggest", "CRATE", "F1", "F2", "--reason", "r", "--source", "s"])
        #expect(existing.tool == .crateSuggest)
        #expect(existing.arguments == ["crate_id": "CRATE", "find_ids": ["F1", "F2"], "reason": "r", "source": "s"])
        let new = try self.parse(["crate-suggest", "--new", "Sunday", "F1", "--reason", "r", "--source", "s"])
        #expect(new.arguments == ["new_crate_name": "Sunday", "find_ids": ["F1"], "reason": "r", "source": "s"])
        #expect(self.fails(["crate-suggest", "CRATE", "--reason", "r", "--source", "s"]))
        #expect(self.fails(["crate-suggest", "--reason", "r", "--source", "s"]))
    }

    @Test("like, influence, foryou and chores")
    func others() throws {
        let like = try self.parse(["like"])
        #expect(like.tool == .likeCurrent)
        #expect(like.timeout == 300)
        #expect(self.fails(["like", "https://x.bandcamp.com/album/y"]))

        let influence = try self.parse(["influence", "--section", "releases", "--heard", "--refresh", "--limit", "10"])
        #expect(influence.tool == .influenceList)
        #expect(influence.arguments == ["section": "releases", "unheard_only": false, "refresh": true, "limit": 10])
        #expect(influence.timeout == 180)

        let foryou = try self.parse(["foryou", "--refresh"])
        #expect(foryou.tool == .foryouList)
        #expect(foryou.arguments == ["refresh": true])

        let chores = try self.parse(["chores", "rank", "--scope", "memory", "--goal", "peak time", "--engine", "ollama"])
        #expect(chores.tool == .dataChores)
        #expect(chores.arguments == ["chore": "rank", "scope": "memory", "goal": "peak time", "engine": "ollama"])
        #expect(chores.timeout == 300)
        #expect(self.fails(["chores"]))
        #expect(self.fails(["chores", "rank", "dedup"]))
    }

    @Test("mcp is a mode without a tool")
    func mcp() throws {
        let invocation = try self.parse(["mcp"])
        #expect(invocation.mode == .mcp)
        #expect(invocation.tool == nil)
        #expect(self.fails(["mcp", "extra"]))
    }
}
