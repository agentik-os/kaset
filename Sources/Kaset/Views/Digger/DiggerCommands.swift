import SwiftUI

struct DiggerCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button {
                DiggerPanelState.shared.toggle()
            } label: {
                Text(verbatim: "DIGGER")
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
        }
    }
}
