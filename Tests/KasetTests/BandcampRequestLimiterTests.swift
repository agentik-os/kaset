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

    @Test("An interactive request skips a background pause and is not retried on 429")
    func interactiveSkipsPause() async throws {
        let attempts = Counter()
        let sleeps = Sleeps()
        let limiter = BandcampRequestLimiter(sleep: { sleeps.record($0) })
        _ = try await limiter.perform(status: { $0 }, { 429 })
        #expect(await limiter.isPaused)
        let before = sleeps.durations.withLock { $0.count }
        let status = try await BandcampRequestLimiter.$isInteractive.withValue(true) {
            try await limiter.perform(status: { $0 }, {
                attempts.next() == 1 ? 429 : 200
            })
        }
        #expect(status == 429)
        #expect(attempts.value.withLock { $0 } == 1)
        #expect(sleeps.durations.withLock { $0.count } == before)
    }

    @Test("An interactive request gets the reserved slot when the pool is full")
    func interactiveReservedSlot() async throws {
        let limiter = BandcampRequestLimiter(sleep: { _ in })
        let gate = AsyncGate()
        let blockers = (0 ..< 3).map { _ in
            Task {
                try await limiter.perform(status: { _ in 200 }, {
                    await gate.wait()
                    return 0
                })
            }
        }
        for _ in 0 ..< 100 where await limiter.peakActive < 3 {
            try await Task.sleep(for: .milliseconds(5))
        }
        let value = try await BandcampRequestLimiter.$isInteractive.withValue(true) {
            try await limiter.perform(status: { _ in 200 }, { 7 })
        }
        #expect(value == 7)
        #expect(await limiter.peakActive == 4)
        await gate.open()
        for blocker in blockers {
            _ = try await blocker.value
        }
    }

    @Test("Background requests wait while a user request is pending")
    func backgroundPausesForInteractive() async throws {
        let limiter = BandcampRequestLimiter(sleep: { _ in })
        let gate = AsyncGate()
        let order = Mutex<[String]>([])
        let interactive = Task {
            try await BandcampRequestLimiter.$isInteractive.withValue(true) {
                try await limiter.perform(status: { _ in 200 }, {
                    await gate.wait()
                    order.withLock { $0.append("interactive") }
                    return 0
                })
            }
        }
        for _ in 0 ..< 100 where await limiter.interactiveDemand == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        let background = Task {
            try await BandcampRequestLimiter.$isBackground.withValue(true) {
                try await limiter.perform(status: { _ in 200 }, {
                    order.withLock { $0.append("background") }
                    return 0
                })
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(order.withLock { $0 }.isEmpty)
        await gate.open()
        _ = try await interactive.value
        _ = try await background.value
        #expect(order.withLock { $0 } == ["interactive", "background"])
    }

    @Test("A play request goes ahead of four queued For you requests and does not sleep through a 60 s pause")
    func playBeatsQueuedScansDuringPause() async throws {
        let sleeps = Sleeps()
        let gate = AsyncGate()
        var configuration = BandcampRequestLimiter.Configuration()
        configuration.initialBackoff = .seconds(60)
        let limiter = BandcampRequestLimiter(configuration: configuration, sleep: { duration in
            sleeps.record(duration)
            await gate.wait()
        })
        let attempts = Counter()
        let order = Mutex<[String]>([])
        let throttled = Task {
            try await limiter.perform(status: { $0 }, {
                attempts.next() == 1 ? 429 : 200
            })
        }
        for _ in 0 ..< 200 where sleeps.durations.withLock({ $0.isEmpty }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await limiter.isPaused)
        let sleepsBefore = sleeps.durations.withLock { $0.count }
        let scans = (0 ..< 4).map { index in
            Task {
                try await limiter.perform(status: { _ in 200 }, {
                    order.withLock { $0.append("scan-\(index)") }
                    return 200
                })
            }
        }
        try await Task.sleep(for: .milliseconds(20))
        let status = try await BandcampRequestLimiter.$isInteractive.withValue(true) {
            try await limiter.perform(status: { _ in 200 }, {
                order.withLock { $0.append("play") }
                return 200
            })
        }
        #expect(status == 200)
        #expect(order.withLock { $0 } == ["play"])
        #expect(sleeps.durations.withLock { $0.count } == sleepsBefore)
        #expect(sleeps.longest > .seconds(59))
        await gate.open()
        _ = try await throttled.value
        for scan in scans {
            _ = try await scan.value
        }
        #expect(order.withLock { $0 }.count == 5)
    }
}
