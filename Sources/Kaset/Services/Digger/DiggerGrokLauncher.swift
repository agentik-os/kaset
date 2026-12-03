import AppKit
import DiggerKit
import Foundation

@MainActor
enum DiggerGrokLauncher {
    static var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: GrokHandoff.bundleIdentifier) != nil
    }

    static func contextText() -> String {
        DiggerToolbox.shared.context.handoffText()
    }

    static func openDigger() {
        let text = Self.contextText()
        Self.copy(text)
        let agentID = DiggerSettings.shared.effectiveGrokAgentID
        if let url = GrokHandoff.promptURL(agentID: agentID, text: text) ?? GrokHandoff.agentURL(agentID: agentID) {
            NSWorkspace.shared.open(url)
        }
    }

    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    static var kasetctlPath: String {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Helpers", isDirectory: true)
            .appendingPathComponent("kasetctl")
            .path
    }

    static var symlinkCommand: String {
        "mkdir -p ~/.local/bin && ln -sf '\(kasetctlPath)' ~/.local/bin/kasetctl"
    }
}
