import Foundation
import Testing

enum DiggerFixtures {
    static func data(_ name: String, extension fileExtension: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: fileExtension))
        return try Data(contentsOf: url)
    }

    static func text(_ name: String, extension fileExtension: String) throws -> String {
        try String(bytes: self.data(name, extension: fileExtension), encoding: .utf8) ?? ""
    }

    static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
