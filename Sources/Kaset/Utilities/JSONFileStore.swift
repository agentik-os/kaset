import Foundation

struct JSONFileStore<Value: Codable & Sendable>: Sendable {
    let url: URL
    var keepsUnreadableCopy = true

    static var kasetSupportDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Kaset", isDirectory: true)
    }

    func load() -> Value? {
        guard FileManager.default.fileExists(atPath: self.url.path) else { return nil }
        do {
            let data = try Data(contentsOf: self.url)
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            guard self.keepsUnreadableCopy else {
                DiagnosticsLogger.api.info("Could not read \(self.url.lastPathComponent), discarding it")
                self.remove()
                return nil
            }
            DiagnosticsLogger.api.error("Could not read \(self.url.lastPathComponent), moving it aside")
            self.quarantine()
            return nil
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: self.url)
    }

    func save(_ value: Value) throws {
        try FileManager.default.createDirectory(
            at: self.url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(value).write(to: self.url, options: .atomic)
    }

    var quarantineURL: URL {
        self.url.deletingPathExtension().appendingPathExtension("corrupt.json")
    }

    private func quarantine() {
        let fileManager = FileManager.default
        var target = self.quarantineURL
        if fileManager.fileExists(atPath: target.path) {
            let stamp = Int(Date().timeIntervalSince1970)
            target = self.url.deletingPathExtension().appendingPathExtension("corrupt-\(stamp).json")
        }
        try? fileManager.moveItem(at: self.url, to: target)
    }
}

@MainActor
final class DebouncedJSONWriter<Value: Codable & Sendable> {
    let store: JSONFileStore<Value>
    private let delay: Duration
    private var pending: Task<Void, Never>?
    private var latest: Value?
    private(set) var writeCount = 0

    init(store: JSONFileStore<Value>, delay: Duration = .seconds(1)) {
        self.store = store
        self.delay = delay
    }

    var hasPendingWrite: Bool {
        self.latest != nil
    }

    func schedule(_ value: Value) {
        self.latest = value
        guard self.pending == nil else { return }
        let delay = self.delay
        self.pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            self?.flush()
        }
    }

    func flush() {
        self.pending?.cancel()
        self.pending = nil
        guard let value = self.latest else { return }
        self.latest = nil
        do {
            try self.store.save(value)
            self.writeCount += 1
        } catch {
            DiagnosticsLogger.api.error("Could not save \(self.store.url.lastPathComponent): \(error.localizedDescription)")
        }
    }
}
