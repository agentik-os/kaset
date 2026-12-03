import AppKit
import Foundation
import Observation

enum DiscogsWantlistSettings {
    static let enabledKey = "discogsWantlistEnabled"

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }
}

protocol DiscogsWantlistServicing: Sendable {
    func isInWantlist(releaseID: Int, token: String?) async throws -> Bool
    func addToWantlist(releaseID: Int, token: String?) async throws
    func removeFromWantlist(releaseID: Int, token: String?) async throws
}

extension DiscogsClient: DiscogsWantlistServicing {}

@MainActor
@Observable
final class DiscogsWantlistController {
    enum Outcome: Equatable {
        case added(Int)
        case alreadyWanted(Int)
        case failed(String)
    }

    static let shared = DiscogsWantlistController()

    private(set) var pendingReleaseIDs: Set<Int> = []
    private(set) var isResolving = false

    @ObservationIgnored private let service: any DiscogsWantlistServicing
    @ObservationIgnored private let tokenProvider: @MainActor () -> String?
    @ObservationIgnored private let store: DiggingMemoryStore
    @ObservationIgnored private let toasts: UndoToastCenter
    @ObservationIgnored private let presenter: VersionCheckPresenter
    @ObservationIgnored private let makeModel: @MainActor (VersionCheckRequest) -> VersionCheckModel
    @ObservationIgnored private(set) var undoTask: Task<Void, Never>?

    init(
        service: any DiscogsWantlistServicing = DiscogsClient.shared,
        tokenProvider: @escaping @MainActor () -> String? = { DiscogsTokenStore.shared.token },
        store: DiggingMemoryStore = .shared,
        toasts: UndoToastCenter = .shared,
        presenter: VersionCheckPresenter = .shared,
        makeModel: @escaping @MainActor (VersionCheckRequest) -> VersionCheckModel = { VersionCheckModel(request: $0) }
    ) {
        self.service = service
        self.tokenProvider = tokenProvider
        self.store = store
        self.toasts = toasts
        self.presenter = presenter
        self.makeModel = makeModel
    }

    var hasToken: Bool {
        guard let token = self.tokenProvider() else { return false }
        return !token.isEmpty
    }

    @discardableResult
    func want(_ candidate: DigCaptureCandidate) -> Task<Void, Never>? {
        guard self.requireToken() else { return nil }
        if let find = self.store.find(matching: candidate), let pin = find.pinnedRelease {
            return self.add(pin, findID: find.id, snapshot: find)
        }
        let findID = self.store.find(matching: candidate)?.id
        return self.resolve(VersionCheckRequest(candidate: candidate, findID: findID, purpose: .want))
    }

    @discardableResult
    func want(find: DigFind) -> Task<Void, Never>? {
        guard self.requireToken() else { return nil }
        if let pin = find.pinnedRelease {
            return self.add(pin, findID: find.id, snapshot: find)
        }
        return self.resolve(VersionCheckRequest(find: find, purpose: .want))
    }

    @discardableResult
    func want(pressing: DiscogsPressing, request: VersionCheckRequest) -> Task<Void, Never>? {
        guard self.requireToken() else { return nil }
        let model = self.makeModel(request)
        let snapshot = model.findID.flatMap(self.store.find(id:))
        guard let findID = model.ensureFind() else {
            self.toasts.showError(DiggingMemoryStore.StoreError.readOnly.localizedDescription)
            return nil
        }
        let pin = DigPinnedRelease(pressing: pressing, at: .now)
        self.store.update(findID) { $0.pin(pin) }
        return self.add(pin, findID: findID, snapshot: snapshot)
    }

    @discardableResult
    func want(match: VersionMatch, in model: VersionCheckModel) -> Task<Void, Never>? {
        guard self.requireToken() else { return nil }
        let snapshot = model.findID.flatMap(self.store.find(id:))
        guard let pin = model.pinnedRelease(for: match), let findID = model.pin(match) else {
            self.toasts.showError(DiggingMemoryStore.StoreError.readOnly.localizedDescription)
            return nil
        }
        return self.add(pin, findID: findID, snapshot: snapshot)
    }

    @discardableResult
    func add(_ pin: DigPinnedRelease, findID: UUID?, snapshot: DigFind?) -> Task<Void, Never>? {
        guard !self.pendingReleaseIDs.contains(pin.releaseID) else { return nil }
        let token = self.tokenProvider()
        self.pendingReleaseIDs.insert(pin.releaseID)
        return Task { [weak self] in
            guard let self else { return }
            defer { self.pendingReleaseIDs.remove(pin.releaseID) }
            let outcome = await self.perform(pin, token: token)
            self.report(outcome, pin: pin, findID: findID, snapshot: snapshot, token: token)
        }
    }

    func perform(_ pin: DigPinnedRelease, token: String?) async -> Outcome {
        do {
            if try await self.service.isInWantlist(releaseID: pin.releaseID, token: token) {
                return .alreadyWanted(pin.releaseID)
            }
            try await self.service.addToWantlist(releaseID: pin.releaseID, token: token)
            return .added(pin.releaseID)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func resolve(_ request: VersionCheckRequest) -> Task<Void, Never> {
        let model = self.makeModel(request)
        self.isResolving = true
        self.toasts.show(String(localized: "Looking for this record on Discogs…"), systemImage: "opticaldisc")
        return Task { [weak self] in
            await model.search()
            guard let self else { return }
            self.isResolving = false
            if let match = model.autoChoice {
                await self.want(match: match, in: model)?.value
            } else {
                self.toasts.show(String(localized: "Pick the record to add to your Discogs wantlist"), systemImage: "opticaldisc")
                self.presenter.present(model)
            }
        }
    }

    private func report(_ outcome: Outcome, pin: DigPinnedRelease, findID: UUID?, snapshot: DigFind?, token: String?) {
        let openAction = pin.discogsURL.map { url in
            UndoToastCenter.Action(title: String(localized: "Open on Discogs")) {
                NSWorkspace.shared.open(url)
            }
        }
        switch outcome {
        case .added:
            if let findID {
                self.store.update(findID) { $0.acquisition = .wanted }
            }
            HapticService.toggle()
            let service = self.service
            let store = self.store
            let toasts = self.toasts
            self.toasts.show(
                String(localized: "Added to your Discogs wantlist: \(pin.displayLine)"),
                systemImage: "checkmark.seal.fill",
                actions: [openAction].compactMap(\.self),
                undo: { [weak self] in
                    if let findID {
                        store.restore(findID, to: snapshot)
                    }
                    self?.undoTask = Task { @MainActor in
                        do {
                            try await service.removeFromWantlist(releaseID: pin.releaseID, token: token)
                            toasts.show(String(localized: "Removed from your Discogs wantlist"), systemImage: "arrow.uturn.backward")
                        } catch {
                            toasts.showError(String(localized: "Couldn't remove it from your Discogs wantlist."))
                        }
                    }
                }
            )
        case .alreadyWanted:
            if let findID {
                self.store.update(findID) { $0.acquisition = .wanted }
            }
            self.toasts.show(
                String(localized: "Already in your Discogs wantlist: \(pin.displayLine)"),
                systemImage: "checkmark.seal",
                actions: [openAction].compactMap(\.self)
            )
        case let .failed(message):
            self.toasts.showError(message)
        }
    }

    private func requireToken() -> Bool {
        guard self.hasToken else {
            self.toasts.showError(DiscogsError.missingToken.localizedDescription)
            return false
        }
        return true
    }
}
