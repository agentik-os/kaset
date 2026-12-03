import Foundation

public struct AIDiggerAuditSubject: Codable, Sendable, Hashable {
    public var artist: String?
    public var title: String?
    public var target: String?

    public init(artist: String? = nil, title: String? = nil, target: String? = nil) {
        self.artist = artist
        self.title = title
        self.target = target
    }

    public init(_ request: AIDiggerActionRequest) {
        let artists = request.subject.artists.filter { !$0.isEmpty }
        self.artist = artists.isEmpty ? nil : artists.joined(separator: ", ")
        self.title = request.subject.title
        self.target = request.target
    }

    public var summary: String {
        [self.artist, self.title, self.target].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

public enum AIDiggerAuditOutcome: Codable, Sendable, Hashable {
    public enum Category: String, Codable, Sendable, CaseIterable {
        case allowed
        case denied
        case executed
        case failed
        case undone
    }

    case allowed
    case denied(AIDiggerDenial)
    case executed
    case failed(code: String)
    case undone

    public var category: Category {
        switch self {
        case .allowed: .allowed
        case .denied: .denied
        case .executed: .executed
        case .failed: .failed
        case .undone: .undone
        }
    }

    public var label: String {
        switch self {
        case .allowed: "allowed"
        case let .denied(denial): "denied: \(denial.logLine)"
        case .executed: "executed"
        case let .failed(code): "failed: \(code)"
        case .undone: "undone"
        }
    }
}

public struct AIDiggerAuditEntry: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var timestamp: Date
    public var kind: AIDiggerActionKind
    public var subject: AIDiggerAuditSubject
    public var outcome: AIDiggerAuditOutcome
    public var origin: String
    public var note: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date,
        kind: AIDiggerActionKind,
        subject: AIDiggerAuditSubject,
        outcome: AIDiggerAuditOutcome,
        origin: String,
        note: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.subject = subject
        self.outcome = outcome
        self.origin = origin
        self.note = note
    }

    static func sanitize(_ field: String) -> String {
        field.components(separatedBy: .newlines).joined(separator: " ").replacingOccurrences(of: "\t", with: " ")
    }

    public var line: String {
        let fields = [
            self.timestamp.formatted(.iso8601),
            self.kind.rawValue,
            self.outcome.label,
            self.origin,
            self.subject.summary,
            self.note ?? "",
        ]
        return fields.map(Self.sanitize).joined(separator: "\t")
    }
}

public struct AIDiggerAuditSummary: Sendable, Equatable {
    public struct Count: Sendable, Hashable {
        public var kind: AIDiggerActionKind
        public var outcome: AIDiggerAuditOutcome.Category
        public var count: Int
    }

    public var day: String
    public var counts: [Count]

    public func count(kind: AIDiggerActionKind? = nil, outcome: AIDiggerAuditOutcome.Category? = nil) -> Int {
        self.counts
            .filter { (kind == nil || $0.kind == kind) && (outcome == nil || $0.outcome == outcome) }
            .reduce(0) { $0 + $1.count }
    }

    public var isEmpty: Bool {
        self.counts.isEmpty
    }
}

public struct AIDiggerAuditLog: Codable, Sendable, Equatable {
    public static let defaultCapacity = 5000

    public private(set) var entries: [AIDiggerAuditEntry]
    public var capacity: Int

    public init(entries: [AIDiggerAuditEntry] = [], capacity: Int = Self.defaultCapacity) {
        self.entries = entries
        self.capacity = capacity
    }

    private enum CodingKeys: String, CodingKey {
        case entries
        case capacity
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.entries = try container.decodeIfPresent([AIDiggerAuditEntry].self, forKey: .entries) ?? []
        self.capacity = try container.decodeIfPresent(Int.self, forKey: .capacity) ?? Self.defaultCapacity
    }

    public var count: Int {
        self.entries.count
    }

    public mutating func append(_ entry: AIDiggerAuditEntry) {
        self.entries.append(entry)
        let overflow = self.entries.count - max(self.capacity, 0)
        if overflow > 0 {
            self.entries.removeFirst(overflow)
        }
    }

    @discardableResult
    public mutating func append(
        _ request: AIDiggerActionRequest,
        outcome: AIDiggerAuditOutcome,
        origin: String,
        at date: Date,
        note: String? = nil
    ) -> AIDiggerAuditEntry {
        let resolvedNote: String? = if case let .denied(denial) = outcome {
            note ?? denial.logLine
        } else {
            note
        }
        let entry = AIDiggerAuditEntry(
            timestamp: date,
            kind: request.kind,
            subject: AIDiggerAuditSubject(request),
            outcome: outcome,
            origin: origin,
            note: resolvedNote
        )
        self.append(entry)
        return entry
    }

    @discardableResult
    public mutating func append(
        _ request: AIDiggerActionRequest,
        decision: AIDiggerDecision,
        origin: String,
        at date: Date
    ) -> AIDiggerAuditEntry {
        switch decision {
        case .allow: self.append(request, outcome: .allowed, origin: origin, at: date)
        case let .deny(denial): self.append(request, outcome: .denied(denial), origin: origin, at: date)
        }
    }

    public func entries(
        since date: Date? = nil,
        kind: AIDiggerActionKind? = nil,
        outcome: AIDiggerAuditOutcome.Category? = nil
    ) -> [AIDiggerAuditEntry] {
        self.entries.filter { entry in
            (date.map { entry.timestamp >= $0 } ?? true)
                && (kind.map { entry.kind == $0 } ?? true)
                && (outcome.map { entry.outcome.category == $0 } ?? true)
        }
    }

    public func todaySummary(calendar: Calendar, now: Date) -> AIDiggerAuditSummary {
        let day = AIDiggerActionLedger.dayKey(for: now, calendar: calendar)
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? now
        var tally: [AIDiggerActionKind: [AIDiggerAuditOutcome.Category: Int]] = [:]
        for entry in self.entries where entry.timestamp >= start && entry.timestamp < end {
            tally[entry.kind, default: [:]][entry.outcome.category, default: 0] += 1
        }
        let counts = AIDiggerActionKind.allCases.flatMap { kind in
            AIDiggerAuditOutcome.Category.allCases.compactMap { outcome in
                tally[kind]?[outcome].map { AIDiggerAuditSummary.Count(kind: kind, outcome: outcome, count: $0) }
            }
        }
        return AIDiggerAuditSummary(day: day, counts: counts)
    }

    public func lines() -> [String] {
        self.entries.map(\.line)
    }
}
