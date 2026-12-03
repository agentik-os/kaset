import AppKit
import SwiftUI

@MainActor
enum KasetIconLibrary {
    private static let lucideNames: [String: String] = [
        "house": "house",
        "house.fill": "house",
        "globe": "compass",
        "magnifyingglass": "search",
        "chart.line.uptrend.xyaxis": "trending-up",
        "theatermask.and.paintbrush": "palette",
        "sparkles": "sparkles",
        "mic": "mic",
        "mic.fill": "mic",
        "heart": "heart",
        "heart.fill": "heart",
        "square.stack": "library",
        "square.stack.fill": "library",
        "clock.arrow.circlepath": "history",
        "rectangle.stack.badge.play": "tv",
        "rectangle.portrait.on.rectangle.portrait.angled": "clapperboard",
        "hand.thumbsup": "thumbs-up",
        "hand.thumbsup.fill": "thumbs-up",
        "clock": "clock",
        "list.and.film": "list-video",
        "record.circle": "disc-3",
        "bag": "shopping-bag",
        "person.2": "users",
        "person.3": "users-round",
        "wand.and.stars": "wand-sparkles",
        "bell.badge": "bell-dot",
        "binoculars": "binoculars",
        "heart.circle": "heart-handshake",
        "music.note": "music",
        "music.note.list": "list-music",
        "play.rectangle.fill": "square-play",
        "person": "user-round",
        "person.fill": "user-round",
        "radio": "radio",
        "square.grid.2x2": "layout-grid",
        "tray.full": "inbox",
        "square.stack.3d.up": "layers",
        "dot.radiowaves.up.forward": "radio-tower",
    ]

    private static let cache = NSCache<NSString, NSImage>()

    static func image(forSystemName name: String) -> NSImage? {
        guard let lucide = Self.lucideNames[name] else { return nil }
        if let cached = Self.cache.object(forKey: lucide as NSString) {
            return cached
        }
        guard let url = Self.url(for: lucide), let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 24, height: 24)
        Self.cache.setObject(image, forKey: lucide as NSString)
        return image
    }

    private static func url(for name: String) -> URL? {
        let file = "lucide-\(name)"
        for bundle in [PackageResourceLookup.bundle, Bundle.main].compactMap(\.self) {
            if let url = bundle.url(forResource: file, withExtension: "svg", subdirectory: "Lucide")
                ?? bundle.url(forResource: file, withExtension: "svg")
            {
                return url
            }
        }
        return nil
    }
}

struct KasetIcon: View {
    let systemName: String
    var size: CGFloat = 16

    var body: some View {
        if let image = KasetIconLibrary.image(forSystemName: self.systemName) {
            Image(nsImage: image)
                .resizable()
                .renderingMode(.template)
                .interpolation(.high)
                .frame(width: self.size, height: self.size)
        } else {
            Image(systemName: self.systemName)
                .font(.system(size: self.size * 0.82, weight: .regular))
                .frame(width: self.size, height: self.size)
        }
    }
}
