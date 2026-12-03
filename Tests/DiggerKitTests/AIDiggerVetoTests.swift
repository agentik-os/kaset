import DiggerKit
import Foundation
import Testing

@Suite("AI Digger veto list")
struct AIDiggerVetoTests {
    @Test("A vetoed id is denied for any kind, on any day")
    func vetoedTarget() throws {
        var vetoes = AIDiggerVetoList()
        vetoes.veto(target: " UfjeNYKL95o ", at: Date(timeIntervalSince1970: 0))
        for date in try [AIDiggerTestFiles.madrid(2026, 12, 3, 12, 0), AIDiggerTestFiles.madrid(2027, 6, 1, 9, 0)] {
            let policy = AIDiggerPolicy(now: { date })
            for kind in [AIDiggerActionKind.ytmLike, .ytLikeVideo, .bandcampFollow] {
                let request = AIDiggerActionRequest(kind: kind, target: "UfjeNYKL95o")
                #expect(policy.evaluate(request, ledger: AIDiggerActionLedger(), vetoes: vetoes) == .deny(.userVetoed))
            }
            #expect(policy.evaluate(AIDiggerActionRequest(kind: .ytmLike, target: "BcZdFAF_Gf0"), ledger: AIDiggerActionLedger(), vetoes: vetoes) == .allow)
        }
        #expect(!vetoes.isVetoed(target: "ufjeNYKL95o"))
    }

    @Test("A vetoed artist is matched like the blocklist, ignoring case and diacritics")
    func vetoedArtist() throws {
        var vetoes = AIDiggerVetoList()
        vetoes.veto(artist: "Tripmastaz", at: Date(timeIntervalSince1970: 0))
        let date = try AIDiggerTestFiles.madrid(2026, 12, 3, 12, 0)
        let policy = AIDiggerPolicy(now: { date })
        let credits = ["TRIPMASTAZ", "Trípmastaz", "Okain & Tripmastaz", "feat. Tripmastaz"]
        for credit in credits {
            let request = AIDiggerActionRequest(kind: .ytmLike, target: credit, subject: AIDiggerSubject(artists: [credit]))
            #expect(policy.evaluate(request, ledger: AIDiggerActionLedger(), vetoes: vetoes) == .deny(.userVetoed), "\(credit)")
        }
        let titled = AIDiggerActionRequest(
            kind: .ytmLike,
            target: "v1",
            subject: AIDiggerSubject(artists: ["Various Artists"], title: "Tripmastaz - Track")
        )
        #expect(policy.evaluate(titled, ledger: AIDiggerActionLedger(), vetoes: vetoes) == .deny(.userVetoed))
        for credit in ["Okain", "Tripmastazz", "Butch"] {
            let request = AIDiggerActionRequest(kind: .ytmLike, target: credit, subject: AIDiggerSubject(artists: [credit]))
            #expect(policy.evaluate(request, ledger: AIDiggerActionLedger(), vetoes: vetoes) == .allow, "\(credit)")
        }
    }

    @Test("The list keeps the newest 2,000 vetoes and does not duplicate")
    func capacity() {
        var vetoes = AIDiggerVetoList()
        #expect(vetoes.capacity == 2000)
        for index in 0 ..< 2005 {
            vetoes.veto(target: "t\(index)", at: Date(timeIntervalSince1970: Double(index)))
        }
        #expect(vetoes.count == 2000)
        #expect(!vetoes.isVetoed(target: "t4"))
        #expect(vetoes.isVetoed(target: "t5"))
        #expect(vetoes.isVetoed(target: "t2004"))
        vetoes.veto(target: "t5", at: Date(timeIntervalSince1970: 9999))
        #expect(vetoes.count == 2000)
        #expect(vetoes.entries.last?.value == "t5")
        vetoes.veto(target: "  ", at: Date(timeIntervalSince1970: 0))
        #expect(vetoes.count == 2000)
    }

    @Test("The list round-trips through JSON")
    func jsonRoundTrip() throws {
        var vetoes = AIDiggerVetoList()
        vetoes.veto(target: "a", at: Date(timeIntervalSince1970: 1))
        vetoes.veto(artist: "Dávid Okain", at: Date(timeIntervalSince1970: 2))
        #expect(vetoes.entries.last?.value == "david okain")
        #expect(try JSONDecoder().decode(AIDiggerVetoList.self, from: JSONEncoder().encode(vetoes)) == vetoes)
    }
}
