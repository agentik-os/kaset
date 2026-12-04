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

    typealias Attach = @MainActor () -> (findID: UUID, snapshot: DigFind?)?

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
        guard candidate.subject.supportsVersionCheck, self.requireToken() else { return nil }
        if let find = self.store.find(matching: candidate), let pin = find.pinnedRelease {
            return self.add(pin, findID: find.id, snapshot: find)
        }
        let findID = self.store.find(matching: candidate)?.id
        return self.resolve(VersionCheckRequest(candidate: candidate, findID: findID, purpose: .want))
    }

    @discardableResult
    func want(find: DigFind) -> Task<Void, Never>? {
        guard find.subject.supportsVersionCheck, self.requireToken() else { return nil }
        if let pin = find.pinnedRelease {
            return self.add(pin, findID: find.id, snapshot: find)
        }
        return self.resolve(VersionCheckRequest(find: find, purpose: .want))
    }

    func conflictingPin(for pressing: DiscogsPressing, request: VersionCheckRequest) -> DigPinnedRelease? {
        guard let pin = self.makeModel(request).pinnedRelease, pin.releaseID != pressing.id else { return nil }
        return pin
    }

    @discardableResult
    func want(pressing: DiscogsPressing, request: VersionCheckRequest) -> Task<Void, Never>? {
        guard self.requireStore(), self.requireToken() else { return nil }
        let model = self.makeModel(request)
        let pin = DigPinnedRelease(pressing: pressing, at: .now)
        let store = self.store
        return self.add(pin, findID: nil, snapshot: nil) {
            let snapshot = model.findID.flatMap(store.find(id:))
            guard let findID = model.ensureFind() else { return nil }
            store.update(findID) { find in
                if find.pinnedRelease?.releaseID != pin.releaseID {
                    find.pin(pin)
                }
            }
            return (findID, snapshot)
        }
    }

    @discardableResult
    func want(match: VersionMatch, in model: VersionCheckModel) -> Task<Void, Never>? {
        guard self.requireStore(), self.requireToken(), let pin = model.pinnedRelease(for: match) else { return nil }
        let store = self.store
        return self.add(pin, findID: nil, snapshot: nil) {
            let snapshot = model.findID.flatMap(store.find(id:))
            guard let findID = model.pin(match) else { return nil }
            return (findID, snapshot)
        }
    }

    @discardableResult
    func add(_ pin: DigPinnedRelease, findID: UUID?, snapshot: DigFind?, attach: Attach? = nil) -> Task<Void, Never>? {
        guard !self.pendingReleaseIDs.contains(pin.releaseID) else { return nil }
        let token = self.tokenProvider()
        self.pendingReleaseIDs.insert(pin.releaseID)
        return Task { [weak self] in
            guard let self else { return }
            defer { self.pendingReleaseIDs.remove(pin.releaseID) }
            let outcome = await self.perform(pin, token: token)
            var target = (findID: findID, snapshot: snapshot)
            if case .failed = outcome {
                self.report(outcome, pin: pin, findID: nil, snapshot: nil, token: token)
                return
            }
            if let attach, let attached = attach() {
                target = (attached.findID, attached.snapshot)
            }
            self.report(outcome, pin: pin, findID: target.findID, snapshot: target.snapshot, token: token)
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
            if let match = model.autoWantChoice {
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
            var undo: (@MainActor () -> Void)?
            if let findID, snapshot == nil || self.store.find(id: findID)?.pinnedRelease != snapshot?.pinnedRelease {
                let store = self.store
                undo = {
                    store.restore(findID, to: snapshot)
                }
            }
            self.toasts.show(
                String(localized: "Already in your Discogs wantlist: \(pin.displayLine)"),
                systemImage: "checkmark.seal",
                actions: [openAction].compactMap(\.self),
                undo: undo
            )
        case let .failed(message):
            self.toasts.showError(message)
        }
    }

    private func requireStore() -> Bool {
        guard !self.store.isReadOnly else {
            self.toasts.showError(DiggingMemoryStore.StoreError.readOnly.localizedDescription)
            return false
        }
        return true
    }

    private func requireToken() -> Bool {
        guard self.hasToken else {
            self.toasts.showError(DiscogsError.missingToken.localizedDescription)
            return false
        }
        return true
    }
}
