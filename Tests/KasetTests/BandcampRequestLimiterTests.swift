import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite("Bandcamp request limiter")
struct BandcampRequestLimiterTests {
    private final class Counter: Sendable {
        let value = Mutex(0)

        func next() -> Int {
            self.value.withLock { value in
                value += 1
                return value
            }
        }
    }

    @Test("Never runs more than three requests at once")
    func concurrencyCap() async throws {
        let limiter = BandcampRequestLimiter(sleep: { _ in })
        try await withThrowingTaskGroup(of: Int.self) { group in
            for index in 0 ..< 16 {
                group.addTask {
                    try await limiter.perform(status: { _ in 200 }) {
                        try await Task.sleep(for: .milliseconds(20))
                        return index
                    }
                }
            }
            var results: [Int] = []
            for try await value in group {
                results.append(value)
            }
            #expect(results.sorted() == Array(0 ..< 16))
        }
        let peak = await limiter.peakActive
        #expect(peak <= 3)
        #expect(peak >= 2)
    }

    @Test("A 429 backs off, retries once and lowers concurrency")
    func throttleRetry() async throws {
        let attempts = Counter()
        let sleeps = Counter()
        let limiter = BandcampRequestLimiter(sleep: { _ in _ = sleeps.next() })
        let status = try await limiter.perform(status: { $0 }) {
            attempts.next() == 1 ? 429 : 200
        }
        #expect(status == 200)
        #expect(attempts.value.withLock { $0 } == 2)
        #expect(sleeps.value.withLock { $0 } == 1)
        #expect(await limiter.throttleCount == 1)
        #expect(await limiter.isThrottled)
        #expect(await limiter.currentLimit == 1)
    }

    private final class Sleeps: Sendable {
        let durations = Mutex<[Duration]>([])

        func record(_ duration: Duration) {
            self.durations.withLock { $0.append(duration) }
        }

        var longest: Duration {
            self.durations.withLock { $0.max() ?? .zero }
        }
    }

    @Test("Four throttled answers from one burst pause for the first backoff only")
    func burstPausesOnce() async throws {
        let attempts = Counter()
        let sleeps = Sleeps()
        var configuration = BandcampRequestLimiter.Configuration()
        configuration.maxConcurrent = 4
        let limiter = BandcampRequestLimiter(configuration: configuration, sleep: { sleeps.record($0) })
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0 ..< 4 {
                group.addTask {
                    try await limiter.perform(status: { $0 }) {
                        guard attempts.next() <= 4 else { return 200 }
                        try await Task.sleep(for: .milliseconds(50))
                        return 429
                    }
                }
            }
            for try await status in group {
                #expect(status == 200)
            }
        }
        #expect(await limiter.throttleCount == 4)
        #expect(sleeps.longest <= .seconds(10))
        #expect(await limiter.pauseRemaining <= .seconds(10))
        #expect(await limiter.isPaused)
    }

    @Test("A retry throttled again after the pause doubles the next pause")
    func retryEscalates() async throws {
        let limiter = BandcampRequestLimiter(sleep: { _ in })
        let status = try await limiter.perform(status: { $0 }) { 429 }
        #expect(status == 429)
        let remaining = await limiter.pauseRemaining
        #expect(remaining > .seconds(10))
        #expect(remaining <= .seconds(20))
    }

    @Test("A request that stays throttled returns its last answer after one retry")
    func throttleGivesUp() async throws {
        let attempts = Counter()
        let limiter = BandcampRequestLimiter(sleep: { _ in })
        let status = try await limiter.perform(status: { $0 }) {
            _ = attempts.next()
            return 503
        }
        #expect(status == 503)
        #expect(attempts.value.withLock { $0 } == 2)
    }

    @Test("Enough successes restore full concurrency")
    func recovery() async throws {
        var configuration = BandcampRequestLimiter.Configuration()
        configuration.successesToRecover = 3
        let attempts = Counter()
        let limiter = BandcampRequestLimiter(configuration: configuration, sleep: { _ in })
        _ = try await limiter.perform(status: { $0 }) { attempts.next() == 1 ? 429 : 200 }
        #expect(await limiter.currentLimit == 1)
        for _ in 0 ..< 3 {
            _ = try await limiter.perform(status: { $0 }) { 200 }
        }
        #expect(await limiter.currentLimit == 3)
        #expect(await !limiter.isThrottled)
    }

    @Test("A cancelled waiter leaves the queue")
    func cancellation() async throws {
        var configuration = BandcampRequestLimiter.Configuration()
        configuration.maxConcurrent = 1
        let limiter = BandcampRequestLimiter(configuration: configuration, sleep: { _ in })
        let blocker = Task {
            try await limiter.perform(status: { _ in 200 }) {
                try await Task.sleep(for: .milliseconds(200))
                return 1
            }
        }
        try await Task.sleep(for: .milliseconds(20))
        let waiter = Task {
            try await limiter.perform(status: { _ in 200 }) { 2 }
        }
        try await Task.sleep(for: .milliseconds(20))
        waiter.cancel()
        await #expect(throws: CancellationError.self) {
            try await waiter.value
        }
        #expect(try await blocker.value == 1)
        #expect(try await limiter.perform(status: { _ in 200 }) { 3 } == 3)
    }

    @Test("Background scans run one at a time and leave room for user requests")
    func backgroundLane() async throws {
        let limiter = BandcampRequestLimiter(sleep: { _ in })
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 6 {
                group.addTask {
                    try await BandcampRequestLimiter.$isBackground.withValue(true) {
                        _ = try await limiter.perform(status: { _ in 200 }) {
                            try await Task.sleep(for: .milliseconds(20))
                            return 0
                        }
                    }
                }
            }
            try await group.waitForAll()
        }
        let peak = await limiter.peakActive
        #expect(peak == 1)
    }
}
