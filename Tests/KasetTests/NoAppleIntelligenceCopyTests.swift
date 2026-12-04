import Foundation
import Testing

@Suite("No Siri or Apple Intelligence copy")
struct NoAppleIntelligenceCopyTests {
    private static let bannedTerms = ["Siri", "Apple Intelligence"]

    @Test("The string catalog has no Siri or Apple Intelligence key or value")
    func catalogIsClean() throws {
        let catalogURL = Self.resourcesDirectory.appendingPathComponent("Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: Any])
        var problems: [String] = []
        for (key, entry) in strings {
            if let term = Self.bannedTerm(in: key) {
                problems.append("key \"\(key)\" contains \(term)")
            }
            for value in Self.values(in: entry) {
                if let term = Self.bannedTerm(in: value) {
                    problems.append("\"\(key)\" translation \"\(value)\" contains \(term)")
                }
            }
        }
        #expect(problems.isEmpty, "Banned copy in the catalog:\n\(problems.sorted().joined(separator: "\n"))")
    }

    @Test("No .lproj mirror ships Siri or Apple Intelligence copy")
    func lprojMirrorsAreClean() throws {
        let directories = try FileManager.default
            .contentsOfDirectory(at: Self.resourcesDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "lproj" }
        #expect(!directories.isEmpty)
        var problems: [String] = []
        for directory in directories {
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            for file in files where file.pathExtension == "strings" {
                let text = try String(contentsOf: file, encoding: .utf8)
                for (index, line) in text.components(separatedBy: .newlines).enumerated() {
                    if let term = Self.bannedTerm(in: line) {
                        problems.append("\(directory.lastPathComponent)/\(file.lastPathComponent):\(index + 1) contains \(term)")
                    }
                }
            }
        }
        #expect(problems.isEmpty, "Banned copy in .lproj mirrors:\n\(problems.sorted().joined(separator: "\n"))")
    }

    @Test("No App Shortcuts phrase table ships")
    func noAppShortcutsCatalog() {
        let catalog = Self.resourcesDirectory.appendingPathComponent("AppShortcuts.xcstrings")
        #expect(!FileManager.default.fileExists(atPath: catalog.path))
    }

    @Test("App sources declare no Siri phrases and no Siri or Apple Intelligence literals")
    func sourcesAreClean() throws {
        let literalPattern = try Regex(#""(?:[^"\\]|\\.)*""#)
        var problems: [String] = []
        for url in Self.appSources() {
            let text = try String(contentsOf: url, encoding: .utf8)
            let name = url.lastPathComponent
            if text.contains(": AppShortcutsProvider") || text.contains(", AppShortcutsProvider") {
                problems.append("\(name) declares an AppShortcutsProvider")
            }
            for (index, line) in text.components(separatedBy: .newlines).enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") || trimmed.contains("logger.") || trimmed.contains("Logger(") {
                    continue
                }
                for match in line.matches(of: literalPattern) {
                    let literal = String(line[match.range])
                    if let term = Self.bannedTerm(in: literal) {
                        problems.append("\(name):\(index + 1) literal \(literal) contains \(term)")
                    }
                }
            }
        }
        #expect(problems.isEmpty, "Banned copy in sources:\n\(problems.sorted().joined(separator: "\n"))")
    }

    @Test("User docs promise no Siri phrases", arguments: ["README.md", "docs/shortcuts.md", "docs/applescript.md"])
    func userDocsPromiseNoSiri(path: String) throws {
        let raw = try String(contentsOf: Self.repositoryRoot.appendingPathComponent(path), encoding: .utf8)
        let text = try raw.replacing(Regex(#"\]\([^)]*\)"#), with: "]")
        let deletedPhrases = ["Siri", "\"Play music in Kaset\"", "\"Pause Kaset\"", "\"What's playing in Kaset\""]
        let found = deletedPhrases.filter { text.localizedCaseInsensitiveContains($0) }
        #expect(found.isEmpty, "\(path) still mentions \(found)")
    }

    private static func bannedTerm(in text: String) -> String? {
        self.bannedTerms.first { text.localizedCaseInsensitiveContains($0) }
    }

    private static func values(in entry: Any) -> [String] {
        var found: [String] = []
        if let dictionary = entry as? [String: Any] {
            if let value = dictionary["value"] as? String {
                found.append(value)
            }
            if let values = dictionary["values"] as? [String] {
                found.append(contentsOf: values)
            }
            for child in dictionary.values {
                found.append(contentsOf: self.values(in: child))
            }
        } else if let array = entry as? [Any] {
            for child in array {
                found.append(contentsOf: self.values(in: child))
            }
        }
        return found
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
