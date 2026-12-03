import DiggerKit
import Foundation
import Testing

@Suite("AI Digger audit log")
struct AIDiggerAuditLogTests {
    private static func request(_ target: String, kind: AIDiggerActionKind = .ytmLike) -> AIDiggerActionRequest {
        AIDiggerActionRequest(kind: kind, target: target, subject: AIDiggerSubject(artists: ["Okain"], title: "Track"))
    }

    @Test("The log keeps the newest 5,000 entries")
    func capacity() {
        var log = AIDiggerAuditLog()
        #expect(log.capacity == 5000)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for index in 0 ..< 5005 {
            log.append(Self.request("t\(index)"), outcome: .executed, origin: "test", at: start.addingTimeInterval(Double(index)))
        }
        #expect(log.count == 5000)
        #expect(log.entries.first?.subject.target == "t5")
        #expect(log.entries.last?.subject.target == "t5004")
    }

    @Test("Filters by date, kind and outcome")
    func filters() {
        var log = AIDiggerAuditLog()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        log.append(Self.request("a"), outcome: .allowed, origin: "ollama", at: start)
        log.append(Self.request("a"), outcome: .executed, origin: "ollama", at: start.addingTimeInterval(1))
        log.append(Self.request("b", kind: .bandcampFollow), outcome: .denied(.quotaExceeded(.follows, limit: 10)), origin: "watch", at: start.addingTimeInterval(2))
        log.append(Self.request("c", kind: .bandcampWishlistAdd), outcome: .failed(code: "not_signed_in"), origin: "claude", at: start.addingTimeInterval(3))
        log.append(Self.request("a"), outcome: .undone, origin: "user", at: start.addingTimeInterval(4))

        #expect(log.entries().count == 5)
        #expect(log.entries(since: start.addingTimeInterval(2)).count == 3)
        #expect(log.entries(kind: .ytmLike).count == 3)
        #expect(log.entries(outcome: .denied).map(\.subject.target) == ["b"])
        #expect(log.entries(since: start.addingTimeInterval(1), kind: .ytmLike, outcome: .undone).count == 1)
        #expect(log.entries(outcome: .failed).first?.outcome == .failed(code: "not_signed_in"))
    }

    @Test("Today's summary counts per kind and outcome within the Madrid day")
    func todaySummaryAcrossMidnight() throws {
        let calendar = AIDiggerPolicyConfiguration.default.calendar
        var log = AIDiggerAuditLog()
        try log.append(Self.request("late"), outcome: .executed, origin: "watch", at: AIDiggerTestFiles.madrid(2026, 12, 3, 23, 59))
        try log.append(Self.request("early"), outcome: .executed, origin: "watch", at: AIDiggerTestFiles.madrid(2026, 12, 4, 0, 1))
        try log.append(Self.request("early"), outcome: .denied(.alreadyDoneToday), origin: "watch", at: AIDiggerTestFiles.madrid(2026, 12, 4, 0, 2))
        try log.append(Self.request("w", kind: .bandcampWishlistAdd), outcome: .executed, origin: "watch", at: AIDiggerTestFiles.madrid(2026, 12, 4, 9, 0))

        let fourth = try log.todaySummary(calendar: calendar, now: AIDiggerTestFiles.madrid(2026, 12, 4, 12, 0))
        #expect(fourth.day == "2026-12-04")
        #expect(fourth.count(kind: .ytmLike, outcome: .executed) == 1)
        #expect(fourth.count(kind: .ytmLike, outcome: .denied) == 1)
        #expect(fourth.count(kind: .bandcampWishlistAdd) == 1)
        #expect(fourth.count() == 3)

        let third = try log.todaySummary(calendar: calendar, now: AIDiggerTestFiles.madrid(2026, 12, 3, 8, 0))
        #expect(third.day == "2026-12-03")
        #expect(third.count() == 1)
        #expect(third.count(kind: .ytmLike, outcome: .executed) == 1)

        let empty = try log.todaySummary(calendar: calendar, now: AIDiggerTestFiles.madrid(2026, 12, 5, 8, 0))
        #expect(empty.isEmpty)
    }

    @Test("A policy denial maps to exactly one entry carrying its log line")
    func denialMapsToOneEntry() throws {
        var state = AIDiggerPolicyState()
        let blocked = AIDiggerActionRequest(kind: .ytmLike, target: "x", subject: AIDiggerSubject(artists: ["Sia & David Guetta"]))
        let decision = try state.evaluate(blocked, origin: "ollama", at: AIDiggerTestFiles.madrid(2026, 12, 3, 12, 0))
        #expect(decision == .deny(.blockedArtist("David Guetta")))
        #expect(state.audit.count == 1)
        let entry = try #require(state.audit.entries.first)
        #expect(entry.outcome == .denied(.blockedArtist("David Guetta")))
        #expect(entry.note == AIDiggerDenial.blockedArtist("David Guetta").logLine)
        #expect(entry.origin == "ollama")
        #expect(entry.subject == AIDiggerAuditSubject(artist: "Sia & David Guetta", title: nil, target: "x"))
    }

    @Test("Entries hold only the documented fields, so no request body or secret fits")
    func entryFieldsAreClosed() throws {
        let entry = AIDiggerAuditEntry(
            timestamp: Date(timeIntervalSince1970: 0),
            kind: .ytmLike,
            subject: AIDiggerAuditSubject(artist: "Okain", title: "T", target: "id"),
            outcome: .executed,
            origin: "test",
            note: "n"
        )
        let labels = Set(Mirror(reflecting: entry).children.compactMap(\.label))
        #expect(labels == ["id", "timestamp", "kind", "subject", "outcome", "origin", "note"])
        let subjectLabels = Set(Mirror(reflecting: entry.subject).children.compactMap(\.label))
        #expect(subjectLabels == ["artist", "title", "target"])
        for child in Mirror(reflecting: entry).children {
            #expect(!(child.value is Data))
            #expect(!(child.value is [String: String]))
        }
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any])
        #expect(Set(object.keys) == labels)
    }

    @Test("Export lines are one per entry, tab separated")
    func lines() throws {
        var log = AIDiggerAuditLog()
        log.append(Self.request("UfjeNYKL95o"), outcome: .denied(.paused), origin: "watch", at: Date(timeIntervalSince1970: 1_800_000_000))
        let lines = log.lines()
        #expect(lines.count == 1)
        let fields = try #require(lines.first).components(separatedBy: "\t")
        #expect(fields.count == 6)
        #expect(fields[1] == "ytm_like")
        #expect(fields[2] == "denied: AI Digger is paused")
        #expect(fields[3] == "watch")
        #expect(fields[4] == "Okain · Track · UfjeNYKL95o")
        #expect(fields[5] == "AI Digger is paused")
    }

    @Test("Tabs and newlines inside fields never break the one-row-per-entry export")
    func linesEscapeSeparators() throws {
        var log = AIDiggerAuditLog()
        let request = AIDiggerActionRequest(kind: .ytmLike, target: "id", subject: AIDiggerSubject(artists: ["A\tB"], title: "Line one\nLine two\r\nthree"))
        log.append(request, outcome: .failed(code: "x\ty"), origin: "o\nrigin", at: Date(timeIntervalSince1970: 0), note: "n\to\nte")
        let line = try #require(log.lines().first)
        #expect(!line.contains("\n"))
        #expect(!line.contains("\r"))
        #expect(line.components(separatedBy: "\t").count == 6)
    }

    @Test("The log round-trips through JSON")
    func jsonRoundTrip() throws {
        var log = AIDiggerAuditLog()
        log.append(Self.request("a"), outcome: .failed(code: "auth_expired"), origin: "x", at: Date(timeIntervalSince1970: 1_800_000_000))
        log.append(Self.request("b"), outcome: .denied(.quotaExceeded(.likes, limit: 30)), origin: "x", at: Date(timeIntervalSince1970: 1_800_000_001))
        let decoded = try JSONDecoder().decode(AIDiggerAuditLog.self, from: JSONEncoder().encode(log))
        #expect(decoded == log)
    }
}
