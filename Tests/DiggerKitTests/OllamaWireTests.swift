import DiggerKit
import Foundation
import Testing

@Suite("Ollama wire types")
struct OllamaWireTests {
    @Test("Chat request encodes stream false, think false, keep_alive and every tool")
    func encodeRequest() throws {
        let request = OllamaChatRequest(model: "qwen3.8:27b", messages: [
            .system("You are DIGGER."),
            .user("Search Bandcamp for Basic Channel"),
            .tool(name: "bandcamp_search", callID: "call_1", content: #"{"ok":true}"#),
        ])
        let data = try JSONEncoder().encode(request)
        let json = try DiggerJSON(parsing: String(bytes: data, encoding: .utf8) ?? "")
        #expect(json["model"] == "qwen3.8:27b")
        #expect(json["stream"] == false)
        #expect(json["think"] == false)
        #expect(json["keep_alive"] == "10m")
        let tools = try #require(json["tools"]?.arrayValue)
        #expect(tools.count == DiggerTool.allCases.count)
        #expect(tools.first?["type"] == "function")
        #expect(tools.first?["function"]?["name"] == "now_playing")
        #expect(tools.first?["function"]?["parameters"]?["type"] == "object")
        let toolMessage = try #require(json["messages"]?[2])
        #expect(toolMessage["role"] == "tool")
        #expect(toolMessage["tool_name"] == "bandcamp_search")
        #expect(toolMessage["tool_call_id"] == "call_1")
        #expect(json["messages"]?[0]?["tool_calls"] == nil)
        #expect(json["format"] == nil)
    }

    @Test("Decodes the verified tool-call response")
    func decodeResponse() throws {
        let data = try DiggerFixtures.data("ollama-chat-tool-call", extension: "json")
        let response = try JSONDecoder().decode(OllamaChatResponse.self, from: data)
        #expect(response.done == true)
        #expect(response.doneReason == "stop")
        #expect(response.message.role == "assistant")
        #expect(response.message.content.isEmpty)
        let call = try #require(response.message.toolCalls?.first)
        #expect(call.id?.hasPrefix("call_") == true)
        #expect(call.function.index == 0)
        #expect(call.function.name == "bandcamp_search")
        #expect(call.function.arguments == ["query": "Basic Channel"])
        let parsed = try DiggerToolCall.parse(tool: call.function.name, arguments: call.function.arguments)
        #expect(parsed == .bandcampSearch(query: "Basic Channel", kind: .any, limit: 10))
    }

    @Test("Arguments sent as a JSON string are parsed")
    func stringArguments() throws {
        let text = #"{"role":"assistant","content":"","tool_calls":[{"function":{"name":"playback","arguments":"{\"action\":\"pause\"}"}}]}"#
        let message = try JSONDecoder().decode(OllamaMessage.self, from: Data(text.utf8))
        #expect(message.toolCalls?.first?.function.arguments == ["action": "pause"])
    }

    @Test("Default model prefers qwen<digit> among tool-capable models")
    func defaultModel() throws {
        let data = try DiggerFixtures.data("ollama-tags", extension: "json")
        let tags = try JSONDecoder().decode(OllamaTags.self, from: data)
        #expect(tags.models.count == 4)
        #expect(tags.models.filter(\.supportsTools).count == 3)
        #expect(OllamaWire.defaultModel(from: tags) == "qwen3.8:27b")
    }

    @Test("Default model fallbacks")
    func defaultModelFallbacks() {
        let onlyUnlocked = OllamaTags(models: [
            .init(name: "qwen-unlocked:latest", capabilities: ["tools"]),
            .init(name: "gpt-oss:20b", capabilities: ["tools"]),
        ])
        #expect(OllamaWire.defaultModel(from: onlyUnlocked) == "qwen-unlocked:latest")
        let noQwen = OllamaTags(models: [
            .init(name: "llama3.3:70b", capabilities: ["tools"]),
            .init(name: "gpt-oss:20b", capabilities: ["tools"]),
            .init(name: "qwen3:8b", capabilities: ["completion"]),
        ])
        #expect(OllamaWire.defaultModel(from: noQwen) == "llama3.3:70b")
        #expect(OllamaWire.defaultModel(from: OllamaTags(models: [.init(name: "qwen3:8b")])) == nil)
        let ties = OllamaTags(models: [
            .init(name: "qwen3:8b", capabilities: ["tools"]),
            .init(name: "qwen3:32b", capabilities: ["tools"]),
        ])
        #expect(OllamaWire.defaultModel(from: ties) == "qwen3:8b")
    }
}
