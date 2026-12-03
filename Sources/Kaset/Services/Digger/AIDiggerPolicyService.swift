import DiggerKit
import Foundation
import Observation

@MainActor
@Observable
final class AIDiggerPolicyService {
    static let shared = AIDiggerPolicyService()

    private(set) var states: [String: AIDiggerPolicyState] = [:]

    @ObservationIgnored let directory: URL?
    @ObservationIgnored private let settings: DiggerSettings
    @ObservationIgnored private let saveDelay: Duration
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var stores: [String: AIDiggerPolicyStore] = [:]

    nonisolated static var defaultDirectory: URL? {
        guard !UITestConfig.isRunningUnitTests, !UITestConfig.isUITestMode else { return nil }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Kaset", isDirectory: true)
            .appendingPathComponent("AIDigger", isDirectory: true)
    }

    init(
        directory: URL? = AIDiggerPolicyService.defaultDirectory,
        settings: DiggerSettings = .shared,
        saveDelay: Duration = .seconds(1),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.directory = directory
        self.settings = settings
        self.saveDelay = saveDelay
        self.now = now
    }

    var isPaused: Bool {
        self.settings.aiDiggerPaused
    }

    var autonomy: AIDiggerAutonomy {
        self.settings.aiDiggerAutonomy
    }

    func configuration(for accountKey: String) -> AIDiggerPolicyConfiguration {
        var configuration = self.states[accountKey]?.configuration ?? .default
        configuration.autonomy = self.settings.aiDiggerAutonomy
        configuration.isPaused = self.settings.aiDiggerPaused
        return configuration
    }

    @discardableResult
    func load(accountKey: String) async -> AIDiggerPolicyState {
        let state = await self.store(for: accountKey).load()
        if state.configuration.autonomy == self.settings.aiDiggerAutonomy, state.configuration.isPaused == self.settings.aiDiggerPaused {
            self.states[accountKey] = state
            return state
        }
        await self.apply(accountKey) { _ in }
        return self.states[accountKey] ?? state
    }

    func evaluate(
        _ request: AIDiggerActionRequest,
        accountKey: String,
        origin: String,
        confirmedByUser: Bool = false
    ) async -> AIDiggerDecision {
        let date = self.now()
        return await self.apply(accountKey) { state in
            state.evaluate(request, origin: origin, at: date, confirmedByUser: confirmedByUser)
        }
    }

    @discardableResult
    func record(_ request: AIDiggerActionRequest, accountKey: String, origin: String) async -> AIDiggerUndoEntry? {
        let date = self.now()
        return await self.apply(accountKey) { state in
            state.recordExecuted(request, origin: origin, at: date)
        }
    }

    func recordFailure(_ request: AIDiggerActionRequest, code: String, accountKey: String, origin: String) async {
        let date = self.now()
        await self.apply(accountKey) { state in
            state.recordFailed(request, code: code, origin: origin, at: date)
        }
    }

    func pendingUndo(accountKey: String) async -> [AIDiggerUndoEntry] {
        await self.load(accountKey: accountKey).undo.pending(at: self.now())
    }

    @discardableResult
    func markUndone(_ id: UUID, accountKey: String, origin: String = "user") async -> AIDiggerUndoEntry? {
        let date = self.now()
        return await self.apply(accountKey) { state in
            state.markUndone(id, origin: origin, at: date)
        }
    }

    func pause() async {
        self.settings.aiDiggerPaused = true
        await self.syncLoadedStores()
    }

    func resume() async {
        self.settings.aiDiggerPaused = false
        await self.syncLoadedStores()
    }

    func flush() async {
        for store in self.stores.values {
            try? await store.flush()
        }
    }

    private func store(for accountKey: String) -> AIDiggerPolicyStore {
        if let store = self.stores[accountKey] {
            return store
        }
        let store = if let directory = self.directory {
            AIDiggerPolicyStore.inDirectory(directory, accountKey: accountKey, saveDelay: self.saveDelay, now: self.now)
        } else {
            AIDiggerPolicyStore(accountKey: accountKey, fileURL: nil, saveDelay: self.saveDelay, now: self.now)
        }
        self.stores[accountKey] = store
        return store
    }

    private func syncLoadedStores() async {
        for accountKey in self.stores.keys.sorted() {
            await self.apply(accountKey) { _ in }
        }
    }

    @discardableResult
    private func apply<T: Sendable>(_ accountKey: String, _ body: @escaping @Sendable (inout AIDiggerPolicyState) -> T) async -> T {
        let autonomy = self.settings.aiDiggerAutonomy
        let paused = self.settings.aiDiggerPaused
        let (result, state) = await self.store(for: accountKey).update { state in
            state.configuration.autonomy = autonomy
            state.configuration.isPaused = paused
            let result = body(&state)
            return (result, state)
        }
        self.states[accountKey] = state
        return result
    }
}
