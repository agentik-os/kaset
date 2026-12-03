import Foundation

public enum DiggerMCPServer {
    public static let serverName = "kaset"
    public static let defaultProtocolVersion = "2025-06-18"
    public static let supportedProtocolVersions: Set = ["2024-11-05", "2025-03-26", "2025-06-18"]

    public enum ErrorCode {
        public static let parse = -32700
        public static let invalidRequest = -32600
        public static let methodNotFound = -32601
        public static let invalidParams = -32602
    }

    public static func handle(
        line: String,
        version: String,
        callTool: (DiggerTool, DiggerJSON) -> DiggerToolEnvelope
    ) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let message = try? DiggerJSON(parsing: trimmed), message.objectValue != nil else {
            return Self.error(id: .null, code: ErrorCode.parse, message: "Parse error").encodedString()
        }
        guard let method = message["method"]?.stringValue else {
            return message["id"] == nil ? nil : Self.error(id: message["id"] ?? .null, code: ErrorCode.invalidRequest, message: "Invalid request")
                .encodedString()
        }
        guard let id = message["id"], !id.isNull else { return nil }
        let params = message["params"] ?? .object([:])
        let reply: DiggerJSON = switch method {
        case "initialize":
            Self.result(id: id, Self.initializeResult(params: params, version: version))
        case "ping":
            Self.result(id: id, .object([:]))
        case "tools/list":
            Self.result(id: id, Self.toolsList())
        case "tools/call":
            Self.toolCall(id: id, params: params, callTool: callTool)
        default:
            Self.error(id: id, code: ErrorCode.methodNotFound, message: "Method not found: \(method)")
        }
        return reply.encodedString()
    }

    public static func initializeResult(params: DiggerJSON, version: String) -> DiggerJSON {
        let requested = params["protocolVersion"]?.stringValue ?? Self.defaultProtocolVersion
        let chosen = Self.supportedProtocolVersions.contains(requested) ? requested : Self.defaultProtocolVersion
        return [
            "protocolVersion": .string(chosen),
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": ["name": .string(Self.serverName), "version": .string(version)],
            "instructions": .string(DiggerPrompts.systemPrompt),
        ]
    }

    public static func toolsList() -> DiggerJSON {
        .object(["tools": .array(DiggerTool.allCases.map(self.definition))])
    }

    public static func definition(_ tool: DiggerTool) -> DiggerJSON {
        [
            "name": .string(tool.rawValue),
            "description": .string(tool.description),
            "inputSchema": tool.parameters,
            "annotations": [
                "readOnlyHint": .bool(tool.writeScope == .none),
                "destructiveHint": false,
                "idempotentHint": .bool(tool.writeScope != .local),
                "openWorldHint": true,
            ],
        ]
    }

    private static func toolCall(id: DiggerJSON, params: DiggerJSON, callTool: (DiggerTool, DiggerJSON) -> DiggerToolEnvelope) -> DiggerJSON {
        guard let name = params["name"]?.stringValue else {
            return self.error(id: id, code: ErrorCode.invalidParams, message: "tools/call needs a tool name.")
        }
        let envelope: DiggerToolEnvelope = if let tool = DiggerTool(rawValue: name) {
            callTool(tool, params["arguments"] ?? .object([:]))
        } else {
            .failure(tool: name, error: .unknownTool(name))
        }
        return Self.result(id: id, [
            "content": [["type": "text", "text": .string(envelope.jsonString)]],
            "isError": .bool(!envelope.ok),
        ])
    }

    private static func result(id: DiggerJSON, _ result: DiggerJSON) -> DiggerJSON {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    private static func error(id: DiggerJSON, code: Int, message: String) -> DiggerJSON {
        ["jsonrpc": "2.0", "id": id, "error": ["code": .number(Double(code)), "message": .string(message)]]
    }
}
