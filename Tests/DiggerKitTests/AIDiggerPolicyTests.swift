import DiggerKit
import Foundation
import Testing

final class AIDiggerTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date) {
        self.current = date
    }

    var date: Date {
        get { self.lock.withLock { self.current } }
        set { self.lock.withLock { self.current = newValue } }
    }
}

@Suite("AI Digger policy")
struct AIDiggerPolicyTests {
    private static func madrid(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) throws -> Date {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = try #require(TimeZone(identifier: "Europe/Madrid"))
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return try #require(components.date)
    }

    private static func policy(
        _ configuration: AIDiggerPolicyConfiguration = .default,
        at date: Date
    ) -> (AIDiggerPolicy, AIDiggerTestClock) {
        let clock = AIDiggerTestClock(date)
        return (AIDiggerPolicy(configuration: configuration, now: { clock.date }), clock)
    }

    private static func like(_ id: String) -> AIDiggerActionRequest {
        AIDiggerActionRequest(kind: .ytmLike, target: id, subject: AIDiggerSubject(artists: ["DJ F.E.X"]))
    }

    @Test("Defaults match the spec")
    func defaults() {
        let configuration = AIDiggerPolicyConfiguration.default
        #expect(configuration.autonomy == .auto)
        #expect(configuration.timeZoneIdentifier == "Europe/Madrid")
        #expect(configuration.quotas.likesPerDay == 30)
        #expect(configuration.quotas.wishlistAddsPerDay == 15)
        #expect(configuration.quotas.followsPerDay == 10)
        #expect(configuration.quotas.playlistsPerDay == 3)
        #expect(configuration.quotas.playlistTracksPerImport == 60)
        #expect(configuration.blocklist.artists == ["David Guetta"])
        #expect(configuration.blocklist.tags == ["big room", "edm", "commercial"])
        #expect(configuration.calendar.timeZone.identifier == "Europe/Madrid")
    }

    @Test(
        "Each quota allows exactly its limit, then denies",
        arguments: [
            (AIDiggerActionKind.ytmLike, AIDiggerQuotaCategory.likes, 30),
            (.bandcampWishlistAdd, .wishlistAdds, 15),
            (.bandcampFollow, .follows, 10),
            (.ytmPlaylistCreate, .playlistsCreated, 3),
        ]
    )
    func quotaLimit(kind: AIDiggerActionKind, category: AIDiggerQuotaCategory, limit: Int) throws {
        let (policy, _) = try Self.policy(at: Self.madrid(2026, 12, 3, 12, 0))
        var ledger = AIDiggerActionLedger()
        for index in 0 ..< limit {
            let request = AIDiggerActionRequest(kind: kind, target: "target-\(index)")
            #expect(policy.authorize(request, ledger: &ledger) == .allow)
        }
        let over = AIDiggerActionRequest(kind: kind, target: "target-over")
        #expect(policy.authorize(over, ledger: &ledger) == .deny(.quotaExceeded(category, limit: limit)))
        #expect(ledger.count(category, on: policy.today) == limit)
    }

    @Test("YouTube Music and YouTube likes share the likes quota, Bandcamp follow and YTM subscribe share follows")
    func sharedQuotas() throws {
        let configuration = AIDiggerPolicyConfiguration(quotas: AIDiggerQuotas(likesPerDay: 2, followsPerDay: 2))
        let (policy, _) = try Self.policy(configuration, at: Self.madrid(2026, 12, 3, 12, 0))
        var ledger = AIDiggerActionLedger()
        #expect(policy.authorize(AIDiggerActionRequest(kind: .ytmLike, target: "a"), ledger: &ledger) == .allow)
        #expect(policy.authorize(AIDiggerActionRequest(kind: .ytLikeVideo, target: "b"), ledger: &ledger) == .allow)
        #expect(policy.authorize(AIDiggerActionRequest(kind: .ytmLike, target: "c"), ledger: &ledger) == .deny(.quotaExceeded(.likes, limit: 2)))
        #expect(policy.authorize(AIDiggerActionRequest(kind: .bandcampFollow, target: "d"), ledger: &ledger) == .allow)
        #expect(policy.authorize(AIDiggerActionRequest(kind: .ytmSubscribeArtist, target: "e"), ledger: &ledger) == .allow)
        #expect(policy.authorize(AIDiggerActionRequest(kind: .bandcampFollow, target: "f"), ledger: &ledger) == .deny(.quotaExceeded(.follows, limit: 2)))
    }

    @Test("Quotas reset at midnight in Europe/Madrid, not at midnight UTC")
    func dayRollover() throws {
        let configuration = AIDiggerPolicyConfiguration(quotas: AIDiggerQuotas(likesPerDay: 1))
        let (policy, clock) = try Self.policy(configuration, at: Self.madrid(2026, 12, 3, 23, 59, 30))
        var ledger = AIDiggerActionLedger()
        #expect(policy.today == "2026-12-03")
        #expect(policy.authorize(Self.like("a"), ledger: &ledger) == .allow)
        #expect(policy.authorize(Self.like("b"), ledger: &ledger) == .deny(.quotaExceeded(.likes, limit: 1)))

        clock.date = try Self.madrid(2026, 12, 4, 0, 0, 30)
        #expect(policy.today == "2026-12-04")
        #expect(policy.authorize(Self.like("b"), ledger: &ledger) == .allow)
        #expect(ledger.day == "2026-12-04")
        #expect(ledger.count(.likes, on: "2026-12-04") == 1)
    }

    @Test("23:30 UTC on 3 December is already 4 December in Madrid")
    func madridDayKey() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        let date = try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 23, minute: 30)))
        #expect(AIDiggerActionLedger.dayKey(for: date, calendar: AIDiggerPolicyConfiguration.default.calendar) == "2026-12-04")
        #expect(AIDiggerActionLedger.dayKey(for: date, calendar: utc) == "2026-12-03")
    }

    @Test("The time zone is injectable")
    func injectedTimeZone() throws {
        let date = try Self.madrid(2026, 12, 4, 0, 30)
        let newYork = AIDiggerPolicyConfiguration(timeZoneIdentifier: "America/New_York")
        let (policy, _) = Self.policy(newYork, at: date)
        #expect(policy.today == "2026-12-03")
    }

    @Test("Repeating the same action on the same target the same day is a no-op")
    func idempotentRepeat() throws {
        let (policy, clock) = try Self.policy(at: Self.madrid(2026, 12, 3, 9, 0))
        var ledger = AIDiggerActionLedger()
        #expect(policy.authorize(Self.like("UfjeNYKL95o"), ledger: &ledger) == .allow)
        #expect(policy.authorize(Self.like("UfjeNYKL95o"), ledger: &ledger) == .deny(.alreadyDoneToday))
        #expect(policy.authorize(Self.like(" UfjeNYKL95o "), ledger: &ledger) == .deny(.alreadyDoneToday))
        #expect(ledger.count(.likes, on: policy.today) == 1)

        let other = AIDiggerActionRequest(kind: .bandcampFollow, target: "UfjeNYKL95o")
        #expect(policy.authorize(other, ledger: &ledger) == .allow)

        clock.date = try Self.madrid(2026, 12, 4, 9, 0)
        #expect(policy.evaluate(Self.like("UfjeNYKL95o"), ledger: ledger) == .allow)
    }

    @Test("Recording the same request twice counts once")
    func ledgerRecordIsIdempotent() {
        var ledger = AIDiggerActionLedger()
        ledger.record(Self.like("x"), on: "2026-12-03")
        ledger.record(Self.like("x"), on: "2026-12-03")
        #expect(ledger.count(.likes, on: "2026-12-03") == 1)
        #expect(ledger.count(.likes, on: "2026-12-04") == 0)
    }

    @Test(
        "Blocked artist credits",
        arguments: [
            "David Guetta",
            "DAVID GUETTA",
            "Dávid Guetta",
            "Sia & David Guetta",
            "feat. David Guetta",
            "Artist x David Guetta",
            "Someone vs. David Guetta",
            "David Guetta, Sia",
            "Titanium (feat. David Guetta)",
        ]
    )
    func blockedArtists(credit: String) {
        #expect(AIDiggerBlocklist.default.blockedArtist(in: credit) == "David Guetta")
    }

    @Test(
        "Unrelated names are not blocked",
        arguments: [
            "DJ F.E.X",
            "Okain",
            "Tripmastaz",
            "Butch",
            "Guetta",
            "David",
            "David Guettard",
            "Davidguetta Tribute",
            "",
        ]
    )
    func unrelatedArtists(credit: String) {
        #expect(AIDiggerBlocklist.default.blockedArtist(in: credit) == nil)
    }

    @Test("Blocked tags match whole tags, ignoring case and separators")
    func blockedTags() {
        let blocklist = AIDiggerBlocklist.default
        #expect(blocklist.blockedTag(in: "Big Room") == "big room")
        #expect(blocklist.blockedTag(in: "big-room") == "big room")
        #expect(blocklist.blockedTag(in: "EDM") == "edm")
        #expect(blocklist.blockedTag(in: "commercial") == "commercial")
        #expect(blocklist.blockedTag(in: "techno") == nil)
        #expect(blocklist.blockedTag(in: "acid house") == nil)
        #expect(blocklist.blockedTag(in: "big room house") == nil)
    }

    @Test("A blocked subject is never suggested and never acted on")
    func blockedSubject() throws {
        let (policy, _) = try Self.policy(at: Self.madrid(2026, 12, 3, 12, 0))
        let guetta = AIDiggerSubject(artists: ["Sia & David Guetta"], title: "Titanium")
        #expect(policy.evaluateSuggestion(guetta) == .deny(.blockedArtist("David Guetta")))
        var ledger = AIDiggerActionLedger()
        let request = AIDiggerActionRequest(kind: .ytmLike, target: "abc", subject: guetta)
        #expect(policy.authorize(request, ledger: &ledger) == .deny(.blockedArtist("David Guetta")))
        #expect(ledger.keys.isEmpty)

        let tagged = AIDiggerSubject(artists: ["Okain"], tags: ["techno", "EDM"])
        #expect(policy.evaluateSuggestion(tagged) == .deny(.blockedTag("edm")))
        #expect(policy.evaluateSuggestion(AIDiggerSubject(artists: ["Okain"], tags: ["techno"])) == .allow)
        #expect(AIDiggerDenial.blockedArtist("David Guetta").logLine == "blocked artist David Guetta")
    }

    @Test("The blocklist is configurable")
    func customBlocklist() {
        let blocklist = AIDiggerBlocklist(artists: ["Some Artist"], tags: ["trance"])
        #expect(blocklist.blockedArtist(in: "David Guetta") == nil)
        #expect(blocklist.blockedArtist(in: "Other & Some Artist") == "Some Artist")
        #expect(blocklist.blockedTag(in: "Trance") == "trance")
        #expect(blocklist.blockedTag(in: "edm") == nil)
    }

    @Test("Forbidden kinds are denied in both modes, even when confirmed")
    func forbiddenKinds() throws {
        let date = try Self.madrid(2026, 12, 3, 12, 0)
        #expect(AIDiggerActionKind.alwaysForbidden == [
            .purchase, .delete, .unlike, .unfollow, .wishlistRemove, .playlistRemove, .playlistDelete, .postOrMessage, .newsletterOptIn,
        ])
        for autonomy in AIDiggerAutonomy.allCases {
            let (policy, _) = Self.policy(AIDiggerPolicyConfiguration(autonomy: autonomy), at: date)
            for kind in AIDiggerActionKind.alwaysForbidden {
                var ledger = AIDiggerActionLedger()
                let request = AIDiggerActionRequest(kind: kind, target: "x")
                #expect(policy.authorize(request, ledger: &ledger, confirmedByUser: true) == .deny(.forbidden(kind)))
                #expect(ledger.keys.isEmpty)
            }
        }
    }

    @Test("Confirm mode never auto-allows a write")
    func confirmMode() throws {
        let (policy, _) = try Self.policy(AIDiggerPolicyConfiguration(autonomy: .confirm), at: Self.madrid(2026, 12, 3, 12, 0))
        let writes = AIDiggerActionKind.allCases.filter { !$0.isAlwaysForbidden }
        for kind in writes {
            var ledger = AIDiggerActionLedger()
            let request = AIDiggerActionRequest(kind: kind, target: "x", playlistID: "PL1")
            #expect(policy.authorize(request, ledger: &ledger) == .deny(.confirmationRequired))
            #expect(ledger.keys.isEmpty)
            #expect(policy.authorize(request, ledger: &ledger, confirmedByUser: true) == .allow)
        }
    }

    @Test("Confirmation does not bypass quotas or the blocklist")
    func confirmationKeepsGuardrails() throws {
        let configuration = AIDiggerPolicyConfiguration(autonomy: .confirm, quotas: AIDiggerQuotas(wishlistAddsPerDay: 1))
        let (policy, _) = try Self.policy(configuration, at: Self.madrid(2026, 12, 3, 12, 0))
        var ledger = AIDiggerActionLedger()
        let first = AIDiggerActionRequest(kind: .bandcampWishlistAdd, target: "https://dj-fex.bandcamp.com/track/amor")
        #expect(policy.authorize(first, ledger: &ledger, confirmedByUser: true) == .allow)
        let second = AIDiggerActionRequest(kind: .bandcampWishlistAdd, target: "https://okain.bandcamp.com")
        #expect(policy.authorize(second, ledger: &ledger, confirmedByUser: true) == .deny(.quotaExceeded(.wishlistAdds, limit: 1)))
        let blocked = AIDiggerActionRequest(kind: .ytmLike, target: "y", subject: AIDiggerSubject(artists: ["David Guetta"]))
        #expect(policy.authorize(blocked, ledger: &ledger, confirmedByUser: true) == .deny(.blockedArtist("David Guetta")))
    }

    @Test("Playlist adds are capped per imported playlist and never duplicated")
    func playlistImportCap() throws {
        let configuration = AIDiggerPolicyConfiguration(quotas: AIDiggerQuotas(playlistTracksPerImport: 2))
        let (policy, _) = try Self.policy(configuration, at: Self.madrid(2026, 12, 3, 12, 0))
        var ledger = AIDiggerActionLedger()
        let add = { (track: String, playlist: String) in
            AIDiggerActionRequest(kind: .ytmPlaylistAdd, target: track, playlistID: playlist)
        }
        #expect(policy.authorize(add("t1", "PL1"), ledger: &ledger) == .allow)
        #expect(policy.authorize(add("t1", "PL1"), ledger: &ledger) == .deny(.alreadyDoneToday))
        #expect(policy.authorize(add("t2", "PL1"), ledger: &ledger) == .allow)
        #expect(policy.authorize(add("t3", "PL1"), ledger: &ledger) == .deny(.playlistImportCapReached(limit: 2)))
        #expect(policy.authorize(add("t1", "PL2"), ledger: &ledger) == .allow)
        #expect(ledger.tracksAdded(toPlaylist: "PL1") == 2)
        #expect(policy.evaluate(AIDiggerActionRequest(kind: .ytmPlaylistAdd, target: "t4"), ledger: ledger) == .deny(.missingTarget))
    }

    @Test("The per-import cap and playlist dedupe survive midnight; daily quotas do not")
    func playlistStateSurvivesRollover() throws {
        let configuration = AIDiggerPolicyConfiguration(quotas: AIDiggerQuotas(likesPerDay: 1, playlistTracksPerImport: 2))
        let (policy, clock) = try Self.policy(configuration, at: Self.madrid(2026, 12, 3, 23, 59))
        var ledger = AIDiggerActionLedger()
        let add = { (track: String) in
            AIDiggerActionRequest(kind: .ytmPlaylistAdd, target: track, playlistID: "PL1")
        }
        #expect(policy.authorize(add("t1"), ledger: &ledger) == .allow)
        #expect(policy.authorize(Self.like("a"), ledger: &ledger) == .allow)

        clock.date = try Self.madrid(2026, 12, 4, 0, 1)
        #expect(policy.authorize(add("t1"), ledger: &ledger) == .deny(.alreadyInPlaylist))
        #expect(policy.authorize(add("t2"), ledger: &ledger) == .allow)
        #expect(policy.authorize(add("t3"), ledger: &ledger) == .deny(.playlistImportCapReached(limit: 2)))
        #expect(policy.authorize(Self.like("b"), ledger: &ledger) == .allow)
        #expect(ledger.tracksAdded(toPlaylist: "PL1") == 2)
    }

    @Test("Empty targets are denied")
    func missingTarget() throws {
        let (policy, _) = try Self.policy(at: Self.madrid(2026, 12, 3, 12, 0))
        #expect(policy.evaluate(AIDiggerActionRequest(kind: .ytmLike, target: "  "), ledger: AIDiggerActionLedger()) == .deny(.missingTarget))
    }

    @Test("Configuration and ledger round-trip through JSON")
    func jsonRoundTrip() throws {
        let configuration = AIDiggerPolicyConfiguration(
            autonomy: .confirm,
            quotas: AIDiggerQuotas(likesPerDay: 5, wishlistAddsPerDay: 4, followsPerDay: 3, playlistsPerDay: 2, playlistTracksPerImport: 40),
            blocklist: AIDiggerBlocklist(artists: ["David Guetta", "Someone"], tags: ["edm"]),
            timeZoneIdentifier: "Europe/Paris"
        )
        let data = try JSONEncoder().encode(configuration)
        #expect(try JSONDecoder().decode(AIDiggerPolicyConfiguration.self, from: data) == configuration)
        let defaults = try JSONEncoder().encode(AIDiggerPolicyConfiguration.default)
        #expect(try JSONDecoder().decode(AIDiggerPolicyConfiguration.self, from: defaults) == .default)

        var ledger = AIDiggerActionLedger()
        ledger.record(Self.like("a"), on: "2026-12-03")
        ledger.record(AIDiggerActionRequest(kind: .ytmPlaylistAdd, target: "t", playlistID: "PL"), on: "2026-12-03")
        let ledgerData = try JSONEncoder().encode(ledger)
        #expect(try JSONDecoder().decode(AIDiggerActionLedger.self, from: ledgerData) == ledger)
        let object = try #require(try JSONSerialization.jsonObject(with: ledgerData) as? [String: Any])
        let counts = try #require(object["counts"] as? [String: Int])
        #expect(counts["likes"] == 1)
    }
}
