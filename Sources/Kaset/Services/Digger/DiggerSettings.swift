import DiggerKit
import Foundation
import Observation

enum DiggerEngineKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case grok
    case claude
    case codex
    case ollama

    var id: String {
        self.rawValue
    }

    var settingsLabel: String {
        switch self {
        case .grok: String(localized: "Grok Bot + DIGGER")
        case .claude: String(localized: "Claude (Anthropic subscription)")
        case .codex: String(localized: "OpenAI (Codex CLI, subscription)")
        case .ollama: String(localized: "Ollama (local)")
        }
    }

    var badgeName: String {
        switch self {
        case .grok: "Grok"
        case .claude: "Claude"
        case .codex: "OpenAI"
        case .ollama: "Ollama"
        }
    }

    var engineName: String {
        self.rawValue
    }
}

enum DiggerOrigin: Hashable, Sendable {
    case panel(DiggerEngineKind)
    case external(client: String?)

    static let external = DiggerOrigin.external(client: nil)

    var badgeText: String {
        switch self {
        case let .panel(engine):
            "DIGGER via \(engine.badgeName)"
        case let .external(client):
            switch client {
            case "claude": "DIGGER via Claude"
            case "codex": "DIGGER via OpenAI"
            case "grok": "DIGGER via Grok"
            case "script": "AppleScript"
            default: "kasetctl"
            }
        }
    }

    var engineName: String? {
        switch self {
        case let .panel(engine):
            engine.engineName
        case let .external(client):
            switch client {
            case "claude", "codex", "grok": client
            default: nil
            }
        }
    }

    var isExternal: Bool {
        if case .external = self {
            return true
        }
        return false
    }
}

@MainActor
@Observable
final class DiggerSettings {
    static let shared = DiggerSettings()

    enum Keys {
        static let engine = "diggerEngine"
        static let ollamaModel = "diggerOllamaModel"
        static let claudeModel = "diggerClaudeModel"
        static let grokAgentID = "diggerGrokAgentID"
        static let codexModel = "diggerCodexModel"
        static let choresOnOllama = "diggerChoresOnOllama"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var engine: DiggerEngineKind {
        didSet {
            self.defaults.set(self.engine.rawValue, forKey: Keys.engine)
        }
    }

    var ollamaModel: String? {
        didSet {
            self.defaults.set(self.ollamaModel, forKey: Keys.ollamaModel)
        }
    }

    var claudeModel: DiggerHelperModel {
        didSet {
            self.defaults.set(self.claudeModel.rawValue, forKey: Keys.claudeModel)
        }
    }

    var grokAgentID: String {
        didSet {
            self.defaults.set(self.grokAgentID, forKey: Keys.grokAgentID)
        }
    }

    var codexModel: String {
        didSet {
            self.defaults.set(self.codexModel, forKey: Keys.codexModel)
        }
    }

    var choresOnOllama: Bool {
        didSet {
            self.defaults.set(self.choresOnOllama, forKey: Keys.choresOnOllama)
        }
    }

    var effectiveGrokAgentID: String {
        let trimmed = self.grokAgentID.trimmingCharacters(in: .whitespacesAndNewlines)
        return GrokHandoff.isValidAgentID(trimmed) ? trimmed : GrokHandoff.defaultAgentID
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.engine = defaults.string(forKey: Keys.engine).flatMap(DiggerEngineKind.init(rawValue:)) ?? .grok
        self.ollamaModel = defaults.string(forKey: Keys.ollamaModel).flatMap { $0.isEmpty ? nil : $0 }
        self.claudeModel = defaults.string(forKey: Keys.claudeModel).flatMap(DiggerHelperModel.init(rawValue:)) ?? .default
        self.grokAgentID = defaults.string(forKey: Keys.grokAgentID) ?? GrokHandoff.defaultAgentID
        self.codexModel = defaults.string(forKey: Keys.codexModel) ?? ""
        self.choresOnOllama = defaults.object(forKey: Keys.choresOnOllama) as? Bool ?? true
    }
}
