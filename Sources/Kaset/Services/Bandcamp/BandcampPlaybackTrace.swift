import Foundation

@MainActor
final class BandcampPlaybackTrace {
    static let environmentKey = "KASET_TRACE_BANDCAMP_PLAYBACK"

    let isEnabled: Bool
    private let clock = ContinuousClock()
    struct Measurement: Equatable {
        let trackID: String
        let cacheHit: Bool
        let elapsed: Duration
    }

    private struct Pending {
        let trackID: String
        let cacheHit: Bool
        let startedAt: ContinuousClock.Instant
    }

    private var pending: Pending?
    private(set) var lastMeasurement: Measurement?

    init(isEnabled: Bool = ProcessInfo.processInfo.environment[BandcampPlaybackTrace.environmentKey] == "1") {
        self.isEnabled = isEnabled
    }

    func begin(trackID: String, cacheHit: Bool) {
        guard self.isEnabled else { return }
        self.pending = Pending(trackID: trackID, cacheHit: cacheHit, startedAt: self.clock.now)
        DiagnosticsLogger.player.notice("Bandcamp trace: load track=\(trackID, privacy: .public) cacheHit=\(cacheHit)")
    }

    func firstAudio() {
        guard self.isEnabled, let pending else { return }
        self.pending = nil
        let elapsed = self.clock.now - pending.startedAt
        self.lastMeasurement = Measurement(trackID: pending.trackID, cacheHit: pending.cacheHit, elapsed: elapsed)
        let milliseconds = elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000
        DiagnosticsLogger.player.notice(
            "Bandcamp trace: first audio track=\(pending.trackID, privacy: .public) cacheHit=\(pending.cacheHit) ms=\(milliseconds)"
        )
    }
}
