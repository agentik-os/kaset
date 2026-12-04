import SwiftUI

enum IntelligenceGate: Equatable {
    case available
    case hidden
    case disabled

    static func resolve(isAvailable: Bool, isDisabledByUser: Bool, hideWhenUnavailable: Bool) -> IntelligenceGate {
        if isAvailable {
            return .available
        }
        if isDisabledByUser || hideWhenUnavailable {
            return .hidden
        }
        return .disabled
    }
}

@available(macOS 26.0, *)
struct RequiresIntelligenceModifier: ViewModifier {
    let hideWhenUnavailable: Bool

    let unavailableMessage: String

    let showSparkleOverlay: Bool

    private var gate: IntelligenceGate {
        let service = AIProviderService.shared
        return IntelligenceGate.resolve(
            isAvailable: service.isAvailable,
            isDisabledByUser: !service.settings.featuresEnabled,
            hideWhenUnavailable: self.hideWhenUnavailable
        )
    }

    func body(content: Content) -> some View {
        let gate = self.gate
        let isAvailable = gate == .available

        Group {
            if gate == .hidden {
                EmptyView()
            } else {
                content
                    .disabled(!isAvailable)
                    .opacity(isAvailable ? 1.0 : 0.4)
                    .overlay(alignment: .topTrailing) {
                        if self.showSparkleOverlay, isAvailable {
                            Image(systemName: "sparkle")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.purple)
                                .offset(x: 2, y: -2)
                        }
                    }
                    .help(isAvailable ? "" : self.unavailableMessage)
                    .animation(.easeInOut(duration: 0.2), value: isAvailable)
            }
        }
    }
}

@available(macOS 26.0, *)
extension View {
    func requiresIntelligence(
        hideWhenUnavailable: Bool = true,
        message: String = String(localized: "Choose an AI provider in Settings."),
        showSparkle: Bool = false
    ) -> some View {
        modifier(RequiresIntelligenceModifier(
            hideWhenUnavailable: hideWhenUnavailable,
            unavailableMessage: message,
            showSparkleOverlay: showSparkle
        ))
    }
}

extension Notification.Name {
    static let intelligenceAvailabilityChanged = Notification.Name("intelligenceAvailabilityChanged")
}
