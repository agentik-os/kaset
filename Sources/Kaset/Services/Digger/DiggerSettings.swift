import DiggerKit
import Foundation
import Observation

enum DiggerEngineKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case grok
    case claude
    case ollama

    var id: String {
        self.rawValue
    }

    var settingsLabel: String {
        switch self {
        case .grok: String(localized: "Grok Bot + DIGGER")
        case .claude: String(localized: "Claude (Anthropic subscription)")
        case .ollama: String(localized: "Ollama (local)")
        }
    }

    var badgeName: String {
        switch self {
        case .grok: "Grok"
        case .claude: "Claude"
        case .ollama: "Ollama"
        }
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
            case "grok": "DIGGER via Grok"
            case "script": "AppleScript"
            default: "kasetctl"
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
        static let aiDiggerAutonomy = "diggerAIAutonomy"
        static let aiDiggerPaused = "diggerAIPaused"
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

    var aiDiggerAutonomy: AIDiggerAutonomy {
        didSet {
            self.defaults.set(self.aiDiggerAutonomy.rawValue, forKey: Keys.aiDiggerAutonomy)
        }
    }

    var aiDiggerPaused: Bool {
        didSet {
            self.defaults.set(self.aiDiggerPaused, forKey: Keys.aiDiggerPaused)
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
        self.aiDiggerAutonomy = defaults.string(forKey: Keys.aiDiggerAutonomy).flatMap(AIDiggerAutonomy.init(rawValue:)) ?? .auto
        self.aiDiggerPaused = defaults.bool(forKey: Keys.aiDiggerPaused)
    }
}
