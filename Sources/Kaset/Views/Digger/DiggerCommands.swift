import SwiftUI

struct DiggerCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button {
                DiggerPanelState.shared.toggle()
            } label: {
                Text(String(localized: "DIGGER"))
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
        }
    }
}
