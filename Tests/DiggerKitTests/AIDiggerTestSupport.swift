import Foundation
import Testing

enum AIDiggerTestFiles {
    static func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIDiggerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func madrid(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        var components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = try #require(TimeZone(identifier: "Europe/Madrid"))
        return try #require(components.date)
    }
}
