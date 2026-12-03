import DiggerKit
import Foundation
import Testing

@Suite("DIGGER data chores")
struct DiggerChoresTests {
    private static let items = [
        DiggerChoreItem(ref: "a", title: "Dub Siren", artist: "Rhythm & Sound", tags: ["dub", "ambient"]),
        DiggerChoreItem(ref: "b", title: "Warehouse Pressure (Original Mix)", artist: "Shed", tags: ["techno", "hard"]),
        DiggerChoreItem(ref: "c", title: "Warehouse Pressure", artist: "shed", tags: ["Techno"]),
        DiggerChoreItem(ref: "d", title: "Sunday Breeze", artist: "Rhythm & Sound", tags: ["dub"]),
    ]

    @Test("Built-in ranking puts goal matches first and keeps the order otherwise")
    func builtinRank() throws {
        let result = DiggerChores.builtin(DiggerChoreRequest(chore: .rank, goal: "peak-time hard techno"), items: Self.items)
        let ranked = try #require(result.ranked)
        #expect(ranked.map(\.ref) == ["b", "c", "a", "d"])
        #expect(ranked.first?.reason == "Matches hard, techno.")
        #expect(result.engine == DiggerChores.builtinEngine)
        let unranked = DiggerChores.builtin(DiggerChoreRequest(chore: .rank), items: Self.items)
        #expect(unranked.ranked?.map(\.ref) == ["a", "b", "c", "d"])
        #expect(unranked.note?.isEmpty == false)
    }

    @Test("Built-in dedup groups the same artist and title, ignoring case and mix names")
    func builtinDedup() {
        let result = DiggerChores.builtin(DiggerChoreRequest(chore: .dedup), items: Self.items)
        #expect(result.duplicates?.map { $0.map(\.ref) } == [["b", "c"]])
    }

    @Test("Built-in dedup keeps remixes, dubs and edits apart and ignores remaster and year tags")
    func builtinDedupVersions() {
        let items = [
            DiggerChoreItem(ref: "o", title: "Track (Original Mix)", artist: "Shed"),
            DiggerChoreItem(ref: "r", title: "Track (Function Remix)", artist: "Shed"),
            DiggerChoreItem(ref: "d", title: "Track (Dub)", artist: "Shed"),
            DiggerChoreItem(ref: "d2", title: "Track [dub]", artist: "SHED"),
            DiggerChoreItem(ref: "m", title: "Track (2012 Remaster)", artist: "Shed"),
            DiggerChoreItem(ref: "p", title: "Track", artist: "Shed"),
        ]
        let result = DiggerChores.builtin(DiggerChoreRequest(chore: .dedup), items: items)
        #expect(result.duplicates?.map { $0.map(\.ref) } == [["o", "m", "p"], ["d", "d2"]])
        #expect(DiggerChores.identityKey(artist: "Shed", title: "Track (Function Remix)") == "shed - track - function remix")
    }

    @Test("Built-in tags count each tag once per item")
    func builtinTags() {
        let result = DiggerChores.builtin(DiggerChoreRequest(chore: .tags), items: Self.items)
        #expect(result.tags == [
            DiggerChoreTag(tag: "dub", count: 2),
            DiggerChoreTag(tag: "techno", count: 2),
            DiggerChoreTag(tag: "ambient", count: 1),
            DiggerChoreTag(tag: "hard", count: 1),
        ])
        #expect(result.summary?.contains("4 items.") == true)
        #expect(DiggerChores.summary([]) == "The list is empty.")
        #expect(DiggerChores.summary(Self.items).contains("Rhythm & Sound (2)"))
    }

    @Test("The Ollama request asks for JSON with no tools and carries every ref")
    func ollamaRequest() throws {
        let request = DiggerChores.ollamaRequest(model: "qwen3.8:27b", request: DiggerChoreRequest(chore: .rank, goal: "warm-up"), items: Self.items)
        #expect(request.format == "json")
        #expect(request.tools.isEmpty)
        #expect(request.messages.first?.role == "system")
        let user = try #require(request.messages.last?.content)
        #expect(user.contains("warm-up"))
        for item in Self.items {
            #expect(user.contains("\"ref\":\"\(item.ref)\""))
        }
        let encoded = try JSONEncoder().encode(request)
        let json = try DiggerJSON(parsing: String(bytes: encoded, encoding: .utf8) ?? "")
        #expect(json["format"] == "json")
        #expect(json["stream"] == false)
    }

    @Test("Ollama answers keep only known refs and append the rest")
    func ollamaRank() throws {
        let content = #"{"ranked":[{"ref":"b","reason":"Peak-time energy."},{"ref":"zzz","reason":"made up"},{"ref":"b","reason":"again"}]}"#
        let result = try #require(DiggerChores.result(fromOllama: content, model: "qwen", request: DiggerChoreRequest(chore: .rank), items: Self.items))
        #expect(result.engine == "ollama:qwen")
        #expect(result.ranked?.map(\.ref) == ["b", "a", "c", "d"])
        #expect(result.ranked?.first?.reason == "Peak-time energy.")
    }

    @Test("Ollama dedup and summary answers are validated")
    func ollamaOther() throws {
        let dedup = try #require(DiggerChores.result(
            fromOllama: #"{"duplicates":[["b","c","x"],["a"],["c","d"]]}"#,
            model: "m",
            request: DiggerChoreRequest(chore: .dedup),
            items: Self.items
        ))
        #expect(dedup.duplicates?.map { $0.map(\.ref) } == [["b", "c"]])
        let summary = try #require(DiggerChores.result(
            fromOllama: #"{"summary":"  Dub and techno.  "}"#,
            model: "m",
            request: DiggerChoreRequest(chore: .tags),
            items: Self.items
        ))
        #expect(summary.summary == "Dub and techno.")
        #expect(summary.tags?.first?.tag == "dub")
    }

    @Test("Unusable Ollama answers return nil so Kaset falls back")
    func ollamaFallback() {
        let request = DiggerChoreRequest(chore: .rank)
        #expect(DiggerChores.result(fromOllama: "not json", model: "m", request: request, items: Self.items) == nil)
        #expect(DiggerChores.result(fromOllama: #"{"ranked":[{"ref":"nope"}]}"#, model: "m", request: request, items: Self.items) == nil)
        #expect(DiggerChores.result(fromOllama: #"{"summary":""}"#, model: "m", request: DiggerChoreRequest(chore: .summary), items: Self.items) == nil)
    }
}
