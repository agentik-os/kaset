import DiggerKit
import Foundation
import Testing
@testable import Kaset

@Suite("AI provider selection, routing and install offers", .serialized, .tags(.service))
@MainActor
struct AIProviderTests {
    private struct Call {
        let system: String
        let prompt: String
    }

    private final class UsedProviders {
        var list: [AIFeatureProvider] = []
    }

    private struct Harness {
        let service: AIProviderService
        let backend: StubBackend
        let used: UsedProviders
    }

    private final class StubBackend: AICompletionBackend {
        var reply: String
        var calls: [Call] = []

        init(reply: String) {
            self.reply = reply
        }

        func complete(system: String, prompt: String) async throws -> String {
            self.calls.append(Call(system: system, prompt: prompt))
            return self.reply
        }
    }

    private let scratch: ScratchDefaults

    private static let capableHelper = DiggerHelperStatus(
        id: "synthetic", claudePath: "/synthetic/claude", loggedIn: true, subscription: true,
        codexPath: "/synthetic/codex", codexSubscription: true, completionOnly: true
    )

    init() throws {
        self.scratch = try ScratchDefaults(prefix: "ai-provider")
    }

    private func makeService(engine: DiggerEngineKind, reply: String = "{}") -> Harness {
        let digger = DiggerSettings(defaults: self.scratch.defaults)
        digger.engine = engine
        let settings = AIProviderSettings(defaults: self.scratch.defaults, digger: digger)
        let service = AIProviderService(settings: settings)
        let backend = StubBackend(reply: reply)
        let used = UsedProviders()
        service.makeBackend = { provider, _ in
            used.list.append(provider)
            return backend
        }
        service.probeHelper = { nil }
        service.probeOllama = { nil }
        service.ollamaAppInstalled = { false }
        return Harness(service: service, backend: backend, used: used)
    }

    @Test("Claude, Codex and Ollama route to themselves; Grok routes to the in-app fallback")
    func router() {
        #expect(AIProviderRouter.provider(for: .claude, fallback: .ollama) == .claude)
        #expect(AIProviderRouter.provider(for: .codex, fallback: .ollama) == .codex)
        #expect(AIProviderRouter.provider(for: .ollama, fallback: .claude) == .ollama)
        #expect(AIProviderRouter.provider(for: .grok, fallback: .codex) == .codex)
        #expect(AIFeatureProvider(engine: .grok) == nil)
        for provider in AIFeatureProvider.allCases {
            #expect(AIFeatureProvider(engine: provider.engine) == provider)
        }
    }

    @Test("The provider choice is shared with DIGGER and persists")
    func sharedSelection() {
        let digger = DiggerSettings(defaults: self.scratch.defaults)
        let settings = AIProviderSettings(defaults: self.scratch.defaults, digger: digger)
        #expect(settings.featuresEnabled)
        #expect(settings.featureProvider == .ollama)
        #expect(settings.engine == .grok)
        #expect(settings.activeProvider == .ollama)
        settings.engine = .codex
        #expect(digger.engine == .codex)
        #expect(settings.activeProvider == .codex)
        settings.featureProvider = .claude
        settings.featuresEnabled = false
        let reloadedDigger = DiggerSettings(defaults: self.scratch.defaults)
        let reloaded = AIProviderSettings(defaults: self.scratch.defaults, digger: reloadedDigger)
        #expect(reloaded.engine == .codex)
        #expect(reloaded.featureProvider == .claude)
        #expect(!reloaded.featuresEnabled)
    }

    @Test("Helper status maps to ready or a setup message for Claude Code and Codex")
    func helperStatus() {
        #expect(AIProviderStatus.claude(helper: nil).blocksFeatures)
        #expect(AIProviderStatus.codex(helper: nil).blocksFeatures)
        let none = DiggerHelperStatus(id: "s", loggedIn: false, subscription: false)
        #expect(AIProviderStatus.claude(helper: none).blocksFeatures)
        #expect(AIProviderStatus.codex(helper: none).blocksFeatures)
        let outdated = DiggerHelperStatus(
            id: "s", claudePath: "/synthetic/claude", loggedIn: true, subscription: true,
            codexPath: "/synthetic/codex", codexSubscription: true
        )
        #expect(AIProviderStatus.claude(helper: outdated) == .needsSetup(AIProviderStatus.updateHelperMessage))
        #expect(AIProviderStatus.codex(helper: outdated) == .needsSetup(AIProviderStatus.updateHelperMessage))
        #expect(AIProviderStatus.claude(helper: Self.capableHelper).isReady)
        #expect(AIProviderStatus.codex(helper: Self.capableHelper).isReady)
        let notSubscribed = DiggerHelperStatus(id: "s", claudePath: "/synthetic/claude", loggedIn: true, subscription: false, codexPath: "/synthetic/codex")
        #expect(AIProviderStatus.claude(helper: notSubscribed).blocksFeatures)
        #expect(AIProviderStatus.codex(helper: notSubscribed).blocksFeatures)
    }

    @Test("Install offers: get Ollama, open Ollama, install Qwen, nothing when ready")
    func installOffers() {
        #expect(AIInstallOffer.resolve(nil) == .none)
        #expect(AIInstallOffer.resolve(.ollamaMissing) == .getOllama)
        #expect(AIInstallOffer.resolve(.ollamaStopped) == .openOllama)
        #expect(AIInstallOffer.resolve(.qwenMissing(otherModel: nil)) == .installQwen)
        #expect(AIInstallOffer.resolve(.qwenMissing(otherModel: "gpt-oss:20b")) == .installQwen)
        #expect(AIInstallOffer.resolve(.ready(model: "qwen3.8:27b")) == .none)
        #expect(AIProviderStatus.ollama(.ollamaMissing).blocksFeatures)
        #expect(AIProviderStatus.ollama(.ollamaStopped).blocksFeatures)
        #expect(AIProviderStatus.ollama(.qwenMissing(otherModel: nil)).blocksFeatures)
        #expect(AIProviderStatus.ollama(.qwenMissing(otherModel: "gpt-oss:20b")).isReady)
        #expect(AIProviderStatus.ollama(.ready(model: "qwen3.8:27b")).isReady)
        #expect(OllamaSetupState.qwenInstallModel == "qwen3.8:27b")
    }

    @Test("Refresh probes the helper and Ollama and updates availability")
    func refresh() async {
        let harness = self.makeService(engine: .ollama)
        let service = harness.service
        #expect(service.status(.ollama) == .unknown)
        #expect(service.isAvailable)
        await service.refresh()
        #expect(service.ollamaState == .ollamaMissing)
        #expect(!service.isAvailable)
        service.probeOllama = { OllamaTags(models: [OllamaTags.Model(name: "qwen3.8:27b", capabilities: ["tools"])]) }
        await service.refresh()
        #expect(service.ollamaState == .ready(model: "qwen3.8:27b"))
        #expect(service.isAvailable)
        #expect(service.status(.claude).blocksFeatures)
    }

    @Test("generate routes to the active provider with JSON instructions and decodes the answer")
    func generateRoutes() async throws {
        let harness = self.makeService(engine: .claude, reply: #"Here: {"themes":["a","b"],"mood":"calm","explanation":"Synthetic."}"#)
        let service = harness.service
        let backend = harness.backend
        let used = harness.used
        let lyrics = try await service.generate(AILyricsJSON.self, feature: .lyricsExplanation, instructions: "Explain.", prompt: "Synthetic lyrics")
        #expect(lyrics.mood == "calm")
        #expect(used.list == [.claude])
        #expect(backend.calls.first?.system.contains("exactly one JSON object") == true)
        #expect(backend.calls.first?.system.hasPrefix("Explain.") == true)
        #expect(backend.calls.first?.prompt == "Synthetic lyrics")

        service.settings.engine = .grok
        service.settings.featureProvider = .codex
        _ = try await service.generate(AILyricsJSON.self, feature: .lyricsExplanation, instructions: "", prompt: "")
        #expect(used.list == [.claude, .codex])
    }

    @Test("generate refuses when features are off, the provider needs setup, or the answer is not JSON")
    func generateErrors() async {
        let harness = self.makeService(engine: .ollama, reply: "not json")
        let service = harness.service
        let backend = harness.backend
        let used = harness.used
        service.settings.featuresEnabled = false
        await #expect(throws: AIProviderError.featuresOff) {
            _ = try await service.generate(AIQueueJSON.self, feature: .queueAnalysis, instructions: "", prompt: "")
        }
        service.settings.featuresEnabled = true
        await service.refresh()
        await #expect(throws: AIProviderError.self) {
            _ = try await service.generate(AIQueueJSON.self, feature: .queueAnalysis, instructions: "", prompt: "")
        }
        #expect(used.list.isEmpty)
        service.probeOllama = { OllamaTags(models: [OllamaTags.Model(name: "qwen3.8:27b")]) }
        await service.refresh()
        await #expect(throws: AIProviderError.invalidResponse) {
            _ = try await service.generate(AIQueueJSON.self, feature: .queueAnalysis, instructions: "", prompt: "")
        }
        #expect(backend.calls.count == 1)
    }

    @Test("The command bar client resolves commands and queue summaries through the provider")
    func commandBarRouting() async throws {
        guard #available(macOS 26.0, *) else { return }
        let harness = self.makeService(engine: .codex, reply: #"{"action":"play","subject":"synthetic dub","artist":"Synthetic Artist"}"#)
        let service = harness.service
        let backend = harness.backend
        let used = harness.used
        let client = CommandBarViewModel.AIClient.provider(service: service)
        #expect(client.isAvailable())
        #expect(client.supportsCurrentLocale())
        let parsed = try await client.resolveCommand("play synthetic dub", "Instructions")
        #expect(parsed.action == .play)
        #expect(parsed.subject == "synthetic dub")
        #expect(parsed.artist == "Synthetic Artist")
        #expect(parsed.musicIntent != nil)
        #expect(used.list == [.codex])

        backend.reply = #"{"action":"teleport"}"#
        await #expect(throws: AIProviderError.invalidResponse) {
            _ = try await client.resolveCommand("teleport", "Instructions")
        }

        backend.reply = #"{"opening":"Now","vibe":"warm","highlights":["Synthetic"],"summary":"A synthetic queue."}"#
        let summary = try await client.describeQueue("queue", "Instructions") { _ in }
        #expect(summary.displayText == "A synthetic queue.")
        #expect(await client.fittedQueueLineCount(["a", "b", "c"], 3, "", .current) == 3)
    }

    @Test("Provider errors map to the command bar's fallback reasons")
    func errorMapping() {
        guard #available(macOS 26.0, *) else { return }
        if case .notAvailable = AIErrorHandler.handle(AIProviderError.featuresOff) {} else {
            Issue.record("featuresOff should map to notAvailable")
        }
        if case .notAvailable = AIErrorHandler.handle(AIProviderError.notReady(provider: .ollama, message: "x")) {} else {
            Issue.record("notReady should map to notAvailable")
        }
        if case .decodingFailure = AIErrorHandler.handle(AIProviderError.invalidResponse) {} else {
            Issue.record("invalidResponse should map to decodingFailure")
        }
    }

    @Test("Playlist changes from a provider keep only real track IDs")
    func playlistMapping() {
        guard #available(macOS 26.0, *) else { return }
        let json = AIPlaylistJSON(removals: ["b", "invented"], reorderedIds: nil, reasoning: "Synthetic.")
        let changes = PlaylistChanges(json: json, shownTrackIDs: ["a", "b"], trackIDs: ["a", "b"])
        #expect(changes.removals == ["b"])
        #expect(changes.reorderedIds == nil)
        let lyrics = LyricsSummary(json: AILyricsJSON(themes: ["x"], mood: "y", explanation: "z"))
        #expect(lyrics.explanation == "z")
    }

    @Test("The helper backend sends one fresh chat and collects the text")
    func helperBackend() async throws {
        var sent: [DiggerHelperChat] = []
        let backend = HelperAIBackend(
            engine: .codex,
            startChat: { chat in
                sent.append(chat)
                return AsyncThrowingStream { continuation in
                    continuation.yield(.started)
                    continuation.yield(.text(#"{"summary":"#))
                    continuation.yield(.text(#""Synthetic."}"#))
                    continuation.yield(.done(isError: false, result: nil))
                    continuation.finish()
                }
            },
            helperStatus: { Self.capableHelper },
            claudeModel: { .default },
            codexModel: { " synthetic-model " }
        )
        let text = try await backend.complete(system: "System", prompt: "Prompt")
        #expect(text == #"{"summary":"Synthetic."}"#)
        let chat = try #require(sent.first)
        #expect(!chat.toolsEnabled)
        #expect(chat.engine == .codex)
        #expect(!chat.resume)
        #expect(chat.codexModel == "synthetic-model")
        #expect(chat.model == nil)
        #expect(chat.prompt == "System\n\nPrompt")
    }

    @Test("The helper backend surfaces errors and uses the final result when no text streamed")
    func helperBackendErrors() async throws {
        let failing = HelperAIBackend(engine: .claude, startChat: { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.error(code: "synthetic", message: "Synthetic failure"))
                continuation.finish()
            }
        }, helperStatus: { Self.capableHelper })
        await #expect(throws: AIProviderError.failed("Synthetic failure")) {
            _ = try await failing.complete(system: "", prompt: "")
        }
        let resultOnly = HelperAIBackend(engine: .claude, startChat: { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.done(isError: false, result: #"{"ok":true}"#))
                continuation.finish()
            }
        }, helperStatus: { Self.capableHelper })
        #expect(try await resultOnly.complete(system: "", prompt: "") == #"{"ok":true}"#)
    }

    @Test("Install Qwen runs only on start, reports progress and refreshes when done")
    func qwenInstaller() async {
        var pulled: [String] = []
        var refreshed = 0
        let installer = QwenInstaller(model: "qwen3.8:27b") { model in
            pulled.append(model)
            return AsyncThrowingStream { continuation in
                continuation.yield(OllamaPullProgress(status: "pulling manifest"))
                continuation.yield(OllamaPullProgress(status: "pulling", total: 100, completed: 40))
                continuation.yield(OllamaPullProgress(status: "success"))
                continuation.finish()
            }
        }
        installer.onFinish = { refreshed += 1 }
        #expect(installer.phase == .idle)
        #expect(pulled.isEmpty)
        installer.start()
        #expect(installer.phase.isRunning)
        await installer.wait()
        #expect(pulled == ["qwen3.8:27b"])
        #expect(installer.phase == .finished)
        #expect(refreshed == 1)
    }

    @Test("Install Qwen reports a failure or an early stop, and progress fractions")
    func qwenInstallerFailure() async {
        let failing = QwenInstaller(model: "qwen3.8:27b") { _ in
            AsyncThrowingStream { continuation in
                continuation.finish(throwing: OllamaClientError.unreachable("synthetic"))
            }
        }
        failing.onFinish = {}
        failing.start()
        await failing.wait()
        if case .failed = failing.phase {} else {
            Issue.record("expected failed phase")
        }
        let early = QwenInstaller(model: "qwen3.8:27b") { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(OllamaPullProgress(status: "pulling", total: 10, completed: 5))
                continuation.finish()
            }
        }
        early.onFinish = {}
        early.start()
        await early.wait()
        if case .failed = early.phase {} else {
            Issue.record("expected failed phase when no success line arrives")
        }
        #expect(QwenInstaller.Phase.running(status: "x", completed: 5, total: 10).fraction == 0.5)
    }

    @Test("Concurrent refreshes share one probe, and the Ollama model follows a changed selection")
    func refreshCoalescesAndFollowsSelection() async throws {
        let harness = self.makeService(engine: .ollama)
        let service = harness.service
        var probes = 0
        service.probeOllama = {
            probes += 1
            await Task.yield()
            return OllamaTags(models: [
                OllamaTags.Model(name: "qwen3.8:27b", capabilities: ["completion", "tools"]),
                OllamaTags.Model(name: "gpt-oss:20b", capabilities: ["completion", "tools"]),
            ])
        }
        async let first: Void = service.refresh()
        async let second: Void = service.refresh()
        _ = await (first, second)
        #expect(probes == 1)
        #expect(try await service.ollamaFeatureModel() == "qwen3.8:27b")
        service.settings.digger.ollamaModel = "gpt-oss:20b"
        #expect(try await service.ollamaFeatureModel() == "gpt-oss:20b")
    }

    @Test("DIGGER autonomy is suspended while a helper-backed feature request runs")
    func autonomySuspendedDuringFeatureRequest() async throws {
        let autonomy = DiggerAutonomy(defaults: self.scratch.defaults)
        autonomy.isEnabled = true
        var reservedDuringChat: String?
        let backend = HelperAIBackend(
            engine: .claude,
            startChat: { _ in
                reservedDuringChat = autonomy.reserve(.like)
                return AsyncThrowingStream { continuation in
                    continuation.yield(.text("{}"))
                    continuation.finish()
                }
            },
            helperStatus: { Self.capableHelper },
            autonomy: autonomy
        )
        _ = try await backend.complete(system: "", prompt: "")
        #expect(reservedDuringChat == nil)
        #expect(autonomy.suspensions == 0)
        #expect(autonomy.reserve(.like) != nil)
    }

    @Test("A stored 'AI features off' choice from the old Intelligence tab carries over")
    func legacyDisabledMigrates() {
        self.scratch.defaults.set(true, forKey: AIProviderSettings.Keys.legacyDisabled)
        let digger = DiggerSettings(defaults: self.scratch.defaults)
        let settings = AIProviderSettings(defaults: self.scratch.defaults, digger: digger)
        #expect(!settings.featuresEnabled)
        #expect(self.scratch.defaults.object(forKey: AIProviderSettings.Keys.featuresEnabled) as? Bool == false)
        self.scratch.defaults.set(false, forKey: AIProviderSettings.Keys.legacyDisabled)
        let reloaded = AIProviderSettings(defaults: self.scratch.defaults, digger: digger)
        #expect(!reloaded.featuresEnabled)
    }

    @Test("A helper without completion-only support gets no feature request")
    func helperWithoutCapabilityIsRefused() async {
        var started = 0
        let autonomy = DiggerAutonomy(defaults: self.scratch.defaults)
        let outdated = DiggerHelperStatus(id: "s", claudePath: "/synthetic/claude", loggedIn: true, subscription: true)
        for status in [outdated, nil] {
            let backend = HelperAIBackend(
                engine: .claude,
                startChat: { _ in
                    started += 1
                    return AsyncThrowingStream { $0.finish() }
                },
                helperStatus: { status },
                autonomy: autonomy
            )
            await #expect(throws: AIProviderError.notReady(provider: .claude, message: AIProviderStatus.updateHelperMessage)) {
                _ = try await backend.complete(system: "", prompt: "Synthetic lyrics")
            }
        }
        #expect(started == 0)
        #expect(autonomy.suspensions == 0)
    }

    @Test("A tool call during a feature request stops the chat and fails")
    func toolCallCancelsChat() async {
        for event in [
            DiggerHelperEvent.toolCall(toolUseID: "t", command: "kasetctl now-playing"),
            .toolResult(toolUseID: "t", output: "{}", isError: false),
            .permissionDenied(toolUseID: "t", command: "kasetctl like"),
        ] {
            var cancelled: [String] = []
            var sentID: String?
            let backend = HelperAIBackend(
                engine: .codex,
                startChat: { chat in
                    sentID = chat.id
                    return AsyncThrowingStream { continuation in
                        continuation.yield(.started)
                        continuation.yield(event)
                        continuation.yield(.text("{}"))
                        continuation.yield(.done(isError: false, result: nil))
                        continuation.finish()
                    }
                },
                cancelChat: { cancelled.append($0) },
                helperStatus: { Self.capableHelper }
            )
            await #expect(throws: AIProviderError.self) {
                _ = try await backend.complete(system: "", prompt: "")
            }
            #expect(cancelled.count == 1)
            #expect(cancelled.first == sentID)
        }
    }

    @Test("Ollama requests reuse the cached state and skip the helper probe")
    func ollamaUsesCachedState() async throws {
        let harness = self.makeService(engine: .ollama)
        let service = harness.service
        var helperProbes = 0
        var ollamaProbes = 0
        service.probeHelper = {
            helperProbes += 1
            return nil
        }
        service.probeOllama = {
            ollamaProbes += 1
            return OllamaTags(models: [OllamaTags.Model(name: "qwen3.8:27b", capabilities: ["completion"])])
        }
        #expect(try await service.ollamaFeatureModel() == "qwen3.8:27b")
        #expect(helperProbes == 0)
        #expect(ollamaProbes == 1)
        #expect(try await service.ollamaFeatureModel() == "qwen3.8:27b")
        #expect(ollamaProbes == 1)
        #expect(helperProbes == 0)
    }

    @Test("Availability refreshes are skipped while the last probe is fresh")
    func refreshIfStaleThrottles() async {
        let harness = self.makeService(engine: .ollama)
        let service = harness.service
        var clock = Date(timeIntervalSince1970: 1_000_000)
        service.now = { clock }
        var probes = 0
        service.probeHelper = {
            probes += 1
            return nil
        }
        await service.refreshIfStale()
        #expect(probes == 1)
        clock += AIProviderService.freshness - 1
        await service.refreshIfStale()
        #expect(probes == 1)
        clock += 2
        await service.refreshIfStale()
        #expect(probes == 2)
    }
}
