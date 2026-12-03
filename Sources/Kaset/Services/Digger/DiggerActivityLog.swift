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

@MainActor
@Observable
final class DiggerActivityLog {
    static let shared = DiggerActivityLog()
    static let capacity = 200

    private(set) var entries: [DiggerActivityEntry] = []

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
            self.entries.removeFirst(self.entries.count - Self.capacity)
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
