import DiggerKit
import Foundation

enum DiggerEngineEvent: Sendable, Equatable {
    case text(String)
    case notice(String)
    case error(String)
    case handoff
}

@MainActor
protocol DiggerEngine: AnyObject {
    func send(_ text: String, context: String) -> AsyncThrowingStream<DiggerEngineEvent, any Error>
    func cancel()
    func reset()
}

@MainActor
final class OllamaDiggerEngine: DiggerEngine {
    static let maxRounds = 8
    static let maxHistory = 40

    private let client: OllamaClient
    private let settings: DiggerSettings
    private var history: [OllamaMessage] = []
    private var task: Task<Void, Never>?

    init(client: OllamaClient = OllamaClient(), settings: DiggerSettings = .shared) {
        self.client = client
        self.settings = settings
    }

    func send(_ text: String, context: String) -> AsyncThrowingStream<DiggerEngineEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream<DiggerEngineEvent, any Error>.makeStream()
        self.task?.cancel()
        self.task = Task { @MainActor in
            await self.run(text, context: context, continuation: continuation)
        }
        let task = self.task
        continuation.onTermination = { _ in
            task?.cancel()
        }
        return stream
    }

    func cancel() {
        self.task?.cancel()
        self.task = nil
    }

    func reset() {
        self.cancel()
        self.history = []
    }

    func resolveModel() async throws -> String {
        if let model = self.settings.ollamaModel, !model.isEmpty {
            return model
        }
        let tags = try await self.client.tags()
        guard let model = OllamaWire.defaultModel(from: tags) else {
            throw DiggerToolError(
                code: DiggerToolError.Code.notConfigured,
                message: String(localized: "No Ollama model with tool support is installed.")
            )
        }
        return model
    }

    private func run(_ text: String, context: String, continuation: AsyncThrowingStream<DiggerEngineEvent, any Error>.Continuation) async {
        do {
            let model = try await self.resolveModel()
            self.history.append(.user(text))
            self.trimHistory()
            let system = OllamaMessage.system(DiggerPrompts.systemPrompt + "\n\nKaset right now:\n" + context)
            for _ in 0 ..< Self.maxRounds {
                try Task.checkCancellation()
                let response = try await self.client.chat(OllamaChatRequest(model: model, messages: [system] + self.history))
                try Task.checkCancellation()
                let message = response.message
                self.history.append(message)
                guard let calls = message.toolCalls, !calls.isEmpty else {
                    let answer = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.yield(.text(answer.isEmpty ? "…" : answer))
                    continuation.finish()
                    return
                }
                for call in calls {
                    try Task.checkCancellation()
                    let envelope = await DiggerToolbox.shared.execute(
                        tool: call.function.name,
                        arguments: call.function.arguments,
                        origin: .panel(.ollama)
                    )
                    self.history.append(.tool(name: call.function.name, callID: call.id, content: envelope.jsonString))
                }
            }
            continuation.yield(.error(String(localized: "DIGGER stopped after 8 tool rounds. Try a more precise question or a larger model.")))
            continuation.finish()
        } catch is CancellationError {
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
        }
    }

    private func trimHistory() {
        guard self.history.count > Self.maxHistory else { return }
        var trimmed = Array(self.history.suffix(Self.maxHistory))
        while let first = trimmed.first, first.role != "user" {
            trimmed.removeFirst()
        }
        self.history = trimmed
    }
}

@MainActor
final class ClaudeDiggerEngine: DiggerEngine {
    typealias ChatStarter = @MainActor (DiggerHelperChat) -> AsyncThrowingStream<DiggerHelperEvent, any Error>

    private let startChat: ChatStarter
    private let cancelChat: @MainActor (String) -> Void
    private let model: @MainActor () -> DiggerHelperModel
    private var sessionID = UUID()
    private var sessionStarted = false
    private var activeChatID: String?

    convenience init(connection: DiggerHelperConnection = .shared, settings: DiggerSettings = .shared) {
        self.init(
            startChat: { connection.chat($0) },
            cancelChat: { connection.cancel(chatID: $0) },
            model: { settings.claudeModel }
        )
    }

    init(
        startChat: @escaping ChatStarter,
        cancelChat: @escaping @MainActor (String) -> Void,
        model: @escaping @MainActor () -> DiggerHelperModel
    ) {
        self.startChat = startChat
        self.cancelChat = cancelChat
        self.model = model
    }

    func send(_ text: String, context: String) -> AsyncThrowingStream<DiggerEngineEvent, any Error> {
        let chatID = UUID().uuidString
        self.activeChatID = chatID
        let chat = DiggerHelperChat(
            id: chatID,
            sessionID: self.sessionID.uuidString.lowercased(),
            resume: self.sessionStarted,
            prompt: text,
            context: context,
            model: self.model()
        )
        let events = self.startChat(chat)
        let (stream, continuation) = AsyncThrowingStream<DiggerEngineEvent, any Error>.makeStream()
        let task = Task { @MainActor in
            do {
                for try await event in events {
                    if let mapped = self.map(event) {
                        continuation.yield(mapped)
                    }
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
            if self.activeChatID == chatID {
                self.activeChatID = nil
            }
        }
        continuation.onTermination = { _ in
            task.cancel()
        }
        return stream
    }

    private func map(_ event: DiggerHelperEvent) -> DiggerEngineEvent? {
        switch event {
        case .started, .session:
            self.sessionStarted = true
            return nil
        case let .text(text):
            self.sessionStarted = true
            return .text(text)
        case .toolCall, .toolResult:
            self.sessionStarted = true
            return nil
        case let .permissionDenied(_, command):
            self.sessionStarted = true
            let shown = command ?? "?"
            return .notice(String(localized: "Blocked a command outside kasetctl: \(shown)"))
        case let .done(isError, result):
            self.sessionStarted = true
            return isError ? .error(result ?? String(localized: "Claude Code stopped with an error.")) : nil
        case let .error(code, message):
            if code == DiggerHelperErrorCode.claudeNotSubscription {
                return .error(String(localized: "Claude Code isn't signed in with a subscription."))
            }
            return code == DiggerHelperErrorCode.cancelled ? nil : .error(message)
        }
    }

    func cancel() {
        guard let chatID = self.activeChatID else { return }
        self.cancelChat(chatID)
    }

    func reset() {
        self.cancel()
        self.sessionID = UUID()
        self.sessionStarted = false
    }
}

@MainActor
final class CodexDiggerEngine: DiggerEngine {
    typealias ChatStarter = @MainActor (DiggerHelperChat) -> AsyncThrowingStream<DiggerHelperEvent, any Error>

    private let startChat: ChatStarter
    private let cancelChat: @MainActor (String) -> Void
    private let model: @MainActor () -> String
    private(set) var threadID: String?
    private var activeChatID: String?

    convenience init(connection: DiggerHelperConnection = .shared, settings: DiggerSettings = .shared) {
        self.init(
            startChat: { connection.chat($0) },
            cancelChat: { connection.cancel(chatID: $0) },
            model: { settings.codexModel }
        )
    }

    init(
        startChat: @escaping ChatStarter,
        cancelChat: @escaping @MainActor (String) -> Void,
        model: @escaping @MainActor () -> String
    ) {
        self.startChat = startChat
        self.cancelChat = cancelChat
        self.model = model
    }

    func send(_ text: String, context: String) -> AsyncThrowingStream<DiggerEngineEvent, any Error> {
        let chatID = UUID().uuidString
        self.activeChatID = chatID
        let model = self.model().trimmingCharacters(in: .whitespacesAndNewlines)
        let chat = DiggerHelperChat(
            id: chatID,
            sessionID: self.threadID ?? UUID().uuidString.lowercased(),
            resume: self.threadID != nil,
            prompt: text,
            context: context,
            engine: .codex,
            codexModel: model.isEmpty ? nil : model
        )
        let events = self.startChat(chat)
        let (stream, continuation) = AsyncThrowingStream<DiggerEngineEvent, any Error>.makeStream()
        let task = Task { @MainActor in
            do {
                for try await event in events {
                    if let mapped = self.map(event) {
                        continuation.yield(mapped)
                    }
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
            if self.activeChatID == chatID {
                self.activeChatID = nil
            }
        }
        continuation.onTermination = { _ in
            task.cancel()
        }
        return stream
    }

    private func map(_ event: DiggerHelperEvent) -> DiggerEngineEvent? {
        switch event {
        case let .session(id):
            if UUID(uuidString: id) != nil {
                self.threadID = id
            }
            return nil
        case .started, .toolCall, .toolResult:
            return nil
        case let .text(text):
            return .text(text)
        case let .permissionDenied(_, command):
            let shown = command ?? "?"
            return .notice(String(localized: "Blocked a command outside kasetctl: \(shown)"))
        case let .done(isError, result):
            return isError ? .error(result ?? String(localized: "Codex stopped with an error.")) : nil
        case let .error(code, message):
            if code == DiggerHelperErrorCode.codexNotSubscription {
                return .error(String(localized: "Codex isn't signed in with a ChatGPT plan."))
            }
            return code == DiggerHelperErrorCode.cancelled ? nil : .error(message)
        }
    }

    func cancel() {
        guard let chatID = self.activeChatID else { return }
        self.cancelChat(chatID)
    }

    func reset() {
        self.cancel()
        self.threadID = nil
    }
}

@MainActor
final class GrokDiggerEngine: DiggerEngine {
    private let handoff: @MainActor () -> Void

    init(handoff: @escaping @MainActor () -> Void = { DiggerGrokLauncher.openDigger() }) {
        self.handoff = handoff
    }

    func send(_: String, context _: String) -> AsyncThrowingStream<DiggerEngineEvent, any Error> {
        self.handoff()
        return AsyncThrowingStream { continuation in
            continuation.yield(.handoff)
            continuation.finish()
        }
    }

    func cancel() {}

    func reset() {}
}
