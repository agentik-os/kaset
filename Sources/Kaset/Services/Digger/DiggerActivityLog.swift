import DiggerKit
import Foundation
import Observation

struct DiggerActivityEntry: Identifiable, Hashable, Sendable {
    let id: UUID
    let date: Date
    let origin: DiggerOrigin
    let tool: String
    let argumentsSummary: String
    var envelope: DiggerToolEnvelope?
    var isRunning: Bool

    var knownTool: DiggerTool? {
        DiggerTool(rawValue: self.tool)
    }
}

enum DiggerUndoError: LocalizedError, Equatable {
    case trackChanged
    case unlikeFailed

    var errorDescription: String? {
        switch self {
        case .trackChanged:
            String(localized: "The track changed, so Kaset can't undo this like here. Remove it from your likes instead.")
        case .unlikeFailed:
            String(localized: "Kaset couldn't remove the like. Try Undo again.")
        }
    }
}

@MainActor
final class DiggerUndoAction {
    let message: String
    private let action: @MainActor () async throws -> Void
    private var running: Task<Void, any Error>?
    private(set) var isDone = false

    init(message: String, action: @escaping @MainActor () async throws -> Void) {
        self.message = message
        self.action = action
    }

    func run() async throws {
        guard !self.isDone else { return }
        if let running = self.running {
            try await running.value
            return
        }
        let action = self.action
        let task = Task { @MainActor in
            try await action()
        }
        self.running = task
        do {
            try await task.value
            self.isDone = true
            self.running = nil
        } catch {
            self.running = nil
            throw error
        }
    }
}

@MainActor
@Observable
final class DiggerActivityLog {
    static let shared = DiggerActivityLog()
    static let capacity = 200

    @TaskLocal static var currentEntryID: UUID?

    private(set) var entries: [DiggerActivityEntry] = []
    private(set) var undoneIDs: Set<UUID> = []
    private(set) var undoMessages: [UUID: String] = [:]
    @ObservationIgnored private var undoActions: [UUID: DiggerUndoAction] = [:]

    @discardableResult
    func begin(tool: String, arguments: DiggerJSON, origin: DiggerOrigin, date: Date = Date()) -> UUID {
        let entry = DiggerActivityEntry(
            id: UUID(),
            date: date,
            origin: origin,
            tool: tool,
            argumentsSummary: Self.summary(of: arguments),
            envelope: nil,
            isRunning: true
        )
        self.entries.append(entry)
        if self.entries.count > Self.capacity {
            let dropped = self.entries.prefix(self.entries.count - Self.capacity).map(\.id)
            self.entries.removeFirst(dropped.count)
            for id in dropped {
                self.undoActions.removeValue(forKey: id)
                self.undoMessages.removeValue(forKey: id)
                self.undoneIDs.remove(id)
            }
        }
        return entry.id
    }

    func finish(_ id: UUID, envelope: DiggerToolEnvelope) {
        guard let index = self.entries.lastIndex(where: { $0.id == id }) else { return }
        self.entries[index].envelope = envelope
        self.entries[index].isRunning = false
    }

    func clear() {
        self.entries.removeAll()
        self.undoActions.removeAll()
        self.undoMessages.removeAll()
        self.undoneIDs.removeAll()
    }

    func attachUndo(_ action: DiggerUndoAction, to id: UUID) {
        guard self.entries.contains(where: { $0.id == id }) else { return }
        self.undoActions[id] = action
        self.undoMessages[id] = action.message
    }

    func canUndo(_ id: UUID) -> Bool {
        self.undoActions[id] != nil && !self.undoneIDs.contains(id)
    }

    func isUndone(_ id: UUID) -> Bool {
        self.undoneIDs.contains(id)
    }

    func undo(_ id: UUID) async throws {
        guard let action = self.undoActions[id], !self.undoneIDs.contains(id) else { return }
        try await action.run()
        self.markUndone(id)
    }

    func markUndone(_ id: UUID) {
        guard self.undoActions[id] != nil else { return }
        self.undoneIDs.insert(id)
    }

    static func summary(of arguments: DiggerJSON) -> String {
        guard let object = arguments.objectValue, !object.isEmpty else { return "" }
        return object.keys.sorted().compactMap { key in
            guard let value = object[key] else { return nil }
            let text: String = switch value {
            case let .string(string): string
            case let .array(items): items.compactMap(\.stringValue).joined(separator: ", ")
            default: value.encodedString()
            }
            return "\(key): \(text.prefix(80))"
        }.joined(separator: " · ")
    }
}
