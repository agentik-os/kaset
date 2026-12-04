import Foundation
import os

final class BandcampLaneRecorder: Sendable {
    struct Lane: Equatable, Sendable {
        let interactive: Bool
        let background: Bool
    }

    private let storage = OSAllocatedUnfairLock<[Lane]>(initialState: [])

    var lanes: [Lane] {
        self.storage.withLock { $0 }
    }

    func record(interactive: Bool, background: Bool) {
        self.storage.withLock { $0.append(Lane(interactive: interactive, background: background)) }
    }
}
