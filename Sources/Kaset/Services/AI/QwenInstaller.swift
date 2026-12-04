import DiggerKit
import Foundation
import Observation

@MainActor
@Observable
final class QwenInstaller {
    enum Phase: Equatable {
        case idle
        case running(status: String, completed: Int64?, total: Int64?)
        case finished
        case failed(String)

        var isRunning: Bool {
            if case .running = self {
                return true
            }
            return false
        }

        var fraction: Double? {
            guard case let .running(_, completed, total) = self else { return nil }
            return OllamaPullProgress(status: "", total: total, completed: completed).fraction
        }
    }

    typealias Puller = @MainActor (String) -> AsyncThrowingStream<OllamaPullProgress, any Error>

    static let shared = QwenInstaller()

    let model: String
    private(set) var phase: Phase = .idle
    @ObservationIgnored private let pull: Puller
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored var onFinish: @MainActor () async -> Void = {
        await AIProviderService.shared.refresh()
    }

    init(model: String = OllamaSetupState.qwenInstallModel, pull: @escaping Puller = { OllamaClient().pull(model: $0) }) {
        self.model = model
        self.pull = pull
    }

    func start() {
        guard !self.phase.isRunning else { return }
        self.phase = .running(status: String(localized: "Starting download…"), completed: nil, total: nil)
        let stream = self.pull(self.model)
        self.task = Task { @MainActor in
            await self.consume(stream)
        }
    }

    func cancel() {
        self.task?.cancel()
        self.task = nil
        if self.phase.isRunning {
            self.phase = .idle
        }
    }

    func wait() async {
        await self.task?.value
    }

    private func consume(_ stream: AsyncThrowingStream<OllamaPullProgress, any Error>) async {
        var sawSuccess = false
        var total: Int64?
        do {
            for try await progress in stream {
                try Task.checkCancellation()
                if progress.isSuccess {
                    sawSuccess = true
                }
                if let value = progress.total, value > (total ?? 0) {
                    total = value
                }
                self.phase = .running(status: progress.status, completed: progress.completed, total: progress.total ?? total)
            }
            guard !Task.isCancelled else { return }
            if sawSuccess {
                self.phase = .finished
                await self.onFinish()
            } else {
                self.phase = .failed(String(localized: "Ollama stopped before the download finished."))
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            self.phase = .failed(error.localizedDescription)
        }
    }
}
