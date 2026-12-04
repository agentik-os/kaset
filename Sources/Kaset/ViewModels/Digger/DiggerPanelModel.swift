import DiggerKit
import Foundation
import Observation

@MainActor
@Observable
final class DiggerPanelState {
    static let shared = DiggerPanelState()

    var isPresented = false
    @ObservationIgnored let model = DiggerPanelModel()

    func toggle() {
        self.isPresented.toggle()
    }
}

struct DiggerChatMessage: Identifiable, Hashable, Sendable {
    enum Role: Hashable, Sendable {
        case user
        case assistant
        case notice
        case error
    }

    let id = UUID()
    let date: Date
    let role: Role
    let text: String
}

enum DiggerTranscriptItem: Identifiable, Hashable {
    case message(DiggerChatMessage)
    case activity(DiggerActivityEntry)

    var id: String {
        switch self {
        case let .message(message): "m-\(message.id.uuidString)"
        case let .activity(entry): "a-\(entry.id.uuidString)"
        }
    }

    var date: Date {
        switch self {
        case let .message(message): message.date
        case let .activity(entry): entry.date
        }
    }
}

struct DiggerEngineStatus: Equatable {
    enum Level: Equatable {
        case ready
        case warning
        case unavailable
    }

    var label: String
    var level: Level

    static let checking = DiggerEngineStatus(label: "…", level: .warning)
}

@MainActor
@Observable
final class DiggerPanelModel {
    private(set) var messages: [DiggerChatMessage] = []
    private(set) var isSending = false
    private(set) var sessionStart = Date()
    private(set) var status: DiggerEngineStatus = .checking
    var draft = ""

    @ObservationIgnored private var engines: [DiggerEngineKind: any DiggerEngine] = [:]
    @ObservationIgnored private var sendTask: Task<Void, Never>?
    @ObservationIgnored private let settings: DiggerSettings
    @ObservationIgnored private let log: DiggerActivityLog

    init(settings: DiggerSettings = .shared, log: DiggerActivityLog = .shared) {
        self.settings = settings
        self.log = log
    }

    var engineKind: DiggerEngineKind {
        self.settings.engine
    }

    var transcript: [DiggerTranscriptItem] {
        let activity = self.log.entries
            .filter { $0.date >= self.sessionStart }
            .map(DiggerTranscriptItem.activity)
        return (self.messages.map(DiggerTranscriptItem.message) + activity).sorted { $0.date < $1.date }
    }

    var activity: [DiggerActivityEntry] {
        self.log.entries.filter { $0.date >= self.sessionStart }
    }

    func send() {
        let text = self.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !self.isSending else { return }
        self.draft = ""
        self.messages.append(DiggerChatMessage(date: Date(), role: .user, text: text))
        let engine = self.engine(for: self.settings.engine)
        let context = DiggerToolbox.shared.context.panelContext()
        self.isSending = true
        self.sendTask = Task {
            defer { self.isSending = false }
            do {
                for try await event in engine.send(text, context: context) {
                    self.append(event)
                }
            } catch {
                self.messages.append(DiggerChatMessage(date: Date(), role: .error, text: error.localizedDescription))
            }
        }
    }

    func stop() {
        self.engine(for: self.settings.engine).cancel()
        self.sendTask?.cancel()
        self.isSending = false
    }

    func newChat() {
        self.stop()
        for engine in self.engines.values {
            engine.reset()
        }
        self.messages = []
        self.sessionStart = Date()
    }

    func refreshStatus() async {
        switch self.settings.engine {
        case .grok:
            self.status = DiggerGrokLauncher.isInstalled
                ? DiggerEngineStatus(label: "Grok Bot DIGGER", level: .ready)
                : DiggerEngineStatus(label: "Grok Bot DIGGER", level: .unavailable)
        case .claude:
            let service = DiggerHelperService.shared
            service.refresh()
            do {
                let helper = try await DiggerHelperConnection.shared.status()
                self.status = DiggerEngineStatus(label: "Claude", level: helper.subscription ? .ready : .warning)
            } catch {
                self.status = DiggerEngineStatus(label: "Claude", level: service.status == .enabled ? .warning : .unavailable)
            }
        case .codex:
            let service = DiggerHelperService.shared
            service.refresh()
            do {
                let helper = try await DiggerHelperConnection.shared.status()
                let level: DiggerEngineStatus.Level = helper.codexSubscription ? .ready : .warning
                self.status = DiggerEngineStatus(label: "OpenAI · Codex", level: helper.codexPath == nil ? .unavailable : level)
            } catch {
                self.status = DiggerEngineStatus(label: "OpenAI · Codex", level: service.status == .enabled ? .warning : .unavailable)
            }
        case .ollama:
            let client = OllamaClient()
            do {
                let tags = try await client.tags()
                let model = self.settings.ollamaModel ?? OllamaWire.defaultModel(from: tags)
                if let model {
                    self.status = DiggerEngineStatus(label: "Ollama · \(model)", level: .ready)
                } else {
                    self.status = DiggerEngineStatus(label: "Ollama", level: .warning)
                }
            } catch {
                self.status = DiggerEngineStatus(label: "Ollama", level: .unavailable)
            }
        }
    }

    func noteHandoff() {
        self.append(.handoff)
    }

    private func append(_ event: DiggerEngineEvent) {
        let message = switch event {
        case let .text(text):
            DiggerChatMessage(date: Date(), role: .assistant, text: text)
        case let .notice(text):
            DiggerChatMessage(date: Date(), role: .notice, text: text)
        case let .error(text):
            DiggerChatMessage(date: Date(), role: .error, text: text)
        case .handoff:
            DiggerChatMessage(date: Date(), role: .notice, text: String(localized: "Opened DIGGER in Grok Bot. The context is on the clipboard."))
        }
        self.messages.append(message)
    }

    private func engine(for kind: DiggerEngineKind) -> any DiggerEngine {
        if let engine = self.engines[kind] {
            return engine
        }
        let engine: any DiggerEngine = switch kind {
        case .grok: GrokDiggerEngine()
        case .claude: ClaudeDiggerEngine()
        case .codex: CodexDiggerEngine()
        case .ollama: OllamaDiggerEngine()
        }
        self.engines[kind] = engine
        return engine
    }
}
