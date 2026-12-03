import Foundation
import Observation

@MainActor
@Observable
final class UndoToastCenter {
    struct Action: Identifiable {
        let id = UUID()
        let title: String
        let perform: @MainActor () -> Void
    }

    struct Toast: Identifiable {
        let id: UUID
        let message: String
        let systemImage: String
        let isError: Bool
        let actions: [Action]
        let undo: (@MainActor () -> Void)?
        let duration: Duration

        init(
            id: UUID = UUID(),
            message: String,
            systemImage: String = "checkmark.circle.fill",
            isError: Bool = false,
            actions: [Action] = [],
            undo: (@MainActor () -> Void)? = nil,
            duration: Duration = .seconds(6)
        ) {
            self.id = id
            self.message = message
            self.systemImage = systemImage
            self.isError = isError
            self.actions = actions
            self.undo = undo
            self.duration = duration
        }
    }

    static let shared = UndoToastCenter()

    private(set) var current: Toast?

    @discardableResult
    func show(_ toast: Toast) -> UUID {
        self.current = toast
        return toast.id
    }

    @discardableResult
    func show(
        _ message: String,
        systemImage: String = "checkmark.circle.fill",
        isError: Bool = false,
        actions: [Action] = [],
        undo: (@MainActor () -> Void)? = nil
    ) -> UUID {
        self.show(Toast(message: message, systemImage: systemImage, isError: isError, actions: actions, undo: undo))
    }

    func showError(_ message: String) {
        self.show(Toast(message: message, systemImage: "exclamationmark.triangle.fill", isError: true, duration: .seconds(4)))
    }

    func dismiss(_ id: UUID) {
        guard self.current?.id == id else { return }
        self.current = nil
    }

    func performUndo(_ id: UUID) {
        guard let toast = self.current, toast.id == id, let undo = toast.undo else { return }
        self.current = nil
        undo()
    }

    func perform(_ action: Action, in id: UUID) {
        guard self.current?.id == id else { return }
        self.current = nil
        action.perform()
    }
}
