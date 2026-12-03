import AppKit
import Foundation

@MainActor
enum DiggerConfirmation {
    private static var queue: Task<Bool, Never>?

    static func confirmWishlist(title: String, artist: String, origin _: DiggerOrigin) async -> Bool {
        let previous = Self.queue
        let task = Task { @MainActor () -> Bool in
            _ = await previous?.value
            return await Self.presentWishlistAlert(title: title, artist: artist)
        }
        Self.queue = task
        return await task.value
    }

    private static func presentWishlistAlert(title: String, artist: String) async -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = String(localized: "Add to your Bandcamp wishlist?")
        alert.informativeText = String(localized: "“\(title)” by \(artist). DIGGER asked to add it. Kaset never buys anything.")
        let add = alert.addButton(withTitle: String(localized: "Add to Wishlist"))
        let cancel = alert.addButton(withTitle: String(localized: "Cancel"))
        add.keyEquivalent = ""
        cancel.keyEquivalent = "\r"
        let response: NSApplication.ModalResponse = if let window = Self.sheetWindow() {
            await alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
        return response == .alertFirstButtonReturn
    }

    private static func sheetWindow() -> NSWindow? {
        let candidates = [NSApp.mainWindow].compactMap(\.self) + NSApp.windows
        return candidates.first { window in
            window.isVisible
                && window.canBecomeMain
                && window.attachedSheet == nil
                && !AccessibilityID.isAuxiliaryPlayerWindowIdentifier(window.identifier?.rawValue)
        }
    }
}
