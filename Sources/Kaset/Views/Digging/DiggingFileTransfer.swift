import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum DiggingFileTransfer {
    static func export(
        scope: DigExportScope,
        format: DigExportFormat,
        suggestedName: String,
        store: DiggingMemoryStore = .shared
    ) {
        let data: Data
        do {
            data = try store.exportData(scope: scope, format: format)
        } catch {
            UndoToastCenter.shared.showError(String(localized: "Couldn't export the digging memory."))
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format == .json ? .json : .commaSeparatedText]
        panel.nameFieldStringValue = "\(suggestedName).\(format.fileExtension)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            UndoToastCenter.shared.show(String(localized: "Exported \(url.lastPathComponent)"), systemImage: "square.and.arrow.up")
        } catch {
            UndoToastCenter.shared.showError(String(localized: "Couldn't export the digging memory."))
        }
    }

    static func chooseImportPreview(store: DiggingMemoryStore = .shared) -> DigImportPreview? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try store.importPreview(data)
        } catch {
            UndoToastCenter.shared.showError(error.localizedDescription)
            return nil
        }
    }

    static func importWithConfirmation(store: DiggingMemoryStore = .shared) {
        guard let preview = self.chooseImportPreview(store: store) else { return }
        guard preview.hasChanges else {
            UndoToastCenter.shared.show(String(localized: "Nothing new to import"), systemImage: "checkmark.circle")
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Import into your digging memory?")
        var summary = String(
            localized: "\(preview.newFinds) new finds, \(preview.updatedFinds) updated, \(preview.newCrates) new crates, \(preview.updatedCrates) updated crates. Nothing will be deleted."
        )
        if preview.mergedFinds > 0 {
            summary += " " + String(localized: "\(preview.mergedFinds) finds match ones you already have and will be merged into them.")
        }
        alert.informativeText = summary
        alert.addButton(withTitle: String(localized: "Import"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try store.applyImport(preview)
            UndoToastCenter.shared.show(String(localized: "Import complete"), systemImage: "square.and.arrow.down")
        } catch {
            UndoToastCenter.shared.showError(error.localizedDescription)
        }
    }

    static func confirmDelete(title: String, message: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        let delete = alert.addButton(withTitle: String(localized: "Delete"))
        delete.hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func revealInFinder(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        UndoToastCenter.shared.show(String(localized: "Copied"), systemImage: "doc.on.doc")
    }

    static func exportFileName(_ base: String) -> String {
        let day = Date().formatted(.iso8601.year().month().day())
        return "\(base)-\(day)"
    }
}
