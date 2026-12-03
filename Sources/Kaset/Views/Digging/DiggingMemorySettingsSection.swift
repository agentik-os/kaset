import SwiftUI

struct DiggingMemorySettingsSection: View {
    @State private var store = DiggingMemoryStore.shared
    @AppStorage(DiggingMemorySettings.revisitDaysKey) private var revisitDays = DiggingMemorySettings.defaultRevisitDays
    @AppStorage(DiggingMemorySettings.agentReadKey) private var agentCanRead = true
    @AppStorage(DiggingMemorySettings.agentNotesKey) private var agentCanReadNotes = false
    @AppStorage(DiggingMemorySettings.agentSuggestKey) private var agentCanSuggest = true

    var body: some View {
        Section {
            LabeledContent(String(localized: "Saved in")) {
                HStack {
                    Text(self.store.fileURL.lastPathComponent)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Button(String(localized: "Reveal in Finder")) {
                        DiggingFileTransfer.revealInFinder(self.store.fileURL)
                    }
                }
            }
            LabeledContent(String(localized: "Contents")) {
                Text(String(localized: "\(self.store.finds.count) finds · \(self.store.crates.count) crates"))
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button(String(localized: "Export all…")) {
                    DiggingFileTransfer.export(scope: .all, format: .json, suggestedName: DiggingFileTransfer.exportFileName("digging-memory"))
                }
                Button(String(localized: "Import…")) {
                    DiggingFileTransfer.importWithConfirmation()
                }
            }
            Stepper(value: self.$revisitDays, in: 1 ... 90) {
                Text(String(localized: "Default revisit delay: \(self.revisitDays) days"))
            }
            Toggle(String(localized: "Let DIGGER read my digging memory"), isOn: self.$agentCanRead)
            Toggle(String(localized: "Share my private notes (why) with DIGGER"), isOn: self.$agentCanReadNotes)
                .disabled(!self.agentCanRead)
            Toggle(String(localized: "Let DIGGER add suggestions"), isOn: self.$agentCanSuggest)
                .disabled(!self.agentCanRead)
        } header: {
            Text(String(localized: "Digging memory"))
        } footer: {
            Text(String(localized: "Finds and crates stay on this Mac. To move them to another Mac, export here and import there. DIGGER suggestions are marked and never change your likes, verdicts or purchases."))
        }
    }
}
