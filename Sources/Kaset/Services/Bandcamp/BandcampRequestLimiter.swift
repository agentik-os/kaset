import Foundation

actor BandcampRequestLimiter {
    struct Configuration: Sendable {
        var maxConcurrent = 3
        var throttledConcurrent = 1
        var backgroundConcurrent = 1
        var backgroundSpacing: Duration = .milliseconds(450)
        var initialBackoff: Duration = .seconds(10)
        var maxBackoff: Duration = .seconds(60)
        var retries = 1
        var successesToRecover = 20
    }

    static let shared = BandcampRequestLimiter()

    @TaskLocal static var isBackground = false

    static func isThrottleStatus(_ status: Int) -> Bool {
        status == 429 || status == 503
    }

    private let configuration: Configuration
    private let sleep: @Sendable (Duration) async throws -> Void
    private let clock = ContinuousClock()
    private var active = 0
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Void, any Error>)] = []
    private var backgroundActive = 0
    private var backgroundWaiters: [(id: UUID, continuation: CheckedContinuation<Void, any Error>)] = []
    private var lastBackgroundStart: ContinuousClock.Instant?
    private var resumeAt: ContinuousClock.Instant?
    private var pauseStartedAt: ContinuousClock.Instant?
    private var backoff: Duration
    private var isReduced = false
    private var successStreak = 0
    private(set) var peakActive = 0
    private(set) var throttleCount = 0

    init(
        configuration: Configuration = Configuration(),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.configuration = configuration
        self.sleep = sleep
        self.backoff = configuration.initialBackoff
    }

    var isThrottled: Bool {
        self.isPaused || self.isReduced
    }

    var isPaused: Bool {
        guard let resumeAt else { return false }
        return resumeAt > self.clock.now
    }

    var pauseRemaining: Duration {
        guard let resumeAt else { return .zero }
        return max(.zero, resumeAt - self.clock.now)
    }

    var currentLimit: Int {
        self.isReduced ? max(1, self.configuration.throttledConcurrent) : max(1, self.configuration.maxConcurrent)
    }

    func perform<Response: Sendable>(
        status: @Sendable (Response) -> Int,
        _ operation: @Sendable () async throws -> Response
    ) async throws -> Response {
        var attempt = 0
        let background = Self.isBackground
        while true {
            if background {
                try await self.acquireBackground()
            }
            do {
                try await self.acquire()
            } catch {
                if background {
                    self.releaseBackground()
                }
                throw error
            }
            let result: Response
            let startedAt: ContinuousClock.Instant
            do {
                try await self.waitIfPaused()
                startedAt = self.clock.now
                result = try await operation()
            } catch {
                self.release()
                if background {
                    self.releaseBackground()
                }
                throw error
            }
            self.release()
            if background {
                self.releaseBackground()
            }
            guard Self.isThrottleStatus(status(result)) else {
                self.noteSuccess()
                return result
            }
            self.noteThrottled(startedAt: startedAt)
            guard attempt < self.configuration.retries else { return result }
            attempt += 1
        }
    }

    func perform(_ operation: @Sendable () async throws -> (Data, URLResponse)) async throws -> (Data, URLResponse) {
        try await self.perform(status: { ($0.1 as? HTTPURLResponse)?.statusCode ?? 200 }, operation)
    }

    private func acquire() async throws {
        try Task.checkCancellation()
        if self.active < self.currentLimit {
            self.active += 1
            self.peakActive = max(self.peakActive, self.active)
            return
        }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                self.waiters.append((id, continuation))
            }
        } onCancel: {
            Task {
                await self.cancelWaiter(id)
            }
        }
    }

    private func acquireBackground() async throws {
        try Task.checkCancellation()
        if self.backgroundActive >= max(1, self.configuration.backgroundConcurrent) {
            let id = UUID()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                    self.backgroundWaiters.append((id, continuation))
                }
            } onCancel: {
                Task {
                    await self.cancelBackgroundWaiter(id)
                }
            }
        } else {
            self.backgroundActive += 1
        }
        if let last = self.lastBackgroundStart {
            let wait = self.configuration.backgroundSpacing - (self.clock.now - last)
            if wait > .zero {
                try await self.sleep(wait)
            }
        }
        self.lastBackgroundStart = self.clock.now
    }

    private func releaseBackground() {
        if !self.backgroundWaiters.isEmpty {
            let next = self.backgroundWaiters.removeFirst()
            next.continuation.resume()
            return
        }
        self.backgroundActive = max(0, self.backgroundActive - 1)
    }

    private func cancelBackgroundWaiter(_ id: UUID) {
        guard let index = self.backgroundWaiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = self.backgroundWaiters.remove(at: index)
        waiter.continuation.resume(throwing: CancellationError())
    }

    private func cancelWaiter(_ id: UUID) {
        guard let index = self.waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = self.waiters.remove(at: index)
        waiter.continuation.resume(throwing: CancellationError())
    }

    private func release() {
        if self.active <= self.currentLimit, !self.waiters.isEmpty {
            let next = self.waiters.removeFirst()
            next.continuation.resume()
            return
        }
        self.active = max(0, self.active - 1)
        self.drain()
    }

    private func drain() {
        while self.active < self.currentLimit, !self.waiters.isEmpty {
            let next = self.waiters.removeFirst()
            self.active += 1
            self.peakActive = max(self.peakActive, self.active)
            next.continuation.resume()
        }
    }

    private func waitIfPaused() async throws {
        guard let resumeAt else { return }
        let remaining = resumeAt - self.clock.now
        if remaining > .zero {
            try await self.sleep(remaining)
        }
    }

    private func noteThrottled(startedAt: ContinuousClock.Instant) {
        self.throttleCount += 1
        self.successStreak = 0
        self.isReduced = true
        if let pauseStartedAt, startedAt < pauseStartedAt {
            return
        }
        let now = self.clock.now
        let resume = now + self.backoff
        self.pauseStartedAt = now
        if self.resumeAt.map({ $0 < resume }) ?? true {
            self.resumeAt = resume
        }
        self.backoff = min(self.backoff * 2, self.configuration.maxBackoff)
        DiagnosticsLogger.api.info("Bandcamp: throttled, backing off")
    }

    private func noteSuccess() {
        guard self.isReduced else {
            self.backoff = self.configuration.initialBackoff
            return
        }
        self.successStreak += 1
        if self.successStreak >= self.configuration.successesToRecover {
            self.isReduced = false
            self.successStreak = 0
            self.backoff = self.configuration.initialBackoff
            self.resumeAt = nil
            self.drain()
        }
    }
}
