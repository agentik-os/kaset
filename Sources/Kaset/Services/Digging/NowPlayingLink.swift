import AppKit
import Foundation

enum NowPlayingLink {
    static func music(videoId: String) -> URL? {
        var components = URLComponents(string: "https://music.youtube.com/watch")
        components?.queryItems = [URLQueryItem(name: "v", value: videoId)]
        return components?.url
    }

    static func youtube(videoId: String) -> URL? {
        var components = URLComponents(string: "https://www.youtube.com/watch")
        components?.queryItems = [URLQueryItem(name: "v", value: videoId)]
        return components?.url
    }

    @MainActor
    static func copy(_ url: URL?) {
        guard let url else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(url.absoluteString, forType: .string)
        HapticService.toggle()
        UndoToastCenter.shared.show(
            UndoToastCenter.Toast(
                message: String(localized: "Link copied"),
                systemImage: "link",
                duration: .seconds(2)
            )
        )
    }
}
