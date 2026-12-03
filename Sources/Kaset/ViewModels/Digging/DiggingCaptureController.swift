import Foundation
import Observation

struct DigFindEditRequest: Identifiable, Hashable {
    let id: UUID
}

@MainActor
@Observable
final class DiggingCaptureController {
    static let shared = DiggingCaptureController()

    let store: DiggingMemoryStore
    let toasts: UndoToastCenter

    var editing: DigFindEditRequest?

    init(store: DiggingMemoryStore = .shared, toasts: UndoToastCenter = .shared) {
        self.store = store
        self.toasts = toasts
    }

    func isSaved(_ candidate: DigCaptureCandidate) -> Bool {
        self.store.find(matching: candidate) != nil
    }

    @discardableResult
    func save(_ candidate: DigCaptureCandidate, via: DigCaptureVia, openEditor: Bool = false) -> UUID? {
        let snapshot = self.store.find(matching: candidate)
        guard let result = self.store.capture(candidate, via: via) else {
            self.toasts.showError(DiggingMemoryStore.StoreError.readOnly.localizedDescription)
            return nil
        }
        let id = result.findID
        HapticService.toggle()
        if openEditor {
            self.editing = DigFindEditRequest(id: id)
        }
        let message = switch result {
        case .created: String(localized: "Saved to Finds")
        case .heardAgain: String(localized: "Heard again: added to your Finds")
        case .unchanged: String(localized: "Already in your Finds")
        }
        let undo: (@MainActor () -> Void)? = if case .unchanged = result {
            nil
        } else {
            { [weak self] in
                self?.store.restore(id, to: snapshot)
            }
        }
        self.toasts.show(
            message,
            systemImage: "tray.and.arrow.down.fill",
            actions: openEditor ? [] : [self.editAction(for: id)],
            undo: undo
        )
        return id
    }

    func saveToCrate(_ candidate: DigCaptureCandidate, crateID: UUID, via: DigCaptureVia) {
        guard let result = self.store.capture(candidate, via: via) else { return }
        self.store.add(findIDs: [result.findID], toCrate: crateID)
        let name = self.store.crate(id: crateID)?.name ?? ""
        HapticService.toggle()
        self.toasts.show(String(localized: "Added to \(name)"), systemImage: "square.stack.3d.up.fill", actions: [self.editAction(for: result.findID)])
    }

    func saveToNewCrate(_ candidate: DigCaptureCandidate, name: String, via: DigCaptureVia) {
        guard let crateID = self.store.createCrate(name: name) else { return }
        self.saveToCrate(candidate, crateID: crateID, via: via)
    }

    func openEditor(_ findID: UUID) {
        self.editing = DigFindEditRequest(id: findID)
    }

    func remove(_ findID: UUID) {
        guard let snapshot = self.store.find(id: findID) else { return }
        let memberships = self.store.crates.compactMap { crate -> (UUID, DigCrateEntry, Int)? in
            guard let index = crate.entries.firstIndex(where: { $0.findID == findID }) else { return nil }
            return (crate.id, crate.entries[index], index)
        }
        self.store.deleteFinds([findID])
        self.toasts.show(String(localized: "Removed from Finds"), systemImage: "trash", undo: { [weak self] in
            guard let self else { return }
            self.store.restore(findID, to: snapshot)
            for (crateID, entry, index) in memberships {
                self.store.reinsertEntry(entry, at: index, in: crateID)
            }
        })
    }

    func removeFromCrate(entryID: UUID, crateID: UUID) {
        guard let removed = self.store.removeEntry(entryID, from: crateID) else { return }
        let store = self.store
        self.toasts.show(String(localized: "Removed from crate"), systemImage: "minus.circle", undo: {
            store.reinsertEntry(removed.entry, at: removed.index, in: crateID)
        })
    }

    func editAction(for findID: UUID) -> UndoToastCenter.Action {
        UndoToastCenter.Action(title: String(localized: "Add why…")) { [weak self] in
            self?.openEditor(findID)
        }
    }
}
