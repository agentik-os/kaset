import DiggerKit
import Foundation
import Testing

@Suite("AI Digger undo")
struct AIDiggerUndoTests {
    private static let day: TimeInterval = 24 * 3600

    private static func like(_ target: String) -> AIDiggerActionRequest {
        AIDiggerActionRequest(kind: .ytmLike, target: target, subject: AIDiggerSubject(artists: ["DJ F.E.X"]))
    }

    @Test("Each write kind has its inverse; forbidden kinds have none")
    func inverses() {
        #expect(AIDiggerUndoInverse(undoing: .ytmLike) == .unlikeTrack)
        #expect(AIDiggerUndoInverse(undoing: .ytLikeVideo) == .unlikeTrack)
        #expect(AIDiggerUndoInverse(undoing: .bandcampWishlistAdd) == .removeFromWishlist)
        #expect(AIDiggerUndoInverse(undoing: .bandcampFollow) == .unfollow)
        #expect(AIDiggerUndoInverse(undoing: .ytmSubscribeArtist) == .unfollow)
        #expect(AIDiggerUndoInverse(undoing: .ytmPlaylistAdd) == .removeTrackFromPlaylist)
        #expect(AIDiggerUndoInverse(undoing: .ytmPlaylistCreate) == .removeAgentCreatedPlaylist)
        for kind in AIDiggerActionKind.alwaysForbidden {
            #expect(AIDiggerUndoInverse(undoing: kind) == nil)
        }
    }

    @Test("Push records the action and its inverse with a 7-day expiry")
    func push() throws {
        var stack = AIDiggerUndoStack()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let request = AIDiggerActionRequest(kind: .ytmPlaylistAdd, target: " t1 ", playlistID: "PL1")
        let pushed = stack.push(request, at: date)
        let entry = try #require(pushed)
        #expect(entry.kind == .ytmPlaylistAdd)
        #expect(entry.target == "t1")
        #expect(entry.playlistID == "PL1")
        #expect(entry.inverse == .removeTrackFromPlaylist)
        #expect(entry.expiresAt == date.addingTimeInterval(7 * Self.day))
        #expect(!entry.undone)
        #expect(stack.pending(at: date) == [entry])
        let forbidden = stack.push(AIDiggerActionRequest(kind: .purchase, target: "x"), at: date)
        #expect(forbidden == nil)
        #expect(stack.count == 1)
    }

    @Test("Expired entries are no longer pending and are pruned")
    func expiry() {
        var stack = AIDiggerUndoStack()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        stack.push(Self.like("old"), at: date)
        stack.push(Self.like("new"), at: date.addingTimeInterval(3 * Self.day))
        #expect(stack.pending(at: date.addingTimeInterval(6 * Self.day)).count == 2)
        let later = date.addingTimeInterval(7 * Self.day)
        #expect(stack.pending(at: later).map(\.target) == ["new"])
        stack.prune(at: later)
        #expect(stack.entries.map(\.target) == ["new"])
    }

    @Test("The stack keeps the newest 200 entries")
    func capacity() {
        var stack = AIDiggerUndoStack()
        #expect(stack.capacity == 200)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        for index in 0 ..< 205 {
            stack.push(Self.like("t\(index)"), at: date)
        }
        #expect(stack.count == 200)
        #expect(stack.entries.first?.target == "t5")
    }

    @Test("markUndone flips the flag once")
    func markUndone() throws {
        var stack = AIDiggerUndoStack()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let pushed = stack.push(Self.like("a"), at: date)
        let entry = try #require(pushed)
        let marked = stack.markUndone(entry.id, at: date)
        let undone = try #require(marked)
        #expect(undone.undone)
        #expect(stack.pending(at: date).isEmpty)
        let again = stack.markUndone(entry.id, at: date)
        #expect(again == nil)
        let unknown = stack.markUndone(UUID(), at: date)
        #expect(unknown == nil)

        let pushedExpiring = stack.push(Self.like("b"), at: date)
        let expiring = try #require(pushedExpiring)
        let late = stack.markUndone(expiring.id, at: date.addingTimeInterval(8 * Self.day))
        #expect(late == nil)
    }

    @Test("Undoing an action vetoes its target, so the agent cannot repeat it on any day")
    func undoAddsVeto() throws {
        var state = AIDiggerPolicyState()
        let date = try AIDiggerTestFiles.madrid(2026, 12, 3, 12, 0)
        #expect(state.evaluate(Self.like("a"), origin: "ollama", at: date) == .allow)
        let recorded = state.recordExecuted(Self.like("a"), origin: "ollama", at: date)
        let entry = try #require(recorded)
        let undone = state.markUndone(entry.id, origin: "user", at: date)
        #expect(undone != nil)
        #expect(state.vetoes.isVetoed(target: "a"))
        #expect(state.audit.entries(outcome: .undone).count == 1)

        let nextWeek = try AIDiggerTestFiles.madrid(2026, 12, 10, 12, 0)
        #expect(state.evaluate(Self.like("a"), origin: "ollama", at: nextWeek) == .deny(.userVetoed))
        #expect(state.evaluate(Self.like("b"), origin: "ollama", at: nextWeek) == .allow)
    }

    @Test("Undoing a follow also vetoes the artist")
    func undoFollowVetoesArtist() throws {
        var state = AIDiggerPolicyState()
        let date = try AIDiggerTestFiles.madrid(2026, 12, 3, 12, 0)
        let follow = AIDiggerActionRequest(kind: .bandcampFollow, target: "https://okain.bandcamp.com", subject: AIDiggerSubject(artists: ["Okain"]))
        let recorded = state.recordExecuted(follow, origin: "ollama", at: date)
        let entry = try #require(recorded)
        state.markUndone(entry.id, origin: "user", at: date)
        let subscribe = AIDiggerActionRequest(kind: .ytmSubscribeArtist, target: "UC-okain", subject: AIDiggerSubject(artists: ["OKAIN"]))
        #expect(state.evaluate(subscribe, origin: "ollama", at: date) == .deny(.userVetoed))
    }

    @Test("Undo does not refund quota")
    func noQuotaRefund() throws {
        var state = AIDiggerPolicyState(configuration: AIDiggerPolicyConfiguration(quotas: AIDiggerQuotas(likesPerDay: 1)))
        let date = try AIDiggerTestFiles.madrid(2026, 12, 3, 12, 0)
        let recorded = state.recordExecuted(Self.like("a"), origin: "ollama", at: date)
        let entry = try #require(recorded)
        state.markUndone(entry.id, origin: "user", at: date)
        #expect(state.ledger.count(.likes, on: "2026-12-03") == 1)
        #expect(state.evaluate(Self.like("b"), origin: "ollama", at: date) == .deny(.quotaExceeded(.likes, limit: 1)))
    }

    @Test("The agent itself still cannot unlike, unfollow, delete or remove, in either mode")
    func inversesAreNotAgentActions() throws {
        let date = try AIDiggerTestFiles.madrid(2026, 12, 3, 12, 0)
        for autonomy in AIDiggerAutonomy.allCases {
            var state = AIDiggerPolicyState(configuration: AIDiggerPolicyConfiguration(autonomy: autonomy))
            for kind in [AIDiggerActionKind.unlike, .unfollow, .delete, .wishlistRemove, .playlistRemove, .playlistDelete] {
                let request = AIDiggerActionRequest(kind: kind, target: "x")
                #expect(state.evaluate(request, origin: "ollama", at: date, confirmedByUser: true) == .deny(.forbidden(kind)))
            }
        }
    }
}
