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

    @Test("Never runs more than four requests at once")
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
        #expect(peak <= 4)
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
        #expect(await limiter.currentLimit == 2)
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
        #expect(await limiter.currentLimit == 2)
        for _ in 0 ..< 3 {
            _ = try await limiter.perform(status: { $0 }) { 200 }
        }
        #expect(await limiter.currentLimit == 4)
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
}
