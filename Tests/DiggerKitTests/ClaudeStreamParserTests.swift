import DiggerKit
import Foundation
import Testing

@Suite("Claude stream parser")
struct ClaudeStreamParserTests {
    private func lines() throws -> [String] {
        try DiggerFixtures.text("claude-stream", extension: "ndjson")
            .split(separator: "\n")
            .map(String.init)
    }

    @Test("Init line reports subscription and dontAsk")
    func initInfo() throws {
        let first = try #require(self.lines().first)
        let info = try #require(ClaudeStreamParser.initInfo(first))
        #expect(info.apiKeySource == "none")
        #expect(info.permissionMode == "dontAsk")
        #expect(info.tools == ["Bash"])
        #expect(info.isSubscriptionDontAsk)
        #expect(ClaudeStreamParser.events(fromLine: first).isEmpty)
    }

    @Test("Init with an API key or bypass mode is rejected")
    func rejectedInit() {
        let apiKey = #"{"type":"system","subtype":"init","apiKeySource":"ANTHROPIC_API_KEY","permissionMode":"dontAsk","tools":["Bash"]}"#
        #expect(ClaudeStreamParser.initInfo(apiKey)?.isSubscriptionDontAsk == false)
        let bypass = #"{"type":"system","subtype":"init","apiKeySource":"none","permissionMode":"bypassPermissions","tools":["Bash"]}"#
        #expect(ClaudeStreamParser.initInfo(bypass)?.isSubscriptionDontAsk == false)
        #expect(ClaudeStreamParser.initInfo(#"{"type":"assistant"}"#) == nil)
    }

    @Test("Full stream maps to events in order")
    func fullStream() throws {
        var parser = ClaudeStreamParser()
        let events = try self.lines().flatMap { parser.parse(line: $0) }
        #expect(events == [
            .toolCall(toolUseID: "toolu_REDACTED_1", command: "ls /"),
            .toolCall(toolUseID: "toolu_REDACTED_2", command: "kasetctl now-playing"),
            .permissionDenied(toolUseID: "toolu_REDACTED_1", command: "ls /"),
            .toolResult(
                toolUseID: "toolu_REDACTED_1",
                output: "Permission to use Bash has been denied because Claude Code is running in don't ask mode.",
                isError: true
            ),
            .toolResult(
                toolUseID: "toolu_REDACTED_2",
                output: #"{"ok":true,"tool":"now_playing","result":{"source":"none","isPlaying":false}}"#,
                isError: false
            ),
            .text("Nothing is playing in Kaset right now."),
            .done(isError: false, result: "Nothing is playing in Kaset right now."),
        ])
    }

    @Test("Ignored and malformed lines produce nothing")
    func ignored() {
        #expect(ClaudeStreamParser.events(fromLine: #"{"type":"rate_limit_event"}"#).isEmpty)
        #expect(ClaudeStreamParser.events(fromLine: #"{"type":"system","subtype":"hook_started"}"#).isEmpty)
        #expect(ClaudeStreamParser.events(fromLine: "not json").isEmpty)
        #expect(ClaudeStreamParser.events(fromLine: "").isEmpty)
        let otherTool = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t","name":"Read","input":{"file_path":"/x"}}]}}"#
        #expect(ClaudeStreamParser.events(fromLine: otherTool).isEmpty)
    }

    @Test("Tool result content blocks and error results")
    func contentBlocks() {
        let blocks = #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t","content":[{"type":"text","text":"a"},{"type":"text","text":"b"}]}]}}"#
        #expect(ClaudeStreamParser.events(fromLine: blocks) == [.toolResult(toolUseID: "t", output: "a\nb", isError: false)])
        let failed = #"{"type":"result","subtype":"error_during_execution","is_error":true}"#
        #expect(ClaudeStreamParser.events(fromLine: failed) == [.done(isError: true, result: nil)])
    }

    @Test("Auth status keeps only the allowed fields")
    func authStatus() throws {
        let text = #"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty","subscriptionType":"max","email":"REDACTED","orgName":"REDACTED"}"#
        let status = try #require(ClaudeAuthStatus.parse(text))
        #expect(status.isSubscription)
        #expect(status.subscriptionType == "max")
        let apiKey = try #require(ClaudeAuthStatus.parse(#"{"loggedIn":true,"authMethod":"api_key"}"#))
        #expect(!apiKey.isSubscription)
    }
}
