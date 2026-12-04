import Foundation
import Testing

@Suite("Menu title localization")
struct MenuTitleLocalizationTests {
    private static let menuTitles = [
        "Pause", "Play", "Mute", "Unmute", "Shuffle On", "Shuffle Off",
        "Hide Lyrics", "Show Lyrics", "Switch to YouTube", "Switch to Music",
        "Repeat All", "Repeat One", "Repeat Off", "DIGGER",
        "Remove from Favorites", "Add to Favorites", "Start Radio", "Share", "Remove from Queue",
        "Remove from Library", "Add to Library", "Remove Dislike", "Dislike",
        "Play/Pause", "Next Track", "Previous Track", "Creating Playlist…", "Create Playlist…",
    ]

    @Test("Menu titles are catalog keys with a French translation")
    func menuTitlesAreTranslated() throws {
        let catalogURL = Self.resourcesDirectory.appendingPathComponent("Localizable.xcstrings")
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: Any])
        let french = try String(
            contentsOf: Self.resourcesDirectory.appendingPathComponent("fr.lproj/Localizable.strings"),
            encoding: .utf8
        )
        var problems: [String] = []
        for title in Self.menuTitles {
            if strings[title] == nil {
                problems.append("\(title): missing from the catalog")
            }
            if !french.contains("\"\(title)\" = ") {
                problems.append("\(title): missing from fr.lproj")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test("Every menu title resolves through the French bundle")
    func menuTitlesResolveInFrench() throws {
        let bundle = try #require(Bundle(path: Self.resourcesDirectory.appendingPathComponent("fr.lproj").path))
        let missing = "\u{0}missing"
        let unresolved = Self.menuTitles.filter {
            bundle.localizedString(forKey: $0, value: missing, table: "Localizable") == missing
        }
        #expect(unresolved.isEmpty, "Not resolved in fr.lproj: \(unresolved)")
    }

    @Test(
        "Menu titles show their French value",
        arguments: [
            ("Switch to YouTube", "Passer à YouTube"),
            ("Switch to Music", "Passer à YouTube Music"),
            ("Repeat All", "Tout répéter"),
            ("Add to Library", "Ajouter à la bibliothèque"),
            ("Next Track", "Piste suivante"),
        ]
    )
    func menuTitleFrenchValue(key: String, french: String) throws {
        let bundle = try #require(Bundle(path: Self.resourcesDirectory.appendingPathComponent("fr.lproj").path))
        #expect(bundle.localizedString(forKey: key, value: nil, table: "Localizable") == french)
    }

    @Test("Menu titles are not built from bare string literals")
    func noBareLiteralMenuTitles() throws {
        let patterns = try [
            Regex(#"Button\([^()]*\?\s*"[^"]+"\s*:\s*"[^"]+"\s*\)"#),
            Regex(#"NSMenuItem\(\s*title:\s*"[^"]+""#),
            Regex(#"title:\s*[A-Za-z.]+\s*\?\s*"[^"]+"\s*:\s*"[^"]+""#),
            Regex(#"Label\(\s*[A-Za-z.]+(?:\s*==\s*\.[A-Za-z]+)?\s*\?\s*"[^"]+"\s*:\s*"[^"]+""#),
        ]
        var problems: [String] = []
        for url in Self.appSources() {
            let text = try String(contentsOf: url, encoding: .utf8)
            for pattern in patterns {
                for match in text.matches(of: pattern) {
                    problems.append("\(url.lastPathComponent): \(text[match.range])")
                }
            }
        }
        #expect(problems.isEmpty, "Unlocalized menu titles:\n\(problems.joined(separator: "\n"))")
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var resourcesDirectory: URL {
        self.repositoryRoot.appendingPathComponent("Sources/Kaset/Resources")
    }

    private static func appSources() -> [URL] {
        let sources = self.repositoryRoot.appendingPathComponent("Sources/Kaset")
        guard let enumerator = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil) else {
            return []
        }
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    }
}
