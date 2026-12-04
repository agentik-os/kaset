import DiggerKit
import Foundation
import Testing

@Suite("AI structured output and Ollama setup")
struct AIStructuredOutputTests {
    @Test("JSON is found inside prose and code fences, braces inside strings are ignored")
    func extraction() throws {
        let text = """
        Sure, here it is:
        ```json
        {"themes": ["loss {and} return"], "mood": "wistful", "explanation": "A synthetic answer."}
        ```
        """
        let lyrics = try AIJSON.decode(AILyricsJSON.self, from: text)
        #expect(lyrics.themes == ["loss {and} return"])
        #expect(lyrics.mood == "wistful")
    }

    @Test("The last decodable object wins when the model thinks out loud first")
    func lastObjectWins() throws {
        let text = #"{"draft": true} then {"action": "play", "subject": "synthetic jazz"}"#
        let command = try AIJSON.decode(AICommandJSON.self, from: text)
        #expect(command.action == "play")
        #expect(command.subject == "synthetic jazz")
        #expect(command.artist.isEmpty)
    }

    @Test("No JSON and wrong shapes fail clearly")
    func failures() {
        #expect(throws: AIJSONError.noJSONObject) {
            try AIJSON.decode(AILyricsJSON.self, from: "no json here")
        }
        #expect(throws: AIJSONError.self) {
            try AIJSON.decode(AILyricsJSON.self, from: #"{"mood": 3}"#)
        }
    }

    @Test("Every feature's instructions ask for JSON only and name its keys")
    func instructions() {
        for feature in AIFeature.allCases {
            let text = AIJSON.instructions(for: feature)
            #expect(text.contains("exactly one JSON object"))
        }
        #expect(AIJSON.instructions(for: .commandBar).contains("\"action\""))
        #expect(AIJSON.instructions(for: .lyricsExplanation).contains("\"themes\""))
        #expect(AIJSON.instructions(for: .queueAnalysis).contains("\"summary\""))
        #expect(AIJSON.instructions(for: .playlistRefinement).contains("\"removals\""))
    }

    @Test("Queue and playlist answers tolerate missing optional keys")
    func tolerantDecoding() throws {
        let queue = try AIJSON.decode(AIQueueJSON.self, from: #"{"summary": "Synthetic flow."}"#)
        #expect(queue.highlights.isEmpty)
        let playlist = try AIJSON.decode(AIPlaylistJSON.self, from: #"{"reasoning": "Synthetic."}"#)
        #expect(playlist.removals.isEmpty)
        #expect(playlist.reorderedIds == nil)
    }

    @Test("Playlist changes keep only shown IDs, drop an incomplete reorder and keep unshown tracks after a reorder")
    func playlistRestriction() {
        let ids = ["a", "b", "c"]
        let json = AIPlaylistJSON(removals: ["b", "zz"], reorderedIds: ["c", "a"], reasoning: "Synthetic.")
        let restricted = json.restricted(shown: ids, all: ids)
        #expect(restricted.removals == ["b"])
        #expect(restricted.reorderedIds == nil)
        let full = AIPlaylistJSON(removals: [], reorderedIds: ["c", "b", "a"], reasoning: "Synthetic.").restricted(shown: ids, all: ids)
        #expect(full.reorderedIds == ["c", "b", "a"])
        let long = ["a", "b", "c", "d", "e"]
        let partial = AIPlaylistJSON(removals: ["d"], reorderedIds: ["b", "a", "c"], reasoning: "Synthetic.")
            .restricted(shown: Array(long.prefix(3)), all: long)
        #expect(partial.reorderedIds == ["b", "a", "c", "d", "e"])
        #expect(partial.removals.isEmpty)
    }

    @Test("Embedding models never count as a chat model or as Qwen")
    func embeddingModelsExcluded() {
        let tags = OllamaTags(models: [
            OllamaTags.Model(name: "qwen3-embedding:latest", capabilities: ["embedding"]),
            OllamaTags.Model(name: "nomic-embed-text:latest"),
        ])
        #expect(OllamaSetupState.qwenModel(in: tags) == nil)
        #expect(OllamaSetupState.resolve(reachable: true, appInstalled: true, tags: tags, selectedModel: nil) == .qwenMissing(otherModel: nil))
        #expect(OllamaSetupState.resolve(reachable: true, appInstalled: true, tags: tags, selectedModel: "qwen3-embedding:latest") == .qwenMissing(otherModel: nil))
    }

    private static func tags(_ names: [String]) -> OllamaTags {
        OllamaTags(models: names.map { OllamaTags.Model(name: $0, capabilities: ["completion", "tools"]) })
    }

    @Test("Setup state: Ollama missing, stopped, no Qwen, ready")
    func setupStates() {
        #expect(OllamaSetupState.resolve(reachable: false, appInstalled: false, tags: nil, selectedModel: nil) == .ollamaMissing)
        #expect(OllamaSetupState.resolve(reachable: false, appInstalled: true, tags: nil, selectedModel: nil) == .ollamaStopped)
        #expect(OllamaSetupState.resolve(reachable: true, appInstalled: true, tags: Self.tags([]), selectedModel: nil) == .qwenMissing(otherModel: nil))
        let other = OllamaSetupState.resolve(reachable: true, appInstalled: false, tags: Self.tags(["gpt-oss:20b"]), selectedModel: nil)
        #expect(other == .qwenMissing(otherModel: "gpt-oss:20b"))
        #expect(other.offersQwenInstall)
        #expect(other.featureModel == "gpt-oss:20b")
        let ready = OllamaSetupState.resolve(reachable: true, appInstalled: true, tags: Self.tags(["gpt-oss:20b", "qwen3.8:27b"]), selectedModel: nil)
        #expect(ready == .ready(model: "qwen3.8:27b"))
        #expect(!ready.offersQwenInstall)
        #expect(OllamaSetupState.ollamaMissing.featureModel == nil)
    }

    @Test("The selected model wins; Qwen is offered only when no Qwen model is installed")
    func selectedModel() {
        let tags = Self.tags(["qwen-unlocked:latest", "qwen3.8:27b", "gpt-oss:20b"])
        #expect(OllamaSetupState.resolve(reachable: true, appInstalled: true, tags: tags, selectedModel: "qwen-unlocked:latest") == .ready(model: "qwen-unlocked:latest"))
        #expect(OllamaSetupState.resolve(reachable: true, appInstalled: true, tags: tags, selectedModel: "gpt-oss:20b") == .ready(model: "gpt-oss:20b"))
        let noQwen = Self.tags(["gpt-oss:20b", "llama3:8b"])
        #expect(OllamaSetupState.resolve(reachable: true, appInstalled: true, tags: noQwen, selectedModel: "llama3:8b") == .qwenMissing(otherModel: "llama3:8b"))
        #expect(OllamaSetupState.resolve(reachable: true, appInstalled: true, tags: tags, selectedModel: "removed:1b") == .ready(model: "qwen3.8:27b"))
    }

    @Test("Pull progress lines parse into status, bytes and a fraction")
    func pullProgress() throws {
        let line = #"{"status":"pulling abc","digest":"sha256:synthetic","total":2000,"completed":500}"#
        let progress = try #require(OllamaPullProgress.parse(line: line))
        #expect(progress.status == "pulling abc")
        #expect(progress.fraction == 0.25)
        #expect(!progress.isSuccess)
        #expect(OllamaPullProgress.parse(line: #"{"status":"success"}"#)?.isSuccess == true)
        #expect(OllamaPullProgress.parse(line: "  ") == nil)
        #expect(OllamaPullProgress.parse(line: #"{"error":"synthetic failure"}"#)?.error == "synthetic failure")
        #expect(OllamaPullProgress(status: "x", total: 0, completed: 1).fraction == nil)
    }

    @Test("JSON generation sends no tools and asks Ollama for JSON")
    func generationRequestShape() throws {
        let request = OllamaChatRequest(model: "qwen3.8:27b", messages: [.system("s"), .user("u")], tools: [], format: "json")
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        #expect(object["format"] as? String == "json")
        #expect((object["tools"] as? [Any])?.isEmpty == true)
    }
}
