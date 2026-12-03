import Foundation

public enum AIDiggerOptInResponse: String, Codable, Sendable, CaseIterable {
    case decline
    case notAnOptIn = "not_an_opt_in"
}

public enum AIDiggerOptInGuard {
    public static let phrases: [String] = [
        "newsletter",
        "newsletters",
        "mailing list",
        "email",
        "emails",
        "e mail",
        "e mails",
        "marketing",
        "promotional",
        "promotions",
        "special offers",
        "offers and",
        "keep me updated",
        "keep me posted",
        "keep me informed",
        "stay updated",
        "stay in touch",
        "news and updates",
        "updates by",
        "subscribe to our",
        "sign up for updates",
        "opt in",
        "lettre d information",
        "infolettre",
        "courriel",
        "courriels",
        "adresse mail",
        "offres",
        "promotionnelles",
        "actualites par",
        "tenez moi informe",
        "me tenir informe",
        "rester informe",
        "recevoir les actualites",
        "j accepte de recevoir",
        "boletin",
        "boletines",
        "correo",
        "correos",
        "ofertas",
        "promociones",
        "mantenerme informado",
        "mantente informado",
        "recibir noticias",
        "suscribete",
        "comunicaciones comerciales",
        "werbung",
        "angebote",
        "auf dem laufenden",
        "informiert bleiben",
        "rundbrief",
        "posta elettronica",
        "offerte",
        "promozioni",
        "tienimi aggiornato",
        "tenermi aggiornato",
        "rimani aggiornato",
        "restare aggiornato",
        "comunicazioni commerciali",
        "iscriviti alla",
    ]

    public static func response(forPrompt prompt: String) -> AIDiggerOptInResponse {
        let normalized = " \(AIDiggerBlocklist.normalize(prompt)) "
        let isOptIn = Self.phrases.contains { phrase in
            normalized.contains(" \(AIDiggerBlocklist.normalize(phrase)) ")
        }
        return isOptIn ? .decline : .notAnOptIn
    }
}
