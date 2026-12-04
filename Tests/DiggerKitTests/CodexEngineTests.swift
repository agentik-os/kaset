import DiggerKit
import Foundation
import Testing

@Suite("Codex stream parser")
struct CodexStreamParserTests {
    private static let transcript = [
        #"{"type":"thread.started","thread_id":"01a23d97-cc13-7072-b2c1-dbf961f825a0"}"#,
        #"{"type":"turn.started"}"#,
        #"{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"I’ll check what’s playing.\n"}}"#,
        #"{"type":"item.started","item":{"id":"item_1","type":"mcp_tool_call","server":"kaset","tool":"now_playing","arguments":{},"result":null,"error":null,"status":"in_progress"}}"#,
        #"{"type":"item.completed","item":{"id":"item_1","type":"mcp_tool_call","server":"kaset","tool":"now_playing","arguments":{},"result":{"content":[{"type":"text","text":"{\"ok\": true, \"tool\": \"now_playing\"}"}],"structured_content":null},"error":null,"status":"completed"}}"#,
        #"{"type":"item.completed","item":{"id":"item_2","type":"agent_message","text":"Nothing is playing right now."}}"#,
        #"{"type":"turn.completed","usage":{"input_tokens":45343,"cached_input_tokens":44800,"output_tokens":86}}"#,
    ]

    private func events(_ lines: [String]) -> ([DiggerHelperEvent], CodexStreamParser) {
        var parser = CodexStreamParser()
        let events = lines.flatMap { parser.parse(line: $0) }
        return (events, parser)
    }

    @Test("A real codex exec --json turn maps to helper events")
    func realTurn() {
        let (events, parser) = self.events(Self.transcript)
        #expect(events == [
            .session("01a23d97-cc13-7072-b2c1-dbf961f825a0"),
            .started,
            .text("I’ll check what’s playing."),
            .toolCall(toolUseID: "item_1", command: "kasetctl call now_playing"),
            .toolResult(toolUseID: "item_1", output: #"{"ok": true, "tool": "now_playing"}"#, isError: false),
            .text("Nothing is playing right now."),
            .done(isError: false, result: nil),
        ])
        #expect(parser.threadID == "01a23d97-cc13-7072-b2c1-dbf961f825a0")
        #expect(parser.finished)
        #expect(parser.forbiddenItem == nil)
    }

    @Test("A failed MCP call and a failed turn are errors")
    func failures() {
        let (events, _) = self.events([
            #"{"type":"item.started","item":{"id":"item_1","type":"mcp_tool_call","server":"kaset","tool":"like_current","arguments":{},"status":"in_progress"}}"#,
            #"{"type":"item.completed","item":{"id":"item_1","type":"mcp_tool_call","server":"kaset","tool":"like_current","arguments":{},"result":null,"error":{"message":"MCP tool call requires approval, but approval policy is never"},"status":"failed"}}"#,
            #"{"type":"error","message":"Reconnecting... 1/5"}"#,
            #"{"type":"turn.failed","error":{"message":"usage limit reached"}}"#,
        ])
        #expect(events == [
            .toolCall(toolUseID: "item_1", command: "kasetctl call like_current"),
            .toolResult(toolUseID: "item_1", output: "MCP tool call requires approval, but approval policy is never", isError: true),
            .done(isError: true, result: "usage limit reached"),
        ])
    }

    @Test("Shell commands, file changes and other MCP servers are flagged once")
    func forbiddenItems() {
        let (events, parser) = self.events([
            #"{"type":"item.started","item":{"id":"item_3","type":"command_execution","command":"ls /","status":"in_progress"}}"#,
            #"{"type":"item.completed","item":{"id":"item_4","type":"file_change","changes":[]}}"#,
        ])
        #expect(events == [.permissionDenied(toolUseID: "item_3", command: "ls /")])
        #expect(parser.forbiddenItem == "ls /")
        let (other, otherParser) = self.events([
            #"{"type":"item.started","item":{"id":"item_5","type":"mcp_tool_call","server":"github","tool":"create_issue","arguments":{},"status":"in_progress"}}"#,
        ])
        #expect(other == [.permissionDenied(toolUseID: "item_5", command: "github create_issue")])
        #expect(otherParser.forbiddenItem != nil)
    }

    @Test("Tool call commands show the arguments")
    func commandText() {
        let (events, _) = self.events([
            #"{"type":"item.started","item":{"id":"i","type":"mcp_tool_call","server":"kaset","tool":"memory_search","arguments":{"query":"dub","limit":5},"status":"in_progress"}}"#,
        ])
        #expect(events == [.toolCall(toolUseID: "i", command: #"kasetctl call memory_search '{"limit":5,"query":"dub"}'"#)])
    }
}

@Suite("Codex command line")
struct CodexCommandTests {
    private func chat(resume: Bool, context: String? = "Nothing is playing.", model: String? = nil) -> DiggerHelperChat {
        DiggerHelperChat(
            id: "c1",
            sessionID: "01a23d97-cc13-7072-b2c1-dbf961f825a0",
            resume: resume,
            prompt: "find dub",
            context: context,
            engine: .codex,
            codexModel: model
        )
    }

    @Test("A first turn runs codex exec with only the kaset MCP server and no shell")
    func firstTurn() throws {
        let arguments = CodexCommand.arguments(for: self.chat(resume: false), kasetctl: "/Apps/Kaset.app/Contents/Helpers/kasetctl", bundleID: "com.example.kaset")
        #expect(Array(arguments.prefix(2)) == ["exec", "--json"])
        for flag in ["--ignore-user-config", "--ignore-rules", "--skip-git-repo-check"] {
            #expect(arguments.contains(flag), "\(flag)")
        }
        let disable = try #require(arguments.firstIndex(of: "--disable"))
        #expect(arguments[disable + 1] == "shell_tool")
        let overrides = arguments.indices.filter { arguments[$0] == "-c" }.map { arguments[$0 + 1] }
        #expect(overrides.contains(#"sandbox_mode="read-only""#))
        #expect(overrides.contains(#"approval_policy="never""#))
        #expect(overrides.contains(#"web_search="disabled""#))
        let disabled = Set(overrides.filter { $0.hasPrefix("features.") && $0.hasSuffix("=false") }.map { $0.dropFirst(9).dropLast(6) }.map(String.init))
        #expect(disabled == [
            "apps", "plugins", "remote_plugin", "tool_suggest", "skill_search", "image_generation", "view_image",
            "multi_agent", "multi_agent_v2", "browser_use", "browser_use_external", "computer_use", "in_app_browser",
            "standalone_web_search", "memories", "hooks", "goals",
        ])
        #expect(!overrides.contains { $0.hasPrefix("features.") && $0.hasSuffix("=true") })
        #expect(overrides.contains(#"mcp_servers.kaset.command="/Apps/Kaset.app/Contents/Helpers/kasetctl""#))
        #expect(overrides.contains(#"mcp_servers.kaset.args=["mcp"]"#))
        #expect(overrides.contains(#"mcp_servers.kaset.default_tools_approval_mode="approve""#))
        #expect(overrides.contains(#"mcp_servers.kaset.env.KASET_DIGGER_ORIGIN="codex""#))
        #expect(overrides.contains(#"mcp_servers.kaset.env.KASET_BUNDLE_ID="com.example.kaset""#))
        #expect(overrides.contains { $0.hasPrefix("developer_instructions=") && $0.contains("DIGGER") })
        #expect(!arguments.contains("resume"))
        #expect(!arguments.contains("--dangerously-bypass-approvals-and-sandbox"))
        #expect(!arguments.contains { $0.lowercased().contains("api_key") || $0.lowercased().contains("api-key") })
        #expect(arguments.suffix(2) == ["--", "Kaset context:\nNothing is playing.\n\nRequest: find dub"])
    }

    @Test("A completion-only chat gets no Kaset MCP server, no DIGGER instructions and no shell")
    func completionOnly() {
        let chat = DiggerHelperChat(id: "c1", sessionID: "s", resume: false, prompt: "json please", engine: .codex, codexModel: "gpt-6", toolsEnabled: false)
        let arguments = CodexCommand.arguments(for: chat, kasetctl: "/k", bundleID: "com.example.kaset")
        let overrides = arguments.indices.filter { arguments[$0] == "-c" }.map { arguments[$0 + 1] }
        #expect(!overrides.contains { $0.hasPrefix("mcp_servers.") })
        #expect(!overrides.contains { $0.hasPrefix("developer_instructions=") })
        #expect(overrides.contains(#"sandbox_mode="read-only""#))
        #expect(overrides.contains("features.apps=false"))
        #expect(arguments.contains("shell_tool"))
        #expect(arguments.suffix(2) == ["--", "json please"])
        #expect(arguments.contains("gpt-6"))
    }

    @Test("Later turns resume the Codex thread")
    func resume() {
        let arguments = CodexCommand.arguments(for: self.chat(resume: true, context: nil, model: "gpt-6"), kasetctl: "/k", bundleID: nil)
        #expect(Array(arguments.prefix(3)) == ["exec", "resume", "--json"])
        #expect(arguments.suffix(3) == ["--", "01a23d97-cc13-7072-b2c1-dbf961f825a0", "find dub"])
        let model = arguments.firstIndex(of: "-m")
        #expect(model.map { arguments[$0 + 1] } == "gpt-6")
        #expect(!arguments.contains { $0.contains("KASET_BUNDLE_ID") })
    }

    @Test("Bad model names are dropped")
    func badModel() {
        let arguments = CodexCommand.arguments(for: self.chat(resume: false, model: "gpt 6; rm"), kasetctl: "/k", bundleID: nil)
        #expect(!arguments.contains("-m"))
    }

    @Test("TOML strings escape quotes, backslashes and newlines")
    func toml() {
        #expect(CodexCommand.tomlString("a\"b\\c\nd\te") == #""a\"b\\c\nd\te""#)
        #expect(CodexCommand.tomlString("\u{01}") == #""\u0001""#)
        #expect(CodexCommand.tomlString("“x” ♥") == "\"“x” ♥\"")
    }

    @Test("codex login status and --version parsing")
    func auth() {
        #expect(CodexAuthStatus.parse("Logged in using ChatGPT\n").isSubscription)
        #expect(CodexAuthStatus.parse("Logged in using an API key - sk-REDACTED").method == .apiKey)
        #expect(!CodexAuthStatus.parse("Logged in using an API key - sk-REDACTED").isSubscription)
        #expect(CodexAuthStatus.parse("Not logged in").method == .none)
        #expect(CodexAuthStatus.version("codex-cli 0.173.0\n") == "0.173.0")
        #expect(CodexCommand.removedEnvironmentKeys.contains("OPENAI_API_KEY"))
        #expect(CodexCommand.removedEnvironmentKeys.contains("CODEX_API_KEY"))
    }
}
