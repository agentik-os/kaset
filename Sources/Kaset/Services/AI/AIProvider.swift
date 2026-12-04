import DiggerKit
import Foundation
import Observation

enum AIFeatureProvider: String, CaseIterable, Identifiable, Hashable, Sendable {
    case claude
    case codex
    case ollama

    var id: String {
        self.rawValue
    }

    init?(engine: DiggerEngineKind) {
        switch engine {
        case .claude: self = .claude
        case .codex: self = .codex
        case .ollama: self = .ollama
        case .grok: return nil
        }
    }

    var engine: DiggerEngineKind {
        switch self {
        case .claude: .claude
        case .codex: .codex
        case .ollama: .ollama
        }
    }

    var settingsLabel: String {
        switch self {
        case .claude: String(localized: "Claude Code (subscription)")
        case .codex: String(localized: "ChatGPT / Codex (subscription)")
        case .ollama: String(localized: "Ollama (local)")
        }
    }
}

enum AIProviderStatus: Equatable, Sendable {
    case unknown
    case ready(String)
    case needsSetup(String)

    var isReady: Bool {
        if case .ready = self {
            return true
        }
        return false
    }

    var blocksFeatures: Bool {
        if case .needsSetup = self {
            return true
        }
        return false
    }

    static var updateHelperMessage: String {
        String(localized: "Update the DIGGER helper in Settings → DIGGER.")
    }

    static func claude(helper: DiggerHelperStatus?) -> Self {
        guard let helper else {
            return .needsSetup(String(localized: "Install the DIGGER helper in Settings → DIGGER, then sign in to Claude Code."))
        }
        guard helper.claudePath != nil else {
            return .needsSetup(String(localized: "Install Claude Code and sign in with your subscription."))
        }
        guard helper.subscription else {
            return .needsSetup(String(localized: "Claude Code isn't signed in with a subscription."))
        }
        guard helper.completionOnly else {
            return .needsSetup(Self.updateHelperMessage)
        }
        return .ready([String(localized: "Signed in with a subscription"), helper.claudeVersion].compactMap(\.self).joined(separator: " · "))
    }

    static func codex(helper: DiggerHelperStatus?) -> Self {
        guard let helper else {
            return .needsSetup(String(localized: "Install the DIGGER helper in Settings → DIGGER, then sign in to Codex."))
        }
        guard helper.codexPath != nil else {
            return .needsSetup(String(localized: "Install the Codex CLI and sign in with your ChatGPT plan."))
        }
        guard helper.codexSubscription else {
            return .needsSetup(String(localized: "Codex isn't signed in with a ChatGPT plan."))
        }
        guard helper.completionOnly else {
            return .needsSetup(Self.updateHelperMessage)
        }
        return .ready([String(localized: "Signed in with ChatGPT"), helper.codexVersion].compactMap(\.self).joined(separator: " · "))
    }

    static func ollama(_ state: OllamaSetupState) -> Self {
        switch state {
        case .ollamaMissing:
            .needsSetup(String(localized: "Ollama isn't installed. Get Ollama, open it, then install Qwen here."))
        case .ollamaStopped:
            .needsSetup(String(localized: "Ollama is installed but not running. Open Ollama."))
        case let .qwenMissing(otherModel):
            if let otherModel {
                .ready(String(localized: "Using \(otherModel). No Qwen model is installed."))
            } else {
                .needsSetup(String(localized: "No model is installed yet. Install Qwen."))
            }
        case let .ready(model):
            .ready(model)
        }
    }
}

enum AIInstallOffer: Equatable, Sendable {
    case none
    case getOllama
    case openOllama
    case installQwen

    static func resolve(_ state: OllamaSetupState?) -> Self {
        switch state {
        case nil, .ready: .none
        case .ollamaMissing: .getOllama
        case .ollamaStopped: .openOllama
        case .qwenMissing: .installQwen
        }
    }
}

enum AIProviderError: LocalizedError, Equatable {
    case featuresOff
    case notReady(provider: AIFeatureProvider, message: String)
    case invalidResponse
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .featuresOff:
            String(localized: "AI features are turned off in Settings → AI.")
        case let .notReady(provider, message):
            String(localized: "\(provider.settingsLabel) isn't ready: \(message)")
        case .invalidResponse:
            String(localized: "The AI provider didn't answer in the expected format. Try again.")
        case let .failed(message):
            message
        }
    }
}

enum AIProviderRouter {
    static func provider(for engine: DiggerEngineKind, fallback: AIFeatureProvider) -> AIFeatureProvider {
        AIFeatureProvider(engine: engine) ?? fallback
    }
}

@MainActor
@Observable
final class AIProviderSettings {
    static let shared = AIProviderSettings()

    enum Keys {
        static let featureProvider = "aiFeatureProvider"
        static let featuresEnabled = "aiFeaturesEnabled"
        static let legacyDisabled = "intelligence.disabled"
    }

    @ObservationIgnored private let defaults: UserDefaults
    let digger: DiggerSettings

    var featureProvider: AIFeatureProvider {
        didSet {
            self.defaults.set(self.featureProvider.rawValue, forKey: Keys.featureProvider)
        }
    }

    var featuresEnabled: Bool {
        didSet {
            self.defaults.set(self.featuresEnabled, forKey: Keys.featuresEnabled)
        }
    }

    var engine: DiggerEngineKind {
        get { self.digger.engine }
        set { self.digger.engine = newValue }
    }

    var activeProvider: AIFeatureProvider {
        AIProviderRouter.provider(for: self.digger.engine, fallback: self.featureProvider)
    }

    init(defaults: UserDefaults = .standard, digger: DiggerSettings = .shared) {
        self.defaults = defaults
        self.digger = digger
        self.featureProvider = defaults.string(forKey: Keys.featureProvider).flatMap(AIFeatureProvider.init(rawValue:)) ?? .ollama
        if let stored = defaults.object(forKey: Keys.featuresEnabled) as? Bool {
            self.featuresEnabled = stored
        } else {
            let migrated = !(defaults.object(forKey: Keys.legacyDisabled) as? Bool ?? false)
            self.featuresEnabled = migrated
            defaults.set(migrated, forKey: Keys.featuresEnabled)
        }
    }
}

@MainActor
protocol AICompletionBackend: AnyObject {
    func complete(system: String, prompt: String) async throws -> String
}

@MainActor
final class OllamaAIBackend: AICompletionBackend {
    private let client: OllamaClient
    private let model: @MainActor () async throws -> String

    init(client: OllamaClient = OllamaClient(), model: @escaping @MainActor () async throws -> String) {
        self.client = client
        self.model = model
    }

    func complete(system: String, prompt: String) async throws -> String {
        let model = try await self.model()
        return try await self.client.generateJSON(model: model, system: system, prompt: prompt)
    }
}

@MainActor
final class HelperAIBackend: AICompletionBackend {
    typealias ChatStarter = @MainActor (DiggerHelperChat) -> AsyncThrowingStream<DiggerHelperEvent, any Error>

    private let engine: DiggerHelperEngine
    private let startChat: ChatStarter
    private let cancelChat: @MainActor (String) -> Void
    private let helperStatus: @MainActor () async -> DiggerHelperStatus?
    private let claudeModel: @MainActor () -> DiggerHelperModel
    private let codexModel: @MainActor () -> String
    private let autonomy: DiggerAutonomy

    init(
        engine: DiggerHelperEngine,
        startChat: @escaping ChatStarter = { DiggerHelperConnection.shared.chat($0) },
        cancelChat: @escaping @MainActor (String) -> Void = { DiggerHelperConnection.shared.cancel(chatID: $0) },
        helperStatus: @escaping @MainActor () async -> DiggerHelperStatus? = { try? await DiggerHelperConnection.shared.status() },
        claudeModel: @escaping @MainActor () -> DiggerHelperModel = { DiggerSettings.shared.claudeModel },
        codexModel: @escaping @MainActor () -> String = { DiggerSettings.shared.codexModel },
        autonomy: DiggerAutonomy = .shared
    ) {
        self.engine = engine
        self.autonomy = autonomy
        self.startChat = startChat
        self.cancelChat = cancelChat
        self.helperStatus = helperStatus
        self.claudeModel = claudeModel
        self.codexModel = codexModel
    }

    private var provider: AIFeatureProvider {
        switch self.engine {
        case .claude: .claude
        case .codex: .codex
        }
    }

    func complete(system: String, prompt: String) async throws -> String {
        guard await self.helperStatus()?.completionOnly == true else {
            throw AIProviderError.notReady(provider: self.provider, message: AIProviderStatus.updateHelperMessage)
        }
        let codexModel = self.codexModel().trimmingCharacters(in: .whitespacesAndNewlines)
        let chat = DiggerHelperChat(
            id: UUID().uuidString,
            sessionID: UUID().uuidString.lowercased(),
            resume: false,
            prompt: system + "\n\n" + prompt,
            model: self.engine == .claude ? self.claudeModel() : nil,
            engine: self.engine,
            codexModel: self.engine == .codex && !codexModel.isEmpty ? codexModel : nil,
            toolsEnabled: false
        )
        self.autonomy.suspend()
        defer { self.autonomy.resume() }
        var text = ""
        var finalResult: String?
        for try await event in self.startChat(chat) {
            switch event {
            case let .text(chunk):
                text += chunk
            case let .done(isError, result):
                if isError {
                    throw AIProviderError.failed(result ?? String(localized: "The AI provider stopped with an error."))
                }
                finalResult = result
            case let .error(code, message):
                guard code != DiggerHelperErrorCode.cancelled else { throw CancellationError() }
                throw AIProviderError.failed(message)
            case .toolCall, .toolResult, .permissionDenied:
                self.cancelChat(chat.id)
                throw AIProviderError.failed(String(localized: "The AI provider tried to use a tool during a completion-only request, so Kaset stopped it."))
            case .started, .session:
                break
            }
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let finalResult {
            return finalResult
        }
        return text
    }
}

@MainActor
@Observable
final class AIProviderService {
    static let shared = AIProviderService()

    let settings: AIProviderSettings
    private(set) var statuses: [AIFeatureProvider: AIProviderStatus] = [:]
    private(set) var ollamaState: OllamaSetupState?
    private(set) var isRefreshing = false
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var ollamaTags: OllamaTags?
    @ObservationIgnored private var lastRefresh: Date?
    @ObservationIgnored var now: @MainActor () -> Date = { Date() }
    static let freshness: TimeInterval = 5

    @ObservationIgnored var probeHelper: @MainActor () async -> DiggerHelperStatus? = {
        try? await DiggerHelperConnection.shared.status()
    }

    @ObservationIgnored var probeOllama: @MainActor () async -> OllamaTags? = {
        let client = OllamaClient()
        guard await (try? client.version()) != nil else { return nil }
        return try? await client.tags()
    }

    @ObservationIgnored var ollamaAppInstalled: @MainActor () -> Bool = { AIProviderService.liveOllamaInstalled() }

    @ObservationIgnored var makeBackend: @MainActor (AIFeatureProvider, AIProviderService) -> any AICompletionBackend = { provider, service in
        AIProviderService.liveBackend(provider, service: service)
    }

    init(settings: AIProviderSettings = .shared) {
        self.settings = settings
    }

    var activeProvider: AIFeatureProvider {
        self.settings.activeProvider
    }

    var isAvailable: Bool {
        self.settings.featuresEnabled && !self.status(self.activeProvider).blocksFeatures
    }

    func status(_ provider: AIFeatureProvider) -> AIProviderStatus {
        self.statuses[provider] ?? .unknown
    }

    func refresh() async {
        if let running = self.refreshTask {
            await running.value
            return
        }
        let task = Task { @MainActor in
            await self.probe()
        }
        self.refreshTask = task
        self.isRefreshing = true
        await task.value
        self.refreshTask = nil
        self.isRefreshing = false
    }

    func refreshIfStale() async {
        if let lastRefresh = self.lastRefresh, self.now().timeIntervalSince(lastRefresh) < Self.freshness {
            return
        }
        await self.refresh()
    }

    private func probe() async {
        let helper = await self.probeHelper()
        let tags = await self.probeOllama()
        var statuses = self.statuses
        statuses[.claude] = .claude(helper: helper)
        statuses[.codex] = .codex(helper: helper)
        self.statuses = statuses
        self.applyOllama(tags: tags)
        self.lastRefresh = self.now()
    }

    private func applyOllama(tags: OllamaTags?) {
        self.ollamaTags = tags
        let state = OllamaSetupState.resolve(
            reachable: tags != nil,
            appInstalled: self.ollamaAppInstalled(),
            tags: tags,
            selectedModel: self.settings.digger.ollamaModel
        )
        self.ollamaState = state
        self.statuses[.ollama] = .ollama(state)
    }

    private func refreshOllama() async {
        await self.applyOllama(tags: self.probeOllama())
    }

    func generate<T: Decodable>(_ type: T.Type, feature: AIFeature, instructions: String, prompt: String) async throws -> T {
        guard self.settings.featuresEnabled else { throw AIProviderError.featuresOff }
        let provider = self.activeProvider
        if case let .needsSetup(message) = self.status(provider) {
            throw AIProviderError.notReady(provider: provider, message: message)
        }
        let system = instructions + "\n\n" + AIJSON.instructions(for: feature)
        let backend = self.makeBackend(provider, self)
        let text: String
        do {
            text = try await backend.complete(system: system, prompt: prompt)
        } catch {
            if provider == .ollama, !(error is CancellationError) {
                await self.refreshOllama()
            }
            throw error
        }
        do {
            return try AIJSON.decode(type, from: text)
        } catch {
            throw AIProviderError.invalidResponse
        }
    }

    func ollamaFeatureModel() async throws -> String {
        if self.ollamaTags != nil {
            self.applyOllama(tags: self.ollamaTags)
        }
        if self.ollamaState?.featureModel == nil {
            await self.refreshOllama()
        }
        guard let model = self.ollamaState?.featureModel else {
            throw AIProviderError.notReady(
                provider: .ollama,
                message: String(localized: "No model is installed yet. Install Qwen.")
            )
        }
        return model
    }

    static func liveBackend(_ provider: AIFeatureProvider, service: AIProviderService) -> any AICompletionBackend {
        switch provider {
        case .claude:
            HelperAIBackend(engine: .claude)
        case .codex:
            HelperAIBackend(engine: .codex)
        case .ollama:
            OllamaAIBackend { [weak service] in
                guard let service else { throw CancellationError() }
                return try await service.ollamaFeatureModel()
            }
        }
    }

    static let ollamaAppPaths = ["/Applications/Ollama.app", "/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"]

    static func liveOllamaInstalled() -> Bool {
        let home = DiggerHelperProtocol.realHomeDirectory()
        let paths = Self.ollamaAppPaths + [home.appendingPathComponent("Applications/Ollama.app").path]
        return paths.contains { FileManager.default.fileExists(atPath: $0) }
    }

    static func liveOllamaAppURL() -> URL? {
        let home = DiggerHelperProtocol.realHomeDirectory()
        let candidates = [URL(fileURLWithPath: "/Applications/Ollama.app"), home.appendingPathComponent("Applications/Ollama.app")]
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
