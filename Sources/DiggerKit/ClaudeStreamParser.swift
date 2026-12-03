import Foundation

public struct ClaudeInitInfo: Hashable, Sendable {
    public var apiKeySource: String
    public var permissionMode: String
    public var tools: [String]

    public var isSubscriptionDontAsk: Bool {
        self.apiKeySource == "none" && self.permissionMode == "dontAsk"
    }
}

public struct ClaudeAuthStatus: Hashable, Sendable {
    public var loggedIn: Bool
    public var authMethod: String?
    public var subscriptionType: String?

    public var isSubscription: Bool {
        self.loggedIn && self.authMethod == "claude.ai"
    }

    public static func parse(_ text: String) -> ClaudeAuthStatus? {
        guard let object = ClaudeStreamParser.object(text) else { return nil }
        return ClaudeAuthStatus(
            loggedIn: object["loggedIn"] as? Bool ?? false,
            authMethod: object["authMethod"] as? String,
            subscriptionType: object["subscriptionType"] as? String
        )
    }
}

public struct ClaudeStreamParser: Sendable {
    private var commands: [String: String] = [:]

    public init() {}

    public static func events(fromLine line: String) -> [DiggerHelperEvent] {
        var parser = ClaudeStreamParser()
        return parser.parse(line: line)
    }

    public static func initInfo(_ line: String) -> ClaudeInitInfo? {
        guard let object = Self.object(line),
              object["type"] as? String == "system",
              object["subtype"] as? String == "init"
        else { return nil }
        return ClaudeInitInfo(
            apiKeySource: object["apiKeySource"] as? String ?? "",
            permissionMode: object["permissionMode"] as? String ?? "",
            tools: object["tools"] as? [String] ?? []
        )
    }

    public mutating func parse(line: String) -> [DiggerHelperEvent] {
        guard let object = Self.object(line), let type = object["type"] as? String else { return [] }
        switch type {
        case "assistant":
            return self.assistantEvents(object)
        case "user":
            return Self.userEvents(object)
        case "system":
            guard object["subtype"] as? String == "permission_denied" else { return [] }
            let toolUseID = object["tool_use_id"] as? String
            let command = (object["tool_input"] as? [String: Any])?["command"] as? String
                ?? toolUseID.flatMap { self.commands[$0] }
            return [.permissionDenied(toolUseID: toolUseID, command: command)]
        case "result":
            let isError = object["is_error"] as? Bool ?? (object["subtype"] as? String != "success")
            return [.done(isError: isError, result: object["result"] as? String)]
        default:
            return []
        }
    }

    private mutating func assistantEvents(_ object: [String: Any]) -> [DiggerHelperEvent] {
        let content = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
        var events: [DiggerHelperEvent] = []
        for block in content {
            switch block["type"] as? String {
            case "text":
                if let text = block["text"] as? String, !text.isEmpty {
                    events.append(.text(text))
                }
            case "tool_use":
                guard block["name"] as? String == "Bash",
                      let id = block["id"] as? String,
                      let command = (block["input"] as? [String: Any])?["command"] as? String
                else { continue }
                self.commands[id] = command
                events.append(.toolCall(toolUseID: id, command: command))
            default:
                continue
            }
        }
        return events
    }

    private static func userEvents(_ object: [String: Any]) -> [DiggerHelperEvent] {
        let content = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
        return content.compactMap { block in
            guard block["type"] as? String == "tool_result", let id = block["tool_use_id"] as? String else { return nil }
            return .toolResult(toolUseID: id, output: Self.text(of: block["content"]), isError: block["is_error"] as? Bool ?? false)
        }
    }

    private static func text(of content: Any?) -> String {
        if let string = content as? String {
            return string
        }
        if let blocks = content as? [[String: Any]] {
            return blocks.compactMap { $0["text"] as? String }.joined(separator: "\n")
        }
        return ""
    }

    static func object(_ line: String) -> [String: Any]? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
