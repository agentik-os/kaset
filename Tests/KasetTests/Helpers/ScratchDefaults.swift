import Foundation
import Testing

final class ScratchDefaults {
    let defaults: UserDefaults
    private let suiteName: String

    init(prefix: String = "kaset-tests") throws {
        let suiteName = "\(prefix)-\(UUID().uuidString)"
        self.defaults = try #require(UserDefaults(suiteName: suiteName))
        self.suiteName = suiteName
    }

    deinit {
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }
}
