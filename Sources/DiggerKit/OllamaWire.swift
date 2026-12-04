import Foundation

public struct OllamaToolCall: Codable, Hashable, Sendable {
    public struct Function: Codable, Hashable, Sendable {
        public var index: Int?
        public var name: String
        public var arguments: DiggerJSON

        public init(index: Int? = nil, name: String, arguments: DiggerJSON) {
            self.index = index
            self.name = name
            self.arguments = arguments
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.index = try container.decodeIfPresent(Int.self, forKey: .index)
            self.name = try container.decode(String.self, forKey: .name)
            let raw = try container.decodeIfPresent(DiggerJSON.self, forKey: .arguments) ?? .object([:])
            if let text = raw.stringValue, let parsed = try? DiggerJSON(parsing: text) {
                self.arguments = parsed
            } else {
                self.arguments = raw
            }
        }

        private enum CodingKeys: String, CodingKey {
            case index
            case name
            case arguments
        }
    }

    public var id: String?
    public var function: Function

    public init(id: String? = nil, function: Function) {
        self.id = id
        self.function = function
    }
}

public struct OllamaMessage: Codable, Hashable, Sendable {
    public var role: String
    public var content: String
    public var toolCalls: [OllamaToolCall]?
    public var toolName: String?
    public var toolCallID: String?

    public init(
        role: String,
        content: String,
        toolCalls: [OllamaToolCall]? = nil,
        toolName: String? = nil,
        toolCallID: String? = nil
    ) {
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolName = toolName
        self.toolCallID = toolCallID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.role = try container.decode(String.self, forKey: .role)
        self.content = try container.decodeIfPresent(String.self, forKey: .content) ?? ""
        self.toolCalls = try container.decodeIfPresent([OllamaToolCall].self, forKey: .toolCalls)
        self.toolName = try container.decodeIfPresent(String.self, forKey: .toolName)
        self.toolCallID = try container.decodeIfPresent(String.self, forKey: .toolCallID)
    }

    public static func system(_ content: String) -> Self {
        Self(role: "system", content: content)
    }

    public static func user(_ content: String) -> Self {
        Self(role: "user", content: content)
    }

    public static func tool(name: String, callID: String?, content: String) -> Self {
        Self(role: "tool", content: content, toolName: name, toolCallID: callID)
    }

    private enum CodingKeys: String, CodingKey {
        case role
        case content
        case toolCalls = "tool_calls"
        case toolName = "tool_name"
        case toolCallID = "tool_call_id"
    }
}

public struct OllamaTool: Codable, Hashable, Sendable {
    public struct Function: Codable, Hashable, Sendable {
        public var name: String
        public var description: String
        public var parameters: DiggerJSON
    }

    public var type: String
    public var function: Function

    public init(name: String, description: String, parameters: DiggerJSON) {
        self.type = "function"
        self.function = Function(name: name, description: description, parameters: parameters)
    }
}

public struct OllamaChatRequest: Codable, Hashable, Sendable {
    public var model: String
    public var messages: [OllamaMessage]
    public var tools: [OllamaTool]
    public var stream: Bool
    public var think: Bool
    public var keepAlive: String
    public var format: String?

    public init(model: String, messages: [OllamaMessage], tools: [OllamaTool] = OllamaWire.toolDefinitions(), format: String? = nil) {
        self.model = model
        self.messages = messages
        self.tools = tools
        self.stream = false
        self.think = false
        self.keepAlive = "10m"
        self.format = format
    }

    private enum CodingKeys: String, CodingKey {
        case model
        case messages
        case tools
        case stream
        case think
        case keepAlive = "keep_alive"
        case format
    }
}

public struct OllamaChatResponse: Codable, Hashable, Sendable {
    public var model: String?
    public var createdAt: String?
    public var message: OllamaMessage
    public var done: Bool?
    public var doneReason: String?
    public var evalCount: Int?

    private enum CodingKeys: String, CodingKey {
        case model
        case createdAt = "created_at"
        case message
        case done
        case doneReason = "done_reason"
        case evalCount = "eval_count"
    }
}

public struct OllamaTags: Codable, Hashable, Sendable {
    public struct Model: Codable, Hashable, Sendable {
        public struct Details: Codable, Hashable, Sendable {
            public var family: String?
            public var parameterSize: String?

            public init(family: String? = nil, parameterSize: String? = nil) {
                self.family = family
                self.parameterSize = parameterSize
            }

            private enum CodingKeys: String, CodingKey {
                case family
                case parameterSize = "parameter_size"
            }
        }

        public var name: String
        public var model: String?
        public var size: Int64?
        public var capabilities: [String]?
        public var details: Details?

        public init(name: String, model: String? = nil, size: Int64? = nil, capabilities: [String]? = nil, details: Details? = nil) {
            self.name = name
            self.model = model
            self.size = size
            self.capabilities = capabilities
            self.details = details
        }

        public var supportsTools: Bool {
            self.capabilities?.contains("tools") == true
        }
    }

    public var models: [Model]

    public init(models: [Model]) {
        self.models = models
    }
}

public struct OllamaVersion: Codable, Hashable, Sendable {
    public var version: String
}

public struct OllamaErrorBody: Codable, Hashable, Sendable {
    public var error: String
}

public enum OllamaWire {
    public static func toolDefinitions() -> [OllamaTool] {
        DiggerTool.allCases.map { tool in
            OllamaTool(name: tool.rawValue, description: tool.description, parameters: tool.parameters)
        }
    }

    public static func defaultModel(from tags: OllamaTags) -> String? {
        let capable = tags.models.filter(\.supportsTools).map(\.name).sorted(by: >)
        if let match = capable.first(where: { $0.range(of: #"^qwen\d"#, options: [.regularExpression, .caseInsensitive]) != nil }) {
            return match
        }
        if let match = capable.first(where: { $0.lowercased().contains("qwen") }) {
            return match
        }
        return capable.first
    }
}
