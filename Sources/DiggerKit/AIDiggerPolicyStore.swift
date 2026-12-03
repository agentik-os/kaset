import Foundation

public struct AIDiggerPolicyState: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var configuration: AIDiggerPolicyConfiguration
    public var ledger: AIDiggerActionLedger
    public var vetoes: AIDiggerVetoList
    public var audit: AIDiggerAuditLog
    public var undo: AIDiggerUndoStack

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        configuration: AIDiggerPolicyConfiguration = .default,
        ledger: AIDiggerActionLedger = AIDiggerActionLedger(),
        vetoes: AIDiggerVetoList = AIDiggerVetoList(),
        audit: AIDiggerAuditLog = AIDiggerAuditLog(),
        undo: AIDiggerUndoStack = AIDiggerUndoStack()
    ) {
        self.schemaVersion = schemaVersion
        self.configuration = configuration
        self.ledger = ledger
        self.vetoes = vetoes
        self.audit = audit
        self.undo = undo
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case configuration
        case ledger
        case vetoes
        case audit
        case undo
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        self.configuration = try container.decodeIfPresent(AIDiggerPolicyConfiguration.self, forKey: .configuration) ?? .default
        self.ledger = try container.decodeIfPresent(AIDiggerActionLedger.self, forKey: .ledger) ?? AIDiggerActionLedger()
        self.vetoes = try container.decodeIfPresent(AIDiggerVetoList.self, forKey: .vetoes) ?? AIDiggerVetoList()
        self.audit = try container.decodeIfPresent(AIDiggerAuditLog.self, forKey: .audit) ?? AIDiggerAuditLog()
        self.undo = try container.decodeIfPresent(AIDiggerUndoStack.self, forKey: .undo) ?? AIDiggerUndoStack()
    }

    public func policy(at date: Date) -> AIDiggerPolicy {
        AIDiggerPolicy(configuration: self.configuration, now: { date })
    }

    public mutating func evaluate(
        _ request: AIDiggerActionRequest,
        origin: String,
        at date: Date,
        confirmedByUser: Bool = false
    ) -> AIDiggerDecision {
        let decision = self.policy(at: date).evaluate(request, ledger: self.ledger, vetoes: self.vetoes, confirmedByUser: confirmedByUser)
        self.audit.append(request, decision: decision, origin: origin, at: date)
        return decision
    }

    @discardableResult
    public mutating func recordExecuted(_ request: AIDiggerActionRequest, origin: String, at date: Date) -> AIDiggerUndoEntry? {
        self.ledger.record(request, on: AIDiggerActionLedger.dayKey(for: date, calendar: self.configuration.calendar))
        self.audit.append(request, outcome: .executed, origin: origin, at: date)
        self.undo.prune(at: date)
        return self.undo.push(request, at: date)
    }

    public mutating func recordFailed(_ request: AIDiggerActionRequest, code: String, origin: String, at date: Date) {
        self.audit.append(request, outcome: .failed(code: code), origin: origin, at: date)
    }

    @discardableResult
    public mutating func markUndone(_ id: UUID, origin: String, at date: Date) -> AIDiggerUndoEntry? {
        guard let entry = self.undo.markUndone(id, at: date) else { return nil }
        self.vetoes.veto(target: entry.target, at: date)
        if entry.inverse.vetoesArtist {
            for artist in entry.subject.artists {
                self.vetoes.veto(artist: artist, at: date)
            }
        }
        let request = AIDiggerActionRequest(kind: entry.kind, target: entry.target, playlistID: entry.playlistID, subject: entry.subject)
        self.audit.append(request, outcome: .undone, origin: origin, at: date)
        return entry
    }
}

public actor AIDiggerPolicyStore {
    public let accountKey: String
    public let fileURL: URL?

    public private(set) var isReadOnly = false
    public private(set) var quarantinedURL: URL?
    public private(set) var lastSaveError: String?

    private let saveDelay: Duration
    private let now: @Sendable () -> Date
    private var state = AIDiggerPolicyState()
    private var isLoaded = false
    private var isDirty = false
    private var saveGeneration = 0
    private var pendingSave: Task<Void, Never>?

    public init(
        accountKey: String,
        fileURL: URL?,
        saveDelay: Duration = .seconds(1),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.accountKey = accountKey
        self.fileURL = fileURL
        self.saveDelay = saveDelay
        self.now = now
    }

    public static func inDirectory(
        _ directory: URL,
        accountKey: String,
        saveDelay: Duration = .seconds(1),
        now: @escaping @Sendable () -> Date = { Date() }
    ) -> AIDiggerPolicyStore {
        AIDiggerPolicyStore(
            accountKey: accountKey,
            fileURL: directory.appendingPathComponent(self.fileName(for: accountKey)),
            saveDelay: saveDelay,
            now: now
        )
    }

    public static func fileName(for accountKey: String) -> String {
        "\(self.slug(for: accountKey)).json"
    }

    public static func slug(for accountKey: String) -> String {
        let folded = accountKey.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        var base = ""
        for scalar in folded.unicodeScalars {
            if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) {
                base.unicodeScalars.append(scalar)
            } else if !base.isEmpty, !base.hasSuffix("-") {
                base.append("-")
            }
        }
        while base.hasSuffix("-") {
            base.removeLast()
        }
        let prefix = base.isEmpty ? "account" : String(base.prefix(64))
        return "\(prefix)-\(Self.fnv1a(accountKey))"
    }

    public static func quarantineURL(for fileURL: URL, at date: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = fileURL.deletingPathExtension().lastPathComponent
        return fileURL.deletingLastPathComponent().appendingPathComponent("\(base).corrupt-\(formatter.string(from: date)).json")
    }

    private static func fnv1a(_ text: String) -> String {
        var hash: UInt32 = 2_166_136_261
        for byte in text.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return String(format: "%08x", hash)
    }

    @discardableResult
    public func load() -> AIDiggerPolicyState {
        if !self.isLoaded {
            self.isLoaded = true
            self.readFromDisk()
        }
        return self.state
    }

    public func update<T: Sendable>(_ body: @Sendable (inout AIDiggerPolicyState) -> T) -> T {
        self.load()
        let result = body(&self.state)
        self.markDirty()
        return result
    }

    public func flush() throws {
        self.pendingSave?.cancel()
        self.pendingSave = nil
        try self.writeIfNeeded()
    }

    private func markDirty() {
        self.isDirty = true
        guard !self.isReadOnly, self.fileURL != nil else { return }
        self.saveGeneration += 1
        let generation = self.saveGeneration
        let delay = self.saveDelay
        self.pendingSave?.cancel()
        self.pendingSave = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self.debouncedSave(generation)
        }
    }

    private func debouncedSave(_ generation: Int) async {
        guard generation == self.saveGeneration else { return }
        self.pendingSave = nil
        do {
            try self.writeIfNeeded()
        } catch {
            self.lastSaveError = error.localizedDescription
        }
    }

    private func writeIfNeeded() throws {
        guard self.isDirty, !self.isReadOnly, let fileURL = self.fileURL else { return }
        var snapshot = self.state
        snapshot.schemaVersion = AIDiggerPolicyState.currentSchemaVersion
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        self.isDirty = false
        self.lastSaveError = nil
    }

    private struct VersionProbe: Decodable {
        var schemaVersion: Int?
    }

    private func readFromDisk() {
        guard let fileURL = self.fileURL, FileManager.default.fileExists(atPath: fileURL.path) else { return }
        guard let data = try? Data(contentsOf: fileURL) else {
            self.isReadOnly = true
            return
        }
        let decoder = JSONDecoder()
        let probe = try? decoder.decode(VersionProbe.self, from: data)
        if let version = probe?.schemaVersion, version > AIDiggerPolicyState.currentSchemaVersion {
            self.isReadOnly = true
            self.state = (try? decoder.decode(AIDiggerPolicyState.self, from: data)) ?? AIDiggerPolicyState()
            return
        }
        if probe != nil, let decoded = try? decoder.decode(AIDiggerPolicyState.self, from: data) {
            self.state = decoded
            return
        }
        self.quarantine(fileURL)
    }

    private func quarantine(_ fileURL: URL) {
        let base = Self.quarantineURL(for: fileURL, at: self.now())
        var destination = base
        var suffix = 1
        while FileManager.default.fileExists(atPath: destination.path) {
            let name = base.deletingPathExtension().lastPathComponent
            destination = base.deletingLastPathComponent().appendingPathComponent("\(name)-\(suffix).json")
            suffix += 1
        }
        do {
            try FileManager.default.moveItem(at: fileURL, to: destination)
            self.quarantinedURL = destination
            self.state = AIDiggerPolicyState()
            self.markDirty()
        } catch {
            self.isReadOnly = true
            self.state = AIDiggerPolicyState()
        }
    }
}
