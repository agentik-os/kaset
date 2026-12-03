import Foundation
import Observation

@MainActor
@Observable
final class DiggingMemoryStore { // swiftlint:disable:this type_body_length
    enum StoreError: LocalizedError, Equatable {
        case readOnly
        case unsupportedSchema(Int)
        case invalidFile

        var errorDescription: String? {
            switch self {
            case .readOnly:
                String(localized: "The digging memory was saved by a newer version of Kaset, so it is read-only.")
            case let .unsupportedSchema(version):
                String(localized: "This file uses digging memory format \(version), which this version of Kaset can't read.")
            case .invalidFile:
                String(localized: "This file is not a digging memory export.")
            }
        }
    }

    static let shared = DiggingMemoryStore(
        fileURL: DiggingMemoryStore.defaultFileURL,
        persists: !(UITestConfig.isUITestMode || UITestConfig.isRunningUnitTests)
    )

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("Kaset", isDirectory: true)
            .appendingPathComponent("digging-memory.json")
    }

    static let sameSourceCooldown: TimeInterval = 600

    private(set) var finds: [DigFind] = []
    private(set) var crates: [DigCrate] = []
    private(set) var loadError: String?
    private(set) var isReadOnly = false
    private(set) var revision = 0

    let fileURL: URL
    let persists: Bool

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var isDirty = false
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private var identityIndex: [String: UUID] = [:]

    init(fileURL: URL, persists: Bool, debounce: Duration = .milliseconds(400)) {
        self.fileURL = fileURL
        self.persists = persists
        self.debounce = debounce
        if persists {
            self.load()
        }
    }

    var backupURL: URL {
        self.fileURL.deletingLastPathComponent().appendingPathComponent("digging-memory.backup.json")
    }

    var inboxCount: Int {
        let now = Date()
        return self.finds.count(where: { $0.isInInbox(at: now) })
    }

    var dueCount: Int {
        let now = Date()
        return self.finds.count(where: { $0.isDue(at: now) })
    }

    var activeCrates: [DigCrate] {
        self.crates.filter { !$0.isArchived }.sorted { $0.updatedAt > $1.updatedAt }
    }

    func find(id: UUID) -> DigFind? {
        self.finds.first { $0.id == id }
    }

    func crate(id: UUID) -> DigCrate? {
        self.crates.first { $0.id == id }
    }

    func find(matching candidate: DigCaptureCandidate) -> DigFind? {
        self.findID(forKeys: DigIdentity.keys(for: candidate)).flatMap(self.find(id:))
    }

    func crates(containing findID: UUID) -> [DigCrate] {
        self.crates.filter { crate in crate.entries.contains { $0.findID == findID } }
    }

    @discardableResult
    func capture(_ candidate: DigCaptureCandidate, via: DigCaptureVia, at date: Date = .now, origin: DigOrigin = .user) -> DigCaptureResult? {
        guard !self.isReadOnly else { return nil }
        let sighting = candidate.sighting(via: via, at: date)
        let keys = DigIdentity.keys(for: candidate.subject, sightings: [sighting])

        if let existingID = self.findID(forKeys: keys), let index = self.finds.firstIndex(where: { $0.id == existingID }) {
            let recent = self.finds[index].sightings.last { previous in
                previous.pageURL == sighting.pageURL && previous.source == sighting.source
            }
            if let recent, date.timeIntervalSince(recent.at) < Self.sameSourceCooldown,
               candidate.subject.kind != .mixMoment || recent.positionSeconds.map({ abs($0 - (sighting.positionSeconds ?? 0)) < DigIdentity.mixBucketSeconds }) ?? true
            {
                return .unchanged(existingID)
            }
            self.finds[index].sightings.append(sighting)
            self.finds[index].subject = Self.merged(self.finds[index].subject, with: candidate.subject)
            self.finds[index].updatedAt = date
            self.didChange()
            return .heardAgain(existingID)
        }

        let find = DigFind(createdAt: date, subject: candidate.subject, sightings: [sighting], origin: origin)
        self.finds.insert(find, at: 0)
        self.didChange()
        return .created(find.id)
    }

    func update(_ id: UUID, at date: Date = .now, _ body: (inout DigFind) -> Void) {
        guard !self.isReadOnly, let index = self.finds.firstIndex(where: { $0.id == id }) else { return }
        var find = self.finds[index]
        body(&find)
        find.id = id
        guard find != self.finds[index] else { return }
        let reindex = find.subject != self.finds[index].subject || find.sightings != self.finds[index].sightings
        find.updatedAt = date
        self.finds[index] = find
        self.didChange(reindex: reindex)
    }

    func snapshot(of id: UUID) -> DigFind? {
        self.find(id: id)
    }

    func restore(_ id: UUID, to snapshot: DigFind?) {
        guard !self.isReadOnly else { return }
        if let snapshot {
            if let index = self.finds.firstIndex(where: { $0.id == id }) {
                self.finds[index] = snapshot
            } else {
                self.finds.insert(snapshot, at: 0)
            }
        } else {
            self.finds.removeAll { $0.id == id }
            self.removeEntries(forFinds: [id])
        }
        self.didChange()
    }

    func deleteFinds(_ ids: Set<UUID>) {
        guard !self.isReadOnly, !ids.isEmpty else { return }
        self.finds.removeAll { ids.contains($0.id) }
        self.removeEntries(forFinds: ids)
        self.didChange()
    }

    func markPlayed(_ id: UUID, at date: Date = .now) {
        self.update(id, at: date) { $0.lastPlayedAt = date }
    }

    @discardableResult
    func createCrate(name: String, purpose: String = "", gigDate: Date? = nil, budget: DigMoney? = nil, createdBy: DigOrigin = .user, at date: Date = .now) -> UUID? {
        guard !self.isReadOnly else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let crate = DigCrate(
            name: trimmed.isEmpty ? String(localized: "New crate") : trimmed,
            purpose: purpose,
            gigDate: gigDate,
            budget: budget,
            createdBy: createdBy,
            createdAt: date
        )
        self.crates.append(crate)
        self.didChange()
        return crate.id
    }

    func updateCrate(_ id: UUID, at date: Date = .now, _ body: (inout DigCrate) -> Void) {
        guard !self.isReadOnly, let index = self.crates.firstIndex(where: { $0.id == id }) else { return }
        var crate = self.crates[index]
        body(&crate)
        crate.id = id
        guard crate != self.crates[index] else { return }
        crate.updatedAt = date
        self.crates[index] = crate
        self.didChange()
    }

    func deleteCrate(_ id: UUID) {
        guard !self.isReadOnly else { return }
        self.crates.removeAll { $0.id == id }
        self.didChange()
    }

    func restoreCrate(_ crate: DigCrate) {
        guard !self.isReadOnly, self.crate(id: crate.id) == nil else { return }
        self.crates.append(crate)
        self.didChange()
    }

    func add(findIDs: [UUID], toCrate crateID: UUID, role: DigUse? = nil, suggestion: DigSuggestion? = nil, at date: Date = .now) {
        let known = Set(self.finds.map(\.id))
        self.updateCrate(crateID, at: date) { crate in
            for findID in findIDs where known.contains(findID) {
                if let index = crate.entries.firstIndex(where: { $0.findID == findID }) {
                    if suggestion == nil, crate.entries[index].isPendingSuggestion {
                        crate.entries[index].suggestion = nil
                    }
                    continue
                }
                crate.entries.append(DigCrateEntry(findID: findID, role: role, suggestion: suggestion))
            }
        }
    }

    func moveEntries(in crateID: UUID, from source: IndexSet, to destination: Int) {
        self.updateCrate(crateID) { crate in
            var accepted = crate.acceptedEntries
            accepted.move(fromOffsets: source, toOffset: destination)
            crate.entries = accepted + crate.pendingSuggestions
        }
    }

    func updateEntry(_ entryID: UUID, in crateID: UUID, _ body: (inout DigCrateEntry) -> Void) {
        self.updateCrate(crateID) { crate in
            guard let index = crate.entries.firstIndex(where: { $0.id == entryID }) else { return }
            body(&crate.entries[index])
        }
    }

    @discardableResult
    func removeEntry(_ entryID: UUID, from crateID: UUID) -> (entry: DigCrateEntry, index: Int)? {
        guard let crate = self.crate(id: crateID), let index = crate.entries.firstIndex(where: { $0.id == entryID }) else { return nil }
        let entry = crate.entries[index]
        self.updateCrate(crateID) { $0.entries.remove(at: index) }
        return (entry, index)
    }

    func reinsertEntry(_ entry: DigCrateEntry, at index: Int, in crateID: UUID) {
        self.updateCrate(crateID) { crate in
            guard !crate.entries.contains(where: { $0.id == entry.id }) else { return }
            crate.entries.insert(entry, at: min(max(index, 0), crate.entries.count))
        }
    }

    func acceptSuggestion(_ entryID: UUID, in crateID: UUID) {
        self.updateEntry(entryID, in: crateID) { $0.suggestion = nil }
    }

    func dismissSuggestion(_ entryID: UUID, in crateID: UUID) {
        self.updateCrate(crateID) { crate in
            crate.entries.removeAll { $0.id == entryID && $0.isPendingSuggestion }
        }
    }

    func budget(for crateID: UUID) -> DigBudgetSummary? {
        guard let crate = self.crate(id: crateID) else { return nil }
        return Self.budget(for: crate, finds: self.finds)
    }

    nonisolated static func budget(for crate: DigCrate, finds: [DigFind]) -> DigBudgetSummary {
        let byID = Dictionary(finds.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var totals: [String: Decimal] = [:]
        var unpriced = 0
        for entry in crate.acceptedEntries {
            guard let find = byID[entry.findID], find.acquisition != .owned else { continue }
            guard let price = entry.plannedPrice ?? find.purchase.maxPrice else {
                unpriced += 1
                continue
            }
            totals[price.currency, default: 0] += price.amount
        }
        let sorted = totals.keys.sorted().map { DigBudgetSummary.Total(currency: $0, amount: totals[$0] ?? 0) }
        return DigBudgetSummary(totals: sorted, budget: crate.budget, unpricedCount: unpriced)
    }

    func exportData(scope: DigExportScope, format: DigExportFormat, at date: Date = .now) throws -> Data {
        let (finds, crates) = self.content(for: scope)
        switch format {
        case .json:
            let file = DiggingMemoryFile(finds: finds, crates: crates, exportedAt: date)
            return try Self.encoder().encode(file)
        case .csv:
            if case let .crate(id) = scope, let crate = crates.first(where: { $0.id == id }) {
                return DigCSVExporter.crate(crate, finds: finds, crates: self.crates)
            }
            return DigCSVExporter.finds(finds, crates: self.crates)
        }
    }

    func copyText(forCrate crateID: UUID) -> String {
        guard let crate = self.crate(id: crateID) else { return "" }
        return crate.acceptedEntries.compactMap { entry -> String? in
            guard let subject = self.find(id: entry.findID)?.subject else { return nil }
            var line = subject.displayLine
            let label = [subject.label, subject.catalogNumber].compactMap(\.self).filter { !$0.isEmpty }
            if !label.isEmpty {
                line += " [\(label.joined(separator: " "))]"
            }
            return line
        }
        .joined(separator: "\n")
    }

    func importPreview(_ data: Data) throws -> DigImportPreview {
        let file: DiggingMemoryFile
        do {
            file = try Self.decoder().decode(DiggingMemoryFile.self, from: data)
        } catch {
            throw StoreError.invalidFile
        }
        guard file.schemaVersion <= DiggingMemoryFile.currentSchemaVersion else {
            throw StoreError.unsupportedSchema(file.schemaVersion)
        }
        let findsByID = Dictionary(self.finds.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let cratesByID = Dictionary(self.crates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var newFinds = 0
        var updatedFinds = 0
        var unchangedFinds = 0
        for find in file.finds {
            if let existing = findsByID[find.id] {
                if find.updatedAt > existing.updatedAt, find != existing {
                    updatedFinds += 1
                } else {
                    unchangedFinds += 1
                }
            } else {
                newFinds += 1
            }
        }
        var newCrates = 0
        var updatedCrates = 0
        var unchangedCrates = 0
        for crate in file.crates {
            if let existing = cratesByID[crate.id] {
                if crate.updatedAt > existing.updatedAt, crate != existing {
                    updatedCrates += 1
                } else {
                    unchangedCrates += 1
                }
            } else {
                newCrates += 1
            }
        }
        return DigImportPreview(
            file: file,
            newFinds: newFinds,
            updatedFinds: updatedFinds,
            unchangedFinds: unchangedFinds,
            newCrates: newCrates,
            updatedCrates: updatedCrates,
            unchangedCrates: unchangedCrates
        )
    }

    func applyImport(_ preview: DigImportPreview) throws {
        guard !self.isReadOnly else { throw StoreError.readOnly }
        var finds = self.finds
        for find in preview.file.finds {
            if let index = finds.firstIndex(where: { $0.id == find.id }) {
                if find.updatedAt > finds[index].updatedAt {
                    finds[index] = find
                }
            } else {
                finds.append(find)
            }
        }
        var crates = self.crates
        for crate in preview.file.crates {
            if let index = crates.firstIndex(where: { $0.id == crate.id }) {
                if crate.updatedAt > crates[index].updatedAt {
                    crates[index] = crate
                }
            } else {
                crates.append(crate)
            }
        }
        self.finds = finds.sorted { $0.createdAt > $1.createdAt }
        self.crates = crates
        self.didChange()
    }

    func restoreBackup() throws {
        let data = try Data(contentsOf: self.backupURL)
        let file = try Self.decoder().decode(DiggingMemoryFile.self, from: data)
        guard file.schemaVersion <= DiggingMemoryFile.currentSchemaVersion else {
            throw StoreError.unsupportedSchema(file.schemaVersion)
        }
        self.finds = file.finds
        self.crates = file.crates
        self.loadError = nil
        self.isReadOnly = false
        self.didChange()
        self.flush()
    }

    var hasBackup: Bool {
        FileManager.default.fileExists(atPath: self.backupURL.path)
    }

    func flush() {
        self.saveTask?.cancel()
        self.saveTask = nil
        guard self.persists, self.isDirty, !self.isReadOnly else { return }
        let file = DiggingMemoryFile(finds: self.finds, crates: self.crates)
        if Self.write(file, to: self.fileURL) {
            self.isDirty = false
        }
    }

    private func content(for scope: DigExportScope) -> ([DigFind], [DigCrate]) {
        switch scope {
        case .all:
            return (self.finds, self.crates)
        case let .crate(id):
            guard let crate = self.crate(id: id) else { return ([], []) }
            let ids = Set(crate.entries.map(\.findID))
            return (self.finds.filter { ids.contains($0.id) }, [crate])
        case let .finds(ids):
            return (self.finds.filter { ids.contains($0.id) }, [])
        }
    }

    private func findID(forKeys keys: Set<String>) -> UUID? {
        guard !keys.isEmpty else { return nil }
        for key in keys.sorted() {
            if let id = self.identityIndex[key] {
                return id
            }
        }
        return nil
    }

    private func rebuildIndex() {
        var index: [String: UUID] = [:]
        for find in self.finds.reversed() {
            for key in DigIdentity.keys(for: find.subject, sightings: find.sightings) {
                index[key] = find.id
            }
        }
        self.identityIndex = index
    }

    private func removeEntries(forFinds ids: Set<UUID>) {
        for index in self.crates.indices where self.crates[index].entries.contains(where: { ids.contains($0.findID) }) {
            self.crates[index].entries.removeAll { ids.contains($0.findID) }
        }
    }

    private func didChange(reindex: Bool = true) {
        self.revision &+= 1
        if reindex {
            self.rebuildIndex()
        }
        self.isDirty = true
        self.scheduleSave()
    }

    private func scheduleSave() {
        guard self.persists, !self.isReadOnly else { return }
        self.saveTask?.cancel()
        let delay = self.debounce
        self.saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            let file = DiggingMemoryFile(finds: self.finds, crates: self.crates)
            let url = self.fileURL
            let revision = self.revision
            let written = await Task.detached(priority: .utility) {
                Self.write(file, to: url)
            }.value
            if written, self.revision == revision {
                self.isDirty = false
            }
        }
    }

    private func load() {
        let manager = FileManager.default
        guard manager.fileExists(atPath: self.fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: self.fileURL)
            let file = try Self.decoder().decode(DiggingMemoryFile.self, from: data)
            self.finds = file.finds
            self.crates = file.crates
            self.isReadOnly = file.schemaVersion > DiggingMemoryFile.currentSchemaVersion
            self.rebuildIndex()
            if !self.isReadOnly {
                try? manager.removeItem(at: self.backupURL)
                try? manager.copyItem(at: self.fileURL, to: self.backupURL)
            }
        } catch {
            let stamp = Date().formatted(.iso8601).replacingOccurrences(of: ":", with: "-")
            let corruptURL = self.fileURL.deletingLastPathComponent()
                .appendingPathComponent("digging-memory.corrupt-\(stamp).json")
            try? manager.moveItem(at: self.fileURL, to: corruptURL)
            self.finds = []
            self.crates = []
            self.loadError = String(localized: "Kaset couldn't read your digging memory. The file was set aside as \(corruptURL.lastPathComponent).")
            DiagnosticsLogger.app.error("Digging memory: decode failed, file quarantined")
        }
    }

    nonisolated static func write(_ file: DiggingMemoryFile, to url: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try Self.encoder().encode(file)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            DiagnosticsLogger.app.error("Digging memory: write failed: \(error.localizedDescription)")
            return false
        }
    }

    nonisolated static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    nonisolated static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private static func merged(_ existing: DigSubject, with incoming: DigSubject) -> DigSubject {
        var subject = existing
        subject.artworkURL = subject.artworkURL ?? incoming.artworkURL
        subject.release = subject.release ?? incoming.release
        subject.year = subject.year ?? incoming.year
        subject.durationSeconds = subject.durationSeconds ?? incoming.durationSeconds
        subject.ids.ytmVideoId = subject.ids.ytmVideoId ?? incoming.ids.ytmVideoId
        subject.ids.youtubeVideoId = subject.ids.youtubeVideoId ?? incoming.ids.youtubeVideoId
        subject.ids.bandcampTrackURL = subject.ids.bandcampTrackURL ?? incoming.ids.bandcampTrackURL
        subject.ids.bandcampAlbumURL = subject.ids.bandcampAlbumURL ?? incoming.ids.bandcampAlbumURL
        subject.ids.bandcampTralbumKey = subject.ids.bandcampTralbumKey ?? incoming.ids.bandcampTralbumKey
        return subject
    }
}
