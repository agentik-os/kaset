import DiggerKit
import Foundation
import Network

@MainActor
final class HelperServer {
    private let token: String
    private var listener: NWListener?
    private var sessions: [ObjectIdentifier: HelperSession] = [:]

    init(token: String) {
        self.token = token
    }

    func start() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        parameters.acceptLocalOnly = true
        let listener = try NWListener(using: parameters)
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                self?.handle(state)
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                self?.accept(connection)
            }
        }
        self.listener = listener
        listener.start(queue: .main)
    }

    private func handle(_ state: NWListener.State) {
        switch state {
        case .ready:
            guard let port = self.listener?.port?.rawValue else { return }
            let endpoint = HelperEndpointFile(
                port: port,
                token: self.token,
                pid: ProcessInfo.processInfo.processIdentifier,
                helperVersion: HelperEnvironment.helperVersion,
                bundleID: HelperEnvironment.kasetBundleID
            )
            do {
                try HelperEnvironment.writeEndpoint(endpoint)
                HelperEnvironment.logger.info("DIGGER helper listening on loopback port \(port)")
            } catch {
                HelperEnvironment.logger.error("Could not write helper.json")
                exit(1)
            }
        case let .failed(error):
            HelperEnvironment.logger.error("Listener failed: \(error.localizedDescription)")
            exit(1)
        default:
            break
        }
    }

    private func accept(_ connection: NWConnection) {
        let session = HelperSession(connection: connection, token: self.token) { [weak self] session in
            self?.sessions.removeValue(forKey: ObjectIdentifier(session))
        }
        self.sessions[ObjectIdentifier(session)] = session
        session.start()
    }
}

@MainActor
final class HelperSession {
    private let connection: NWConnection
    private let token: String
    private let onClose: (HelperSession) -> Void
    private var buffer = DiggerLineBuffer()
    private var authorized = false
    private var ownedChatIDs: Set<String> = []
    private var closed = false
    private var rejecting = false

    init(connection: NWConnection, token: String, onClose: @escaping (HelperSession) -> Void) {
        self.connection = connection
        self.token = token
        self.onClose = onClose
    }

    func start() {
        self.connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed, .cancelled:
                    self?.close()
                default:
                    break
                }
            }
        }
        self.connection.start(queue: .main)
        self.receive()
    }

    private func receive() {
        self.connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let data, !data.isEmpty {
                    self.consume(data)
                }
                if isComplete || error != nil {
                    self.close()
                } else if !self.closed {
                    self.receive()
                }
            }
        }
    }

    private func consume(_ data: Data) {
        let lines: [Data]
        do {
            lines = try self.buffer.append(data)
        } catch {
            self.reject(code: DiggerHelperErrorCode.badRequest, message: "Line too long.")
            return
        }
        for line in lines where !self.closed && !self.rejecting {
            self.handle(line)
        }
    }

    private func handle(_ line: Data) {
        let message: DiggerHelperClientMessage
        do {
            message = try DiggerHelperCodec.clientMessage(from: line)
        } catch {
            if !self.authorized {
                self.reject(code: DiggerHelperErrorCode.unauthorized, message: nil)
            } else {
                self.send(.error(code: DiggerHelperErrorCode.badRequest, message: "Unknown message."))
            }
            return
        }
        guard self.authorized else {
            if case let .hello(token) = message, DiggerHelperProtocol.constantTimeEquals(token, self.token) {
                self.authorized = true
                self.send(.hello(ok: true, helperVersion: HelperEnvironment.helperVersion))
            } else {
                self.reject(code: DiggerHelperErrorCode.unauthorized, message: nil)
            }
            return
        }
        switch message {
        case .hello:
            self.send(.hello(ok: true, helperVersion: HelperEnvironment.helperVersion))
        case let .status(id):
            Task {
                let status = await ClaudeRunner.shared.status(id: id)
                self.send(.status(status))
            }
        case let .chat(chat):
            guard UUID(uuidString: chat.sessionID) != nil, !chat.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self.send(.event(id: chat.id, event: .error(code: DiggerHelperErrorCode.badRequest, message: "Invalid chat request.")))
                return
            }
            guard !ClaudeRunner.shared.isBusy, !CodexRunner.shared.isBusy else {
                self.send(.event(id: chat.id, event: .error(code: DiggerHelperErrorCode.busy, message: "DIGGER is already answering. Wait or press Stop.")))
                return
            }
            self.ownedChatIDs.insert(chat.id)
            Task {
                let emit: @MainActor (DiggerHelperEvent) -> Void = { event in
                    self.send(.event(id: chat.id, event: event))
                }
                switch chat.engine {
                case .claude:
                    await ClaudeRunner.shared.run(chat, emit: emit)
                case .codex:
                    await CodexRunner.shared.run(chat, emit: emit)
                }
                self.ownedChatIDs.remove(chat.id)
            }
        case let .cancel(id):
            if self.ownedChatIDs.contains(id) {
                ClaudeRunner.shared.cancel(id: id)
                CodexRunner.shared.cancel(id: id)
            }
        }
    }

    private func send(_ message: DiggerHelperServerMessage) {
        guard !self.closed, let data = try? DiggerHelperCodec.line(message) else { return }
        self.connection.send(content: data, completion: .contentProcessed { _ in })
    }

    private func reject(code: String, message: String?) {
        guard !self.closed, !self.rejecting else { return }
        self.rejecting = true
        guard let data = try? DiggerHelperCodec.line(DiggerHelperServerMessage.error(code: code, message: message)) else {
            self.close()
            return
        }
        self.connection.send(content: data, completion: .contentProcessed { [weak self] _ in
            MainActor.assumeIsolated {
                self?.close()
            }
        })
    }

    private func close() {
        guard !self.closed else { return }
        self.closed = true
        for id in self.ownedChatIDs {
            ClaudeRunner.shared.cancel(id: id)
            CodexRunner.shared.cancel(id: id)
        }
        self.connection.cancel()
        self.onClose(self)
    }
}
