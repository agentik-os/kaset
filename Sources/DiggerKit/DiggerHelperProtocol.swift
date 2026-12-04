import Foundation

public enum DiggerHelperProtocol {
    public static let version = 1
    public static let maxLineBytes = 1 << 20
    public static let directoryName = "Kaset DIGGER"
    public static let endpointFileName = "helper.json"
    public static let claudeDirectoryName = "claude"
    public static let codexDirectoryName = "codex"

    public static func directory(home: URL) -> URL {
        home.appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent(self.directoryName, isDirectory: true)
    }

    public static func endpointFileURL(home: URL) -> URL {
        self.directory(home: home).appendingPathComponent(self.endpointFileName)
    }

    public static func realHomeDirectory() -> URL {
        if let entry = getpwuid(getuid()), let path = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: path), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    public static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        var difference = UInt8(truncatingIfNeeded: left.count ^ right.count)
        for index in 0 ..< max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            difference |= a ^ b
        }
        return difference == 0 && left.count == right.count
    }
}

public enum DiggerHelperErrorCode {
    public static let unauthorized = "unauthorized"
    public static let busy = "busy"
    public static let claudeNotFound = "claude_not_found"
    public static let claudeNotSubscription = "claude_not_subscription"
    public static let claudeFailed = "claude_failed"
    public static let codexNotFound = "codex_not_found"
    public static let codexNotSubscription = "codex_not_subscription"
    public static let codexFailed = "codex_failed"
    public static let cancelled = "cancelled"
    public static let badRequest = "bad_request"
    public static let helperUnavailable = "helper_unavailable"
}

public enum DiggerHelperProtocolError: Error, Equatable {
    case unsupportedVersion(Int?)
    case unknownType(String)
    case lineTooLong
}

public enum DiggerHelperModel: String, Codable, CaseIterable, Hashable, Sendable {
    case `default`
    case opus
    case sonnet
    case haiku
}

public enum DiggerHelperEngine: String, Codable, CaseIterable, Hashable, Sendable {
    case claude
    case codex
}

public struct DiggerHelperChat: Codable, Hashable, Sendable {
    public var id: String
    public var sessionID: String
    public var resume: Bool
    public var prompt: String
    public var context: String?
    public var model: DiggerHelperModel?
    public var engine: DiggerHelperEngine
    public var codexModel: String?
    public var toolsEnabled: Bool

    public init(
        id: String,
        sessionID: String,
        resume: Bool,
        prompt: String,
        context: String? = nil,
        model: DiggerHelperModel? = nil,
        engine: DiggerHelperEngine = .claude,
        codexModel: String? = nil,
        toolsEnabled: Bool = true
    ) {
        self.id = id
        self.sessionID = sessionID
        self.resume = resume
        self.prompt = prompt
        self.context = context
        self.model = model
        self.engine = engine
        self.codexModel = codexModel
        self.toolsEnabled = toolsEnabled
    }
}

public enum DiggerHelperClientMessage: Codable, Hashable, Sendable {
    case hello(token: String)
    case status(id: String)
    case chat(DiggerHelperChat)
    case cancel(id: String)

    private enum Keys: String, CodingKey {
        case type
        case v
        case token
        case id
        case sessionID
        case resume
        case prompt
        case context
        case model
        case engine
        case codexModel
        case tools
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .v)
        guard version == DiggerHelperProtocol.version else { throw DiggerHelperProtocolError.unsupportedVersion(version) }
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "hello":
            self = try .hello(token: container.decode(String.self, forKey: .token))
        case "status":
            self = try .status(id: container.decode(String.self, forKey: .id))
        case "chat":
            self = try .chat(DiggerHelperChat(
                id: container.decode(String.self, forKey: .id),
                sessionID: container.decode(String.self, forKey: .sessionID),
                resume: container.decodeIfPresent(Bool.self, forKey: .resume) ?? false,
                prompt: container.decode(String.self, forKey: .prompt),
                context: container.decodeIfPresent(String.self, forKey: .context),
                model: container.decodeIfPresent(DiggerHelperModel.self, forKey: .model),
                engine: container.decodeIfPresent(DiggerHelperEngine.self, forKey: .engine) ?? .claude,
                codexModel: container.decodeIfPresent(String.self, forKey: .codexModel),
                toolsEnabled: container.decodeIfPresent(Bool.self, forKey: .tools) ?? true
            ))
        case "cancel":
            self = try .cancel(id: container.decode(String.self, forKey: .id))
        default:
            throw DiggerHelperProtocolError.unknownType(type)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Keys.self)
        try container.encode(DiggerHelperProtocol.version, forKey: .v)
        switch self {
        case let .hello(token):
            try container.encode("hello", forKey: .type)
            try container.encode(token, forKey: .token)
        case let .status(id):
            try container.encode("status", forKey: .type)
            try container.encode(id, forKey: .id)
        case let .chat(chat):
            try container.encode("chat", forKey: .type)
            try container.encode(chat.id, forKey: .id)
            try container.encode(chat.sessionID, forKey: .sessionID)
            try container.encode(chat.resume, forKey: .resume)
            try container.encode(chat.prompt, forKey: .prompt)
            try container.encodeIfPresent(chat.context, forKey: .context)
            try container.encodeIfPresent(chat.model, forKey: .model)
            try container.encode(chat.engine, forKey: .engine)
            try container.encodeIfPresent(chat.codexModel, forKey: .codexModel)
            if !chat.toolsEnabled {
                try container.encode(false, forKey: .tools)
            }
        case let .cancel(id):
            try container.encode("cancel", forKey: .type)
            try container.encode(id, forKey: .id)
        }
    }
}

public struct DiggerHelperStatus: Codable, Hashable, Sendable {
    public var id: String
    public var claudePath: String?
    public var claudeVersion: String?
    public var loggedIn: Bool
    public var subscription: Bool
    public var subscriptionType: String?
    public var kasetctlPath: String?
    public var bundleID: String?
    public var codexPath: String?
    public var codexVersion: String?
    public var codexSubscription: Bool
    public var completionOnly: Bool

    public init(
        id: String,
        claudePath: String? = nil,
        claudeVersion: String? = nil,
        loggedIn: Bool,
        subscription: Bool,
        subscriptionType: String? = nil,
        kasetctlPath: String? = nil,
        bundleID: String? = nil,
        codexPath: String? = nil,
        codexVersion: String? = nil,
        codexSubscription: Bool = false,
        completionOnly: Bool = false
    ) {
        self.id = id
        self.claudePath = claudePath
        self.claudeVersion = claudeVersion
        self.loggedIn = loggedIn
        self.subscription = subscription
        self.subscriptionType = subscriptionType
        self.kasetctlPath = kasetctlPath
        self.bundleID = bundleID
        self.codexPath = codexPath
        self.codexVersion = codexVersion
        self.codexSubscription = codexSubscription
        self.completionOnly = completionOnly
    }
}

public enum DiggerHelperEvent: Codable, Hashable, Sendable {
    case started
    case session(String)
    case text(String)
    case toolCall(toolUseID: String, command: String)
    case toolResult(toolUseID: String, output: String, isError: Bool)
    case permissionDenied(toolUseID: String?, command: String?)
    case done(isError: Bool, result: String?)
    case error(code: String, message: String)

    private enum Keys: String, CodingKey {
        case kind
        case text
        case toolUseID
        case command
        case output
        case isError
        case result
        case code
        case message
        case sessionID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "started":
            self = .started
        case "session":
            self = try .session(container.decode(String.self, forKey: .sessionID))
        case "text":
            self = try .text(container.decode(String.self, forKey: .text))
        case "tool_call":
            self = try .toolCall(
                toolUseID: container.decode(String.self, forKey: .toolUseID),
                command: container.decode(String.self, forKey: .command)
            )
        case "tool_result":
            self = try .toolResult(
                toolUseID: container.decode(String.self, forKey: .toolUseID),
                output: container.decode(String.self, forKey: .output),
                isError: container.decodeIfPresent(Bool.self, forKey: .isError) ?? false
            )
        case "permission_denied":
            self = try .permissionDenied(
                toolUseID: container.decodeIfPresent(String.self, forKey: .toolUseID),
                command: container.decodeIfPresent(String.self, forKey: .command)
            )
        case "done":
            self = try .done(
                isError: container.decodeIfPresent(Bool.self, forKey: .isError) ?? false,
                result: container.decodeIfPresent(String.self, forKey: .result)
            )
        case "error":
            self = try .error(
                code: container.decode(String.self, forKey: .code),
                message: container.decodeIfPresent(String.self, forKey: .message) ?? ""
            )
        default:
            throw DiggerHelperProtocolError.unknownType(kind)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Keys.self)
        switch self {
        case .started:
            try container.encode("started", forKey: .kind)
        case let .session(id):
            try container.encode("session", forKey: .kind)
            try container.encode(id, forKey: .sessionID)
        case let .text(text):
            try container.encode("text", forKey: .kind)
            try container.encode(text, forKey: .text)
        case let .toolCall(toolUseID, command):
            try container.encode("tool_call", forKey: .kind)
            try container.encode(toolUseID, forKey: .toolUseID)
            try container.encode(command, forKey: .command)
        case let .toolResult(toolUseID, output, isError):
            try container.encode("tool_result", forKey: .kind)
            try container.encode(toolUseID, forKey: .toolUseID)
            try container.encode(output, forKey: .output)
            try container.encode(isError, forKey: .isError)
        case let .permissionDenied(toolUseID, command):
            try container.encode("permission_denied", forKey: .kind)
            try container.encodeIfPresent(toolUseID, forKey: .toolUseID)
            try container.encodeIfPresent(command, forKey: .command)
        case let .done(isError, result):
            try container.encode("done", forKey: .kind)
            try container.encode(isError, forKey: .isError)
            try container.encodeIfPresent(result, forKey: .result)
        case let .error(code, message):
            try container.encode("error", forKey: .kind)
            try container.encode(code, forKey: .code)
            try container.encode(message, forKey: .message)
        }
    }

    public var isTerminal: Bool {
        switch self {
        case .done, .error: true
        default: false
        }
    }
}

public enum DiggerHelperServerMessage: Codable, Hashable, Sendable {
    case hello(ok: Bool, helperVersion: String)
    case error(code: String, message: String?)
    case status(DiggerHelperStatus)
    case event(id: String, event: DiggerHelperEvent)

    private enum Keys: String, CodingKey {
        case type
        case v
        case ok
        case helperVersion
        case code
        case message
        case id
        case event
        case claudePath
        case claudeVersion
        case loggedIn
        case subscription
        case subscriptionType
        case kasetctlPath
        case bundleID
        case codexPath
        case codexVersion
        case codexSubscription
        case completionOnly
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .v)
        guard version == DiggerHelperProtocol.version else { throw DiggerHelperProtocolError.unsupportedVersion(version) }
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "hello":
            self = try .hello(
                ok: container.decode(Bool.self, forKey: .ok),
                helperVersion: container.decodeIfPresent(String.self, forKey: .helperVersion) ?? ""
            )
        case "error":
            self = try .error(
                code: container.decode(String.self, forKey: .code),
                message: container.decodeIfPresent(String.self, forKey: .message)
            )
        case "status":
            self = try .status(DiggerHelperStatus(
                id: container.decode(String.self, forKey: .id),
                claudePath: container.decodeIfPresent(String.self, forKey: .claudePath),
                claudeVersion: container.decodeIfPresent(String.self, forKey: .claudeVersion),
                loggedIn: container.decodeIfPresent(Bool.self, forKey: .loggedIn) ?? false,
                subscription: container.decodeIfPresent(Bool.self, forKey: .subscription) ?? false,
                subscriptionType: container.decodeIfPresent(String.self, forKey: .subscriptionType),
                kasetctlPath: container.decodeIfPresent(String.self, forKey: .kasetctlPath),
                bundleID: container.decodeIfPresent(String.self, forKey: .bundleID),
                codexPath: container.decodeIfPresent(String.self, forKey: .codexPath),
                codexVersion: container.decodeIfPresent(String.self, forKey: .codexVersion),
                codexSubscription: container.decodeIfPresent(Bool.self, forKey: .codexSubscription) ?? false,
                completionOnly: container.decodeIfPresent(Bool.self, forKey: .completionOnly) ?? false
            ))
        case "event":
            self = try .event(
                id: container.decode(String.self, forKey: .id),
                event: container.decode(DiggerHelperEvent.self, forKey: .event)
            )
        default:
            throw DiggerHelperProtocolError.unknownType(type)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Keys.self)
        try container.encode(DiggerHelperProtocol.version, forKey: .v)
        switch self {
        case let .hello(ok, helperVersion):
            try container.encode("hello", forKey: .type)
            try container.encode(ok, forKey: .ok)
            try container.encode(helperVersion, forKey: .helperVersion)
        case let .error(code, message):
            try container.encode("error", forKey: .type)
            try container.encode(code, forKey: .code)
            try container.encodeIfPresent(message, forKey: .message)
        case let .status(status):
            try container.encode("status", forKey: .type)
            try container.encode(status.id, forKey: .id)
            try container.encodeIfPresent(status.claudePath, forKey: .claudePath)
            try container.encodeIfPresent(status.claudeVersion, forKey: .claudeVersion)
            try container.encode(status.loggedIn, forKey: .loggedIn)
            try container.encode(status.subscription, forKey: .subscription)
            try container.encodeIfPresent(status.subscriptionType, forKey: .subscriptionType)
            try container.encodeIfPresent(status.kasetctlPath, forKey: .kasetctlPath)
            try container.encodeIfPresent(status.bundleID, forKey: .bundleID)
            try container.encodeIfPresent(status.codexPath, forKey: .codexPath)
            try container.encodeIfPresent(status.codexVersion, forKey: .codexVersion)
            try container.encode(status.codexSubscription, forKey: .codexSubscription)
            try container.encode(status.completionOnly, forKey: .completionOnly)
        case let .event(id, event):
            try container.encode("event", forKey: .type)
            try container.encode(id, forKey: .id)
            try container.encode(event, forKey: .event)
        }
    }
}

public enum DiggerHelperCodec {
    public static func line(_ message: some Encodable) throws -> Data {
        let encoder = DiggerJSON.encoder(sorted: true)
        var data = try encoder.encode(message)
        guard data.count < DiggerHelperProtocol.maxLineBytes else { throw DiggerHelperProtocolError.lineTooLong }
        data.append(0x0A)
        return data
    }

    public static func clientMessage(from line: Data) throws -> DiggerHelperClientMessage {
        try JSONDecoder().decode(DiggerHelperClientMessage.self, from: line)
    }

    public static func serverMessage(from line: Data) throws -> DiggerHelperServerMessage {
        try JSONDecoder().decode(DiggerHelperServerMessage.self, from: line)
    }
}

public struct DiggerLineBuffer: Sendable {
    private var pending = Data()
    public let maxLineBytes: Int

    public init(maxLineBytes: Int = DiggerHelperProtocol.maxLineBytes) {
        self.maxLineBytes = maxLineBytes
    }

    public mutating func append(_ data: Data) throws -> [Data] {
        self.pending.append(data)
        var lines: [Data] = []
        while let newline = self.pending.firstIndex(of: 0x0A) {
            let line = self.pending[self.pending.startIndex ..< newline]
            self.pending = Data(self.pending[self.pending.index(after: newline)...])
            if line.count > self.maxLineBytes {
                throw DiggerHelperProtocolError.lineTooLong
            }
            if !line.isEmpty {
                lines.append(Data(line))
            }
        }
        if self.pending.count > self.maxLineBytes {
            throw DiggerHelperProtocolError.lineTooLong
        }
        return lines
    }
}

public struct HelperEndpointFile: Codable, Hashable, Sendable {
    public var version: Int
    public var port: UInt16
    public var token: String
    public var pid: Int32
    public var helperVersion: String
    public var bundleID: String?

    public init(version: Int = DiggerHelperProtocol.version, port: UInt16, token: String, pid: Int32, helperVersion: String, bundleID: String?) {
        self.version = version
        self.port = port
        self.token = token
        self.pid = pid
        self.helperVersion = helperVersion
        self.bundleID = bundleID
    }
}
