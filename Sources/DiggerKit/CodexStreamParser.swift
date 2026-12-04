import Foundation

public struct CodexAuthStatus: Hashable, Sendable {
    public enum Method: String, Hashable, Sendable {
        case chatGPT
        case apiKey
        case none
        case unknown
    }

    public var method: Method

    public var isSubscription: Bool {
        self.method == .chatGPT
    }

    public static func parse(_ text: String) -> CodexAuthStatus {
        let lowered = text.lowercased()
        if lowered.contains("not logged in") {
            return CodexAuthStatus(method: .none)
        }
        if lowered.contains("logged in using chatgpt") {
            return CodexAuthStatus(method: .chatGPT)
        }
        if lowered.contains("api key") {
            return CodexAuthStatus(method: .apiKey)
        }
        return CodexAuthStatus(method: .unknown)
    }

    public static func version(_ text: String) -> String? {
        text.split(whereSeparator: \.isWhitespace).last { $0.first?.isNumber == true }.map(String.init)
    }
}

public struct CodexStreamParser: Sendable {
    public static let mcpServerName = "kaset"
    public static let allowedItemTypes: Set = ["agent_message", "reasoning", "mcp_tool_call", "todo_list", "error"]

    public private(set) var threadID: String?
    public private(set) var lastError: String?
    public private(set) var finished = false
    public private(set) var forbiddenItem: String?

    public init() {}

    public mutating func parse(line: String) -> [DiggerHelperEvent] {
        guard let object = ClaudeStreamParser.object(line), let type = object["type"] as? String else { return [] }
        switch type {
        case "thread.started":
            guard let id = object["thread_id"] as? String, !id.isEmpty else { return [] }
            self.threadID = id
            return [.session(id), .started]
        case "item.started", "item.updated":
            return self.itemStarted(object["item"] as? [String: Any])
        case "item.completed":
            return self.itemCompleted(object["item"] as? [String: Any])
        case "turn.completed":
            self.finished = true
            return [.done(isError: false, result: nil)]
        case "turn.failed":
            self.finished = true
            let message = ((object["error"] as? [String: Any])?["message"] as? String) ?? self.lastError
            return [.done(isError: true, result: message ?? "Codex stopped with an error.")]
        case "error":
            self.lastError = object["message"] as? String ?? self.lastError
            return []
        default:
            return []
        }
    }

    private mutating func itemStarted(_ item: [String: Any]?) -> [DiggerHelperEvent] {
        guard let item, let id = item["id"] as? String, let type = item["type"] as? String else { return [] }
        if let forbidden = self.forbidden(item, type: type) {
            return forbidden
        }
        guard type == "mcp_tool_call", (item["status"] as? String) == "in_progress" else { return [] }
        return [.toolCall(toolUseID: id, command: Self.command(item))]
    }

    private mutating func itemCompleted(_ item: [String: Any]?) -> [DiggerHelperEvent] {
        guard let item, let type = item["type"] as? String else { return [] }
        if let forbidden = self.forbidden(item, type: type) {
            return forbidden
        }
        switch type {
        case "agent_message":
            guard let text = item["text"] as? String else { return [] }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? [] : [.text(trimmed)]
        case "mcp_tool_call":
            guard let id = item["id"] as? String else { return [] }
            let errorMessage = (item["error"] as? [String: Any])?["message"] as? String
            let failed = (item["status"] as? String) == "failed" || errorMessage != nil
            return [.toolResult(toolUseID: id, output: errorMessage ?? Self.output(item["result"]), isError: failed)]
        case "error":
            self.lastError = item["message"] as? String ?? self.lastError
            return []
        default:
            return []
        }
    }

    private mutating func forbidden(_ item: [String: Any], type: String) -> [DiggerHelperEvent]? {
        let server = item["server"] as? String
        if type == "mcp_tool_call", server == Self.mcpServerName {
            return nil
        }
        guard !Self.allowedItemTypes.contains(type) || type == "mcp_tool_call" else { return nil }
        guard self.forbiddenItem == nil else { return [] }
        let command = (item["command"] as? String) ?? server.map { "\($0) \(item["tool"] as? String ?? "")" } ?? type
        self.forbiddenItem = command
        return [.permissionDenied(toolUseID: item["id"] as? String, command: command)]
    }

    static func command(_ item: [String: Any]) -> String {
        let tool = item["tool"] as? String ?? "?"
        var command = "kasetctl call \(tool)"
        if let arguments = item["arguments"],
           JSONSerialization.isValidJSONObject(arguments),
           let data = try? JSONSerialization.data(withJSONObject: arguments, options: [.sortedKeys, .withoutEscapingSlashes]),
           let text = String(bytes: data, encoding: .utf8), text != "{}"
        {
            command += " '\(text)'"
        }
        return command
    }

    static func output(_ result: Any?) -> String {
        guard let result = result as? [String: Any] else { return "" }
        let blocks = result["content"] as? [[String: Any]] ?? []
        return blocks.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }
}
