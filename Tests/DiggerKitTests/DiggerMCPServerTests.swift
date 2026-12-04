import DiggerKit
import Foundation
import Testing

@Suite("DIGGER MCP server")
struct DiggerMCPServerTests {
    private func reply(_ line: String, calls: inout [(DiggerTool, DiggerJSON)]) throws -> DiggerJSON? {
        var recorded: [(DiggerTool, DiggerJSON)] = []
        let text = DiggerMCPServer.handle(line: line, version: "test") { tool, arguments in
            recorded.append((tool, arguments))
            return .success(tool: tool.rawValue, result: ["status": "ok"])
        }
        calls += recorded
        return try text.map { try DiggerJSON(parsing: $0) }
    }

    private func reply(_ line: String) throws -> DiggerJSON? {
        var calls: [(DiggerTool, DiggerJSON)] = []
        return try self.reply(line, calls: &calls)
    }

    @Test("initialize answers the requested protocol version and the tools capability")
    func initialize() throws {
        let response = try #require(try self.reply(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}}}"#))
        #expect(response["id"] == 1)
        #expect(response["result"]?["protocolVersion"] == "2025-06-18")
        #expect(response["result"]?["serverInfo"]?["name"] == "kaset")
        #expect(response["result"]?["capabilities"]?["tools"] != nil)
        let future = try #require(try self.reply(#"{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"2099-01-01"}}"#))
        #expect(future["result"]?["protocolVersion"] == .string(DiggerMCPServer.defaultProtocolVersion))
    }

    @Test("Notifications get no reply and unknown methods get method-not-found")
    func notificationsAndUnknown() throws {
        #expect(try self.reply(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        let discover = try #require(try self.reply(#"{"jsonrpc":"2.0","id":0,"method":"server/discover","params":{}}"#))
        #expect(discover["error"]?["code"] == .number(Double(DiggerMCPServer.ErrorCode.methodNotFound)))
        #expect(discover["id"] == 0)
        let parse = try #require(try self.reply("{not json"))
        #expect(parse["error"]?["code"] == .number(Double(DiggerMCPServer.ErrorCode.parse)))
        #expect(try self.reply("   ") == nil)
    }

    @Test("tools/list publishes every tool with its schema and read-only hint")
    func toolsList() throws {
        let response = try #require(try self.reply(#"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#))
        let tools = try #require(response["result"]?["tools"]?.arrayValue)
        #expect(tools.count == DiggerTool.allCases.count)
        for tool in DiggerTool.allCases {
            let entry = try #require(tools.first { $0["name"]?.stringValue == tool.rawValue })
            #expect(entry["inputSchema"] == tool.parameters)
            #expect(entry["annotations"]?["readOnlyHint"]?.boolValue == (tool.writeScope == .none))
            #expect(entry["annotations"]?["destructiveHint"] == false)
        }
    }

    @Test("tools/call routes to Kaset and returns the envelope as text")
    func toolsCall() throws {
        var calls: [(DiggerTool, DiggerJSON)] = []
        let response = try #require(try self.reply(
            #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"memory_search","arguments":{"query":"dub"}}}"#,
            calls: &calls
        ))
        #expect(calls.count == 1)
        #expect(calls.first?.0 == .memorySearch)
        #expect(calls.first?.1 == ["query": "dub"])
        #expect(response["result"]?["isError"] == false)
        let text = try #require(response["result"]?["content"]?[0]?["text"]?.stringValue)
        let envelope = try DiggerToolEnvelope(jsonString: text)
        #expect(envelope.ok)
        #expect(envelope.tool == "memory_search")
    }

    @Test("Unknown tools never reach Kaset")
    func unknownTool() throws {
        var calls: [(DiggerTool, DiggerJSON)] = []
        let response = try #require(try self.reply(
            #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"buy_record","arguments":{}}}"#,
            calls: &calls
        ))
        #expect(calls.isEmpty)
        #expect(response["result"]?["isError"] == true)
        let text = try #require(response["result"]?["content"]?[0]?["text"]?.stringValue)
        #expect(try DiggerToolEnvelope(jsonString: text).error?.code == DiggerToolError.Code.unknownTool)
        let missing = try #require(try self.reply(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{}}"#))
        #expect(missing["error"]?["code"] == .number(Double(DiggerMCPServer.ErrorCode.invalidParams)))
    }
}
