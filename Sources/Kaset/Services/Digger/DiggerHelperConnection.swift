import DiggerKit
import Foundation
import Network

enum DiggerHelperConnectionError: LocalizedError, Equatable {
    case notRunning
    case unauthorized
    case closed
    case helper(code: String, message: String?)

    var errorDescription: String? {
        switch self {
        case .notRunning:
            String(localized: "Helper not installed")
        case .unauthorized:
            String(localized: "The DIGGER helper refused the connection. Reinstall the helper in Settings → DIGGER.")
        case .closed:
            String(localized: "The DIGGER helper closed the connection.")
        case let .helper(code, message):
            message ?? code
        }
    }
}

@MainActor
final class DiggerHelperLink {
    static let connectTimeout: Duration = .seconds(5)

    private let connection: NWConnection
    private var buffer = DiggerLineBuffer()
    private var closed = false
    private var answered = false
    var onMessage: ((DiggerHelperServerMessage) -> Void)?
    var onClose: ((DiggerHelperConnectionError?) -> Void)?

    init(port: UInt16) {
        let endpointPort = NWEndpoint.Port(rawValue: port) ?? .any
        self.connection = NWConnection(host: .ipv4(.loopback), port: endpointPort, using: .tcp)
    }

    func start(token: String) {
        self.connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed, .cancelled, .waiting:
                    self?.finish(.notRunning)
                default:
                    break
                }
            }
        }
        self.connection.start(queue: .main)
        self.send(.hello(token: token))
        self.receive()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.connectTimeout)
            guard let self, !self.answered else { return }
            self.finish(.notRunning)
        }
    }

    func send(_ message: DiggerHelperClientMessage) {
        guard !self.closed, let data = try? DiggerHelperCodec.line(message) else { return }
        self.connection.send(content: data, completion: .contentProcessed { _ in })
    }

    func close() {
        self.finish(nil)
    }

    private func receive() {
        self.connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, !self.closed else { return }
                if let data, !data.isEmpty {
                    self.answered = true
                    do {
                        for line in try self.buffer.append(data) {
                            guard let message = try? DiggerHelperCodec.serverMessage(from: line) else { continue }
                            self.onMessage?(message)
                        }
                    } catch {
                        self.finish(.closed)
                        return
                    }
                }
                if isComplete || error != nil {
                    self.finish(.closed)
                } else {
                    self.receive()
                }
            }
        }
    }

    private func finish(_ error: DiggerHelperConnectionError?) {
        guard !self.closed else { return }
        self.closed = true
        self.connection.cancel()
        self.onClose?(error)
        self.onMessage = nil
        self.onClose = nil
    }
}

@MainActor
final class DiggerHelperConnection {
    static let shared = DiggerHelperConnection()

    private var chatLinks: [String: DiggerHelperLink] = [:]

    func readEndpoint() -> HelperEndpointFile? {
        let url = DiggerHelperProtocol.endpointFileURL(home: DiggerHelperProtocol.realHomeDirectory())
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(HelperEndpointFile.self, from: data)
    }

    func status() async throws -> DiggerHelperStatus {
        guard let endpoint = self.readEndpoint() else { throw DiggerHelperConnectionError.notRunning }
        let link = DiggerHelperLink(port: endpoint.port)
        let requestID = UUID().uuidString
        return try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            func resume(_ result: Result<DiggerHelperStatus, DiggerHelperConnectionError>) {
                guard !resumed else { return }
                resumed = true
                continuation.resume(with: result)
            }
            link.onMessage = { [weak link] message in
                switch message {
                case .hello:
                    link?.send(.status(id: requestID))
                case let .status(status):
                    resume(.success(status))
                    link?.close()
                case let .error(code, message):
                    resume(.failure(code == DiggerHelperErrorCode.unauthorized ? .unauthorized : .helper(code: code, message: message)))
                    link?.close()
                case .event:
                    break
                }
            }
            link.onClose = { error in
                resume(.failure(error ?? .closed))
            }
            link.start(token: endpoint.token)
            Task { @MainActor [weak link] in
                try? await Task.sleep(for: .seconds(20))
                link?.close()
            }
        }
    }

    func chat(_ chat: DiggerHelperChat) -> AsyncThrowingStream<DiggerHelperEvent, any Error> {
        AsyncThrowingStream { continuation in
            guard let endpoint = self.readEndpoint() else {
                continuation.finish(throwing: DiggerHelperConnectionError.notRunning)
                return
            }
            let link = DiggerHelperLink(port: endpoint.port)
            self.chatLinks[chat.id] = link
            link.onMessage = { [weak link] message in
                switch message {
                case .hello:
                    link?.send(.chat(chat))
                case let .event(id, event) where id == chat.id:
                    continuation.yield(event)
                    if event.isTerminal {
                        continuation.finish()
                        link?.close()
                    }
                case let .error(code, message):
                    continuation.finish(throwing: code == DiggerHelperErrorCode.unauthorized
                        ? DiggerHelperConnectionError.unauthorized
                        : DiggerHelperConnectionError.helper(code: code, message: message))
                    link?.close()
                default:
                    break
                }
            }
            link.onClose = { [weak self] error in
                self?.chatLinks.removeValue(forKey: chat.id)
                if let error {
                    continuation.finish(throwing: error)
                } else {
                    continuation.finish()
                }
            }
            continuation.onTermination = { _ in
                Task { @MainActor in
                    DiggerHelperConnection.shared.cancel(chatID: chat.id)
                }
            }
            link.start(token: endpoint.token)
        }
    }

    func cancel(chatID: String) {
        guard let link = self.chatLinks[chatID] else { return }
        link.send(.cancel(id: chatID))
    }
}
