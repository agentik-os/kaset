import DiggerKit
import SwiftUI

struct DiggerGrokHandoffView: View {
    @State private var isInstalled = DiggerGrokLauncher.isInstalled
    @State private var copiedLabel: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !self.isInstalled {
                Label(String(localized: "Grok Bot isn't installed."), systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            }
            Button {
                DiggerGrokLauncher.openDigger()
                DiggerPanelState.shared.model.noteHandoff()
            } label: {
                Label(String(localized: "Open DIGGER in Grok Bot"), systemImage: "arrow.up.forward.app")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!self.isInstalled)

            HStack(spacing: 8) {
                Button(String(localized: "Copy context")) {
                    DiggerGrokLauncher.copy(DiggerGrokLauncher.contextText())
                    self.copiedLabel = String(localized: "Copy context")
                }
                Button(String(localized: "Copy DIGGER instructions")) {
                    DiggerGrokLauncher.copy(DiggerPrompts.grokInstructions)
                    self.copiedLabel = String(localized: "Copy DIGGER instructions")
                }
            }
            .controlSize(.small)

            if let copiedLabel {
                Text(verbatim: "✓ \(copiedLabel)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Text(String(localized: "Grok Bot asks you to confirm before it pre-fills DIGGER's message. Nothing is sent until you press Send there."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 12))
        .task {
            self.isInstalled = DiggerGrokLauncher.isInstalled
        }
    }
}
