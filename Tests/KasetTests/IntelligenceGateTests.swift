import Foundation
import Testing
@testable import Kaset

@Suite("Intelligence gate")
struct IntelligenceGateTests {
    @Test("Available AI shows the control in every mode", arguments: [true, false])
    func availableShows(hideWhenUnavailable: Bool) {
        #expect(IntelligenceGate.resolve(isAvailable: true, isDisabledByUser: false, hideWhenUnavailable: hideWhenUnavailable) == .available)
    }

    @Test("AI turned off by the user hides the control even when dimming is requested", arguments: [true, false])
    func disabledByUserHides(hideWhenUnavailable: Bool) {
        #expect(IntelligenceGate.resolve(isAvailable: false, isDisabledByUser: true, hideWhenUnavailable: hideWhenUnavailable) == .hidden)
    }

    @Test("An unavailable model dims the control when asked to stay visible")
    func unavailableModelDims() {
        #expect(IntelligenceGate.resolve(isAvailable: false, isDisabledByUser: false, hideWhenUnavailable: false) == .disabled)
    }

    @Test("An unavailable model hides the control by default")
    func unavailableModelHidesByDefault() {
        #expect(IntelligenceGate.resolve(isAvailable: false, isDisabledByUser: false, hideWhenUnavailable: true) == .hidden)
    }
}

@Suite("AI copy resolves in French")
struct AICopyFrenchTests {
    private static var frenchBundle: Bundle? {
        let resources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Kaset/Resources/fr.lproj")
        return Bundle(path: resources.path)
    }

    @Test(
        "AI error and queue summary keys have French values",
        arguments: [
            ("AI unavailable: %@", "IA indisponible : %@"),
            ("Choose an AI provider in Settings.", "Choisissez un fournisseur d'IA dans les Réglages."),
            (
                "AI wasn't available for a fuller queue analysis, so here's a quick summary:",
                "L'IA n'était pas disponible pour une analyse plus complète de la file d'attente ; voici un résumé rapide :"
            ),
            ("The on-device AI model is currently unavailable.", "Le modèle d'IA local est actuellement indisponible."),
        ]
    )
    func frenchValue(key: String, french: String) throws {
        let bundle = try #require(Self.frenchBundle)
        #expect(bundle.localizedString(forKey: key, value: nil, table: "Localizable") == french)
    }
}
