import SwiftUI

struct PlayerBarCustomizationMenu<Control: PlayerBarCustomizableControl>: View {
    @Binding var hiddenControls: Set<Control>
    var onHide: (Control) -> Void = { _ in }

    var body: some View {
        Section(String(localized: "Show in Player Bar")) {
            ForEach(Control.allCases) { control in
                Toggle(control.displayName, isOn: self.visibilityBinding(for: control))
            }
        }

        Divider()

        Button(String(localized: "Show All Controls"), action: self.showAll)
            .disabled(self.hiddenControls.isEmpty)
    }

    func showAll() {
        withAnimation(AppAnimation.standard) {
            self.hiddenControls = []
        }
    }

    func visibilityBinding(for control: Control) -> Binding<Bool> {
        Binding(
            get: { !self.hiddenControls.contains(control) },
            set: { visible in
                if !visible {
                    self.onHide(control)
                }
                withAnimation(AppAnimation.standard) {
                    if visible {
                        self.hiddenControls.remove(control)
                    } else {
                        self.hiddenControls.insert(control)
                    }
                }
            }
        )
    }
}
