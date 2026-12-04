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

    static func confirmLike(_ target: DiggerLikeTarget, origin _: DiggerOrigin) async -> Bool {
        let previous = Self.queue
        let task = Task { @MainActor () -> Bool in
            _ = await previous?.value
            return await Self.presentLikeAlert(target)
        }
        Self.queue = task
        return await task.value
    }

    static func confirmFollow(name: String, origin _: DiggerOrigin) async -> Bool {
        let previous = Self.queue
        let task = Task { @MainActor () -> Bool in
            _ = await previous?.value
            return await Self.presentFollowAlert(name: name)
        }
        Self.queue = task
        return await task.value
    }

    static func likeMessage(_ target: DiggerLikeTarget) -> String {
        let subject = if let artist = target.artist, !artist.isEmpty {
            String(localized: "“\(target.title)” by \(artist)")
        } else {
            "“\(target.title)”"
        }
        guard target.writesAccount else {
            return String(localized: "\(subject). DIGGER asked to like it. Kaset saves it to Finds as liked.")
        }
        return switch target.source {
        case .bandcamp:
            String(localized: "\(subject). DIGGER asked to like it, which adds the release to your Bandcamp wishlist. Kaset never buys anything.")
        case .music:
            String(localized: "\(subject). DIGGER asked to like it in YouTube Music.")
        case .video:
            String(localized: "\(subject). DIGGER asked to like it on YouTube.")
        case .none:
            String(localized: "\(subject). DIGGER asked to like it. Kaset saves it to Finds as liked.")
        }
    }

    private static func presentLikeAlert(_ target: DiggerLikeTarget) async -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = String(localized: "Like what is playing?")
        alert.informativeText = Self.likeMessage(target)
        let like = alert.addButton(withTitle: String(localized: "Like"))
        let cancel = alert.addButton(withTitle: String(localized: "Cancel"))
        like.keyEquivalent = ""
        cancel.keyEquivalent = "\r"
        let response: NSApplication.ModalResponse = if let window = Self.sheetWindow() {
            await alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
        return response == .alertFirstButtonReturn
    }

    private static func presentFollowAlert(name: String) async -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = String(localized: "Follow on Bandcamp?")
        alert.informativeText = String(localized: "DIGGER asked to follow \(name) on Bandcamp. You can unfollow it from its page at any time.")
        let follow = alert.addButton(withTitle: String(localized: "Follow"))
        let cancel = alert.addButton(withTitle: String(localized: "Cancel"))
        follow.keyEquivalent = ""
        cancel.keyEquivalent = "\r"
        let response: NSApplication.ModalResponse = if let window = Self.sheetWindow() {
            await alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
        return response == .alertFirstButtonReturn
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
