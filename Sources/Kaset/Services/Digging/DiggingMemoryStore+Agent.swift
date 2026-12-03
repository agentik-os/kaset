import Foundation

enum DiggingMemorySettings {
    static let agentReadKey = "diggingMemory.agentCanRead"
    static let agentNotesKey = "diggingMemory.agentCanReadNotes"
    static let agentSuggestKey = "diggingMemory.agentCanSuggest"
    static let revisitDaysKey = "diggingMemory.defaultRevisitDays"

    static let defaultRevisitDays = 7

    struct AgentAccess: Hashable, Sendable {
        var canRead: Bool
        var canReadNotes: Bool
        var canSuggest: Bool

        static func current(_ defaults: UserDefaults = .standard) -> AgentAccess {
            AgentAccess(
                canRead: defaults.object(forKey: DiggingMemorySettings.agentReadKey) as? Bool ?? true,
                canReadNotes: defaults.object(forKey: DiggingMemorySettings.agentNotesKey) as? Bool ?? false,
                canSuggest: defaults.object(forKey: DiggingMemorySettings.agentSuggestKey) as? Bool ?? true
            )
        }
    }
}

struct DigAgentFindSummary: Codable, Hashable, Sendable {
    struct FirstHeard: Codable, Hashable, Sendable {
        let source: String
        let url: URL?
        let container: String?
        let position: Double?
    }

    struct Links: Codable, Hashable, Sendable {
        let bandcampURL: URL?
        let ytmVideoId: String?
        let youtubeVideoId: String?
        let discogsReleaseId: Int?
    }

    let id: UUID
    let kind: String
    let artist: String?
    let title: String
    let version: String?
    let label: String?
    let catalogNumber: String?
    let liked: Bool
    let verdict: String
    let acquisition: String
    let uses: [String]
    let tags: [String]
    let revisitAfter: Date?
    let firstHeard: FirstHeard?
    let links: Links
    let why: String?
    let diggerNotes: [String]
}

struct DigAgentCrateSummary: Codable, Hashable, Sendable {
    let id: UUID
    let name: String
    let purpose: String
    let gigDate: Date?
    let budget: DigMoney?
    let plannedByCurrency: [String: Decimal]
    let remaining: DigMoney?
    let entryCount: Int
    let pendingSuggestions: Int
}

enum DigAgentError: Error, Equatable {
    case memoryDisabled
    case suggestionsDisabled
    case notFound
    case readOnly
    case invalidArguments(String)
}

@MainActor
extension DiggingMemoryStore {
    func agentSearch(
        query: String?,
        filter: DigFindFilter = .toRelisten,
        use: DigUse? = nil,
        crateID: UUID? = nil,
        limit: Int = 20,
        access: DiggingMemorySettings.AgentAccess = .current(),
        now: Date = .now
    ) throws -> [DigAgentFindSummary] {
        guard access.canRead else { throw DigAgentError.memoryDisabled }
        let bounded = min(max(limit, 1), 50)
        let crateFindIDs = crateID.flatMap { self.crate(id: $0) }.map { Set($0.entries.map(\.findID)) }
        let needle = query.map(DigIdentity.normalize) ?? ""
        return self.finds
            .filter { filter.matches($0, at: now) }
            .filter { use == nil || $0.uses.contains(use ?? .reference) }
            .filter { crateFindIDs == nil || crateFindIDs?.contains($0.id) == true }
            .filter { needle.isEmpty || Self.searchText(for: $0, includeNotes: access.canReadNotes).contains(needle) }
            .prefix(bounded)
            .map { Self.agentSummary($0, includeNotes: access.canReadNotes) }
    }

    func agentGet(_ id: UUID, access: DiggingMemorySettings.AgentAccess = .current()) throws -> DigAgentFindSummary {
        guard access.canRead else { throw DigAgentError.memoryDisabled }
        guard let find = self.find(id: id) else { throw DigAgentError.notFound }
        return Self.agentSummary(find, includeNotes: access.canReadNotes)
    }

    func agentCrates(includeArchived: Bool = false, access: DiggingMemorySettings.AgentAccess = .current()) throws -> [DigAgentCrateSummary] {
        guard access.canRead else { throw DigAgentError.memoryDisabled }
        return self.crates
            .filter { includeArchived || !$0.isArchived }
            .map { crate in
                let budget = Self.budget(for: crate, finds: self.finds)
                return DigAgentCrateSummary(
                    id: crate.id,
                    name: crate.name,
                    purpose: crate.purpose,
                    gigDate: crate.gigDate,
                    budget: crate.budget,
                    plannedByCurrency: Dictionary(budget.totals.map { ($0.currency, $0.amount) }, uniquingKeysWith: +),
                    remaining: budget.remaining,
                    entryCount: crate.acceptedEntries.count,
                    pendingSuggestions: crate.pendingSuggestions.count
                )
            }
    }

    func agentCapture(
        _ candidate: DigCaptureCandidate,
        reason: String,
        source: String,
        engine: String?,
        access: DiggingMemorySettings.AgentAccess = .current(),
        at date: Date = .now
    ) throws -> (id: UUID, alreadyInMemory: Bool) {
        guard access.canRead, access.canSuggest else { throw DigAgentError.suggestionsDisabled }
        guard !self.isReadOnly else { throw DigAgentError.readOnly }
        let reason = try Self.boundedText(reason, field: "reason", limit: 500)
        let source = try Self.boundedText(source, field: "source", limit: 300)
        if let existing = self.find(matching: candidate) {
            self.update(existing.id, at: date) { find in
                find.diggerNotes.append(DigAgentNote(at: date, text: reason, source: source))
            }
            return (existing.id, true)
        }
        guard let result = self.capture(
            candidate,
            via: .digger,
            at: date,
            origin: .digger(reason: reason, source: source, engine: engine)
        ) else { throw DigAgentError.readOnly }
        return (result.findID, false)
    }

    func agentNote(_ id: UUID, text: String, source: String, access: DiggingMemorySettings.AgentAccess = .current(), at date: Date = .now) throws {
        guard access.canRead, access.canSuggest else { throw DigAgentError.suggestionsDisabled }
        guard !self.isReadOnly else { throw DigAgentError.readOnly }
        guard self.find(id: id) != nil else { throw DigAgentError.notFound }
        let text = try Self.boundedText(text, field: "text", limit: 500)
        let source = try Self.boundedText(source, field: "source", limit: 300)
        self.update(id, at: date) { $0.diggerNotes.append(DigAgentNote(at: date, text: text, source: source)) }
    }

    func agentSuggest(
        crateID: UUID?,
        newCrateName: String?,
        findIDs: [UUID],
        reason: String,
        source: String,
        access: DiggingMemorySettings.AgentAccess = .current(),
        at date: Date = .now
    ) throws -> UUID {
        guard access.canRead, access.canSuggest else { throw DigAgentError.suggestionsDisabled }
        guard !self.isReadOnly else { throw DigAgentError.readOnly }
        guard (1 ... 25).contains(findIDs.count) else { throw DigAgentError.invalidArguments("find_ids") }
        guard findIDs.allSatisfy({ self.find(id: $0) != nil }) else { throw DigAgentError.notFound }
        let reason = try Self.boundedText(reason, field: "reason", limit: 500)
        let source = try Self.boundedText(source, field: "source", limit: 300)
        let targetID: UUID
        if let crateID {
            guard self.crate(id: crateID) != nil else { throw DigAgentError.notFound }
            targetID = crateID
        } else if let newCrateName, !newCrateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let created = self.createCrate(name: newCrateName, createdBy: .digger(reason: reason, source: source, engine: nil), at: date) else {
                throw DigAgentError.readOnly
            }
            targetID = created
        } else {
            throw DigAgentError.invalidArguments("crate_id")
        }
        let suggestion = DigSuggestion(reason: reason, source: source, at: date)
        self.updateCrate(targetID, at: date) { crate in
            for findID in findIDs where !crate.entries.contains(where: { $0.findID == findID }) {
                crate.entries.append(DigCrateEntry(findID: findID, suggestion: suggestion))
            }
        }
        return targetID
    }

    nonisolated static func searchText(for find: DigFind, includeNotes: Bool) -> String {
        let subject = find.subject
        var parts = [subject.title, subject.artist, subject.version, subject.release, subject.label, subject.catalogNumber]
            .compactMap(\.self)
        parts.append(contentsOf: find.tags)
        if includeNotes {
            parts.append(find.why)
        }
        return DigIdentity.normalize(parts.joined(separator: " "))
    }

    nonisolated static func agentSummary(_ find: DigFind, includeNotes: Bool) -> DigAgentFindSummary {
        let subject = find.subject
        let first = find.firstSighting
        return DigAgentFindSummary(
            id: find.id,
            kind: subject.kind.rawValue,
            artist: subject.artist,
            title: subject.title,
            version: subject.version,
            label: subject.label,
            catalogNumber: subject.catalogNumber,
            liked: find.liked,
            verdict: find.verdict.rawValue,
            acquisition: find.acquisition.rawValue,
            uses: find.uses.map(\.rawValue).sorted(),
            tags: find.tags,
            revisitAfter: find.revisitAfter,
            firstHeard: first.map {
                DigAgentFindSummary.FirstHeard(
                    source: $0.source.rawValue,
                    url: $0.pageURL,
                    container: $0.container?.title,
                    position: $0.positionSeconds
                )
            },
            links: DigAgentFindSummary.Links(
                bandcampURL: subject.ids.bandcampTrackURL ?? subject.ids.bandcampAlbumURL,
                ytmVideoId: subject.ids.ytmVideoId,
                youtubeVideoId: subject.ids.youtubeVideoId,
                discogsReleaseId: subject.ids.discogsReleaseId
            ),
            why: includeNotes ? find.why : nil,
            diggerNotes: find.diggerNotes.map(\.text)
        )
    }

    private static func boundedText(_ text: String, field: String, limit: Int) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= limit else { throw DigAgentError.invalidArguments(field) }
        return trimmed
    }
}
