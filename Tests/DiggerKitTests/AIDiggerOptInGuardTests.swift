import DiggerKit
import Foundation
import Testing

@Suite("AI Digger opt-in guard")
struct AIDiggerOptInGuardTests {
    @Test(
        "Consent questions are always declined",
        arguments: [
            "Subscribe to our newsletter?",
            "Sign me up for the mailing list",
            "Keep me updated about new releases",
            "Receive marketing emails from this label",
            "Would you like to receive promotional offers?",
            "Get e-mail updates from this artist",
            "KEEP ME POSTED",
            "Recevoir la newsletter",
            "Je souhaite recevoir des offres par courriel",
            "Tenez-moi informé des nouveautés",
            "Restez informé : lettre d'information",
            "¿Quieres suscribirte a nuestro boletín?",
            "Recibir ofertas por correo electrónico",
            "Newsletter abonnieren und Angebote erhalten",
            "Halten Sie mich auf dem Laufenden",
            "Iscriviti alla newsletter",
            "Tienimi aggiornato sulle novità",
        ]
    )
    func declines(prompt: String) {
        #expect(AIDiggerOptInGuard.response(forPrompt: prompt) == .decline)
    }

    @Test(
        "Ordinary agent questions are not opt-ins",
        arguments: [
            "Add to wishlist?",
            "Add to your Bandcamp wishlist?",
            "Follow this artist?",
            "Subscribe to this artist?",
            "Like this track?",
            "Create a private playlist?",
            "Play next",
            "",
        ]
    )
    func notAnOptIn(prompt: String) {
        #expect(AIDiggerOptInGuard.response(forPrompt: prompt) == .notAnOptIn)
    }

    @Test("The guard has no way to accept")
    func neverAccepts() {
        #expect(AIDiggerOptInResponse.allCases == [.decline, .notAnOptIn])
    }
}
