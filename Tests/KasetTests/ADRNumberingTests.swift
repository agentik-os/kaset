import Foundation
import Testing

@Suite("ADR numbering")
struct ADRNumberingTests {
    private struct ADRFile {
        let number: String
        let name: String
        let url: URL
    }

    private struct RegistryRow {
        let number: String
        let linkedFile: String?
        let status: String
    }

    private static let upstreamDuplicateNumbers: Set = ["0033"]
    private static let firstForkNumber = 55
    private static let nextFreeForkNumber = 74

    @Test("Every ADR file has a unique four-digit number")
    func numbersAreUnique() throws {
        let files = try Self.adrFiles()
        #expect(!files.isEmpty)

        let grouped = Dictionary(grouping: files, by: \.number)
        let duplicates = grouped
            .filter { $0.value.count > 1 && !Self.upstreamDuplicateNumbers.contains($0.key) }
            .map { "\($0.key): \($0.value.map(\.name).sorted().joined(separator: ", "))" }
            .sorted()
        #expect(duplicates.isEmpty, "Duplicate ADR numbers:\n\(duplicates.joined(separator: "\n"))")
    }

    @Test("ADR file names follow NNNN-slug.md")
    func fileNamesFollowPattern() throws {
        let names = try FileManager.default
            .contentsOfDirectory(atPath: Self.adrDirectory.path)
            .filter { $0.hasSuffix(".md") && $0 != "README.md" }
        let pattern = try Regex("^[0-9]{4}-[a-z0-9-]+\\.md$")
        let invalid = names.filter { $0.wholeMatch(of: pattern) == nil }.sorted()
        #expect(invalid.isEmpty, "Invalid ADR file names: \(invalid)")
    }

    @Test("Fork ADR headings carry their file number")
    func forkHeadingsMatchFileNumber() throws {
        var problems: [String] = []
        for file in try Self.adrFiles() where Self.isForkNumber(file.number) {
            let text = try String(contentsOf: file.url, encoding: .utf8)
            let heading = text.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
            if !heading.hasPrefix("# ADR-\(file.number):") {
                problems.append("\(file.name): \(heading)")
            }
        }
        #expect(problems.isEmpty, "Headings out of step:\n\(problems.joined(separator: "\n"))")
    }

    @Test("The fork registry lists every fork ADR and only reserves free numbers")
    func forkRegistryMatchesFiles() throws {
        let rows = try Self.registryRows()
        #expect(!rows.isEmpty)
        let files = try Self.adrFiles()
        let fileNames = Set(files.map(\.name))
        let rowsByNumber = Dictionary(grouping: rows, by: \.number)
        var problems: [String] = []

        for (number, group) in rowsByNumber where group.count > 1 {
            problems.append("\(number): listed \(group.count) times")
        }

        for file in files where Self.isForkNumber(file.number) {
            guard let row = rowsByNumber[file.number]?.first else {
                problems.append("\(file.name): missing from the fork registry")
                continue
            }
            if row.linkedFile != file.name {
                problems.append("\(file.number): registry links \(row.linkedFile ?? "nothing"), file is \(file.name)")
            }
            if row.status == "Reserved" {
                problems.append("\(file.number): file exists but the registry still says Reserved")
            }
        }

        for row in rows {
            if let linked = row.linkedFile, !fileNames.contains(linked) {
                problems.append("\(row.number): registry links missing file \(linked)")
            }
            if row.status == "Reserved", row.linkedFile != nil {
                problems.append("\(row.number): a reserved row must not link a file")
            }
            if let value = Int(row.number), value >= Self.nextFreeForkNumber {
                problems.append("\(row.number): at or past the next free number; update nextFreeForkNumber")
            }
        }

        #expect(problems.isEmpty, "Registry problems:\n\(problems.joined(separator: "\n"))")
    }

    @Test("Links to ADR files resolve and their labels match the file number")
    func adrLinksResolve() throws {
        let fileNames = try Set(Self.adrFiles().map(\.name))
        let linkPattern = try Regex("\\[([^\\]]*)\\]\\((?:[./]*docs/adr/|[./]*adr/)?([0-9]{4}-[a-z0-9-]+\\.md)\\)")
        let labelPattern = try Regex("ADR[- ]([0-9]{4})")
        var problems: [String] = []

        for url in try Self.documentsToScan() {
            let text = try String(contentsOf: url, encoding: .utf8)
            let relative = url.path.replacingOccurrences(of: Self.repositoryRoot.path + "/", with: "")
            for match in text.matches(of: linkPattern) {
                guard let label = match.output[1].substring.map(String.init),
                      let target = match.output[2].substring.map(String.init)
                else { continue }
                if !fileNames.contains(target) {
                    problems.append("\(relative): links missing \(target)")
                    continue
                }
                if let labelMatch = label.firstMatch(of: labelPattern),
                   let labelNumber = labelMatch.output[1].substring.map(String.init),
                   !target.hasPrefix(labelNumber + "-")
                {
                    problems.append("\(relative): label \(label) points at \(target)")
                }
            }
        }

        #expect(problems.isEmpty, "Broken ADR links:\n\(problems.joined(separator: "\n"))")
    }

    @Test("ADR numbers named in docs and sources exist or are reserved")
    func mentionedNumbersExist() throws {
        let known = try Set(Self.adrFiles().map(\.number))
            .union(Self.registryRows().filter { $0.status == "Reserved" }.map(\.number))
        let mentionPattern = try Regex("ADR-([0-9]{4})")
        var problems: [String] = []

        for url in try Self.documentsToScan() + Self.swiftSources() {
            let text = try String(contentsOf: url, encoding: .utf8)
            let relative = url.path.replacingOccurrences(of: Self.repositoryRoot.path + "/", with: "")
            for match in text.matches(of: mentionPattern) {
                guard let number = match.output[1].substring.map(String.init) else { continue }
                if !known.contains(number) {
                    problems.append("\(relative): ADR-\(number)")
                }
            }
        }

        #expect(problems.isEmpty, "Unknown ADR numbers:\n\(problems.joined(separator: "\n"))")
    }

    private static func isForkNumber(_ number: String) -> Bool {
        guard let value = Int(number) else { return false }
        return value >= self.firstForkNumber
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var adrDirectory: URL {
        self.repositoryRoot.appendingPathComponent("docs/adr")
    }

    private static func adrFiles() throws -> [ADRFile] {
        try FileManager.default
            .contentsOfDirectory(at: self.adrDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" && $0.lastPathComponent != "README.md" }
            .map { ADRFile(number: String($0.lastPathComponent.prefix(4)), name: $0.lastPathComponent, url: $0) }
    }

    private static func registryRows() throws -> [RegistryRow] {
        let readme = try String(contentsOf: self.adrDirectory.appendingPathComponent("README.md"), encoding: .utf8)
        guard let start = readme.range(of: "## Agentik fork registry") else { return [] }
        let section = readme[start.upperBound...]
        let rowPattern = try Regex("^\\| (?:\\[([0-9]{4})\\]\\(([^)]+)\\)|([0-9]{4})) \\|[^|]*\\| ([A-Za-z]+) \\|$")
        var rows: [RegistryRow] = []
        for line in section.split(separator: "\n") {
            guard let match = String(line).wholeMatch(of: rowPattern) else { continue }
            let linkedNumber = match.output[1].substring.map(String.init)
            let plainNumber = match.output[3].substring.map(String.init)
            guard let number = linkedNumber ?? plainNumber,
                  let status = match.output[4].substring.map(String.init)
            else { continue }
            rows.append(RegistryRow(
                number: number,
                linkedFile: match.output[2].substring.map(String.init),
                status: status
            ))
        }
        return rows
    }

    private static func documentsToScan() throws -> [URL] {
        let root = self.repositoryRoot
        var urls = [
            root.appendingPathComponent("AGENTS.md"),
            root.appendingPathComponent("CONTRIBUTING.md"),
        ].filter { FileManager.default.fileExists(atPath: $0.path) }
        let docs = root.appendingPathComponent("docs")
        let plans = docs.appendingPathComponent("plans").path
        if let enumerator = FileManager.default.enumerator(at: docs, includingPropertiesForKeys: nil) {
            for case let url as URL in enumerator where url.pathExtension == "md" && !url.path.hasPrefix(plans) {
                urls.append(url)
            }
        }
        return urls
    }

    private static func swiftSources() throws -> [URL] {
        let sources = self.repositoryRoot.appendingPathComponent("Sources")
        guard let enumerator = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil) else {
            return []
        }
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    }
}
