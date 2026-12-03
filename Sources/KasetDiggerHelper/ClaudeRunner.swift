import DiggerKit
import Foundation

@MainActor
final class ClaudeRunner {
    struct Probe {
        let claude: URL?
        let version: String?
        let auth: ClaudeAuthStatus?
    }

    static let shared = ClaudeRunner()

    private(set) var activeChatID: String?
    private var process: Process?
    private var cancelled = false

    var isBusy: Bool {
        self.activeChatID != nil
    }

    func probe() async -> Probe {
        guard let claude = await HelperEnvironment.findClaude() else {
            return Probe(claude: nil, version: nil, auth: nil)
        }
        let environment = HelperEnvironment.claudeEnvironment(claude: claude)
        async let versionResult = ChildProcess.capture(claude, arguments: ["--version"], environment: environment)
        async let authResult = ChildProcess.capture(claude, arguments: ["auth", "status", "--json"], environment: environment)
        let (versionOutput, authOutput) = await (versionResult, authResult)
        let version = versionOutput.flatMap { result in
            result.output.split(whereSeparator: \.isWhitespace).first.map(String.init)
        }
        let auth = authOutput.flatMap { ClaudeAuthStatus.parse($0.output) }
        return Probe(claude: claude, version: version, auth: auth)
    }

    func status(id: String) async -> DiggerHelperStatus {
        let probe = await self.probe()
        return DiggerHelperStatus(
            id: id,
            claudePath: probe.claude?.path,
            claudeVersion: probe.version,
            loggedIn: probe.auth?.loggedIn ?? false,
            subscription: probe.auth?.isSubscription ?? false,
            subscriptionType: probe.auth?.isSubscription == true ? probe.auth?.subscriptionType : nil,
            kasetctlPath: HelperEnvironment.kasetctlPath,
            bundleID: HelperEnvironment.kasetBundleID
        )
    }

    func cancel(id: String) {
        guard self.activeChatID == id, let process = self.process else { return }
        self.cancelled = true
        process.terminate()
        let pid = process.processIdentifier
        Task {
            try? await Task.sleep(for: .seconds(3))
            if process.isRunning {
                kill(pid, SIGKILL)
            }
        }
    }

    func run(_ chat: DiggerHelperChat, emit: @escaping @MainActor (DiggerHelperEvent) -> Void) async {
        guard self.activeChatID == nil else {
            emit(.error(code: DiggerHelperErrorCode.busy, message: "DIGGER is already answering. Wait or press Stop."))
            return
        }
        self.activeChatID = chat.id
        self.cancelled = false
        defer {
            self.activeChatID = nil
            self.process = nil
        }

        let probe = await self.probe()
        guard let claude = probe.claude else {
            emit(.error(code: DiggerHelperErrorCode.claudeNotFound, message: "Claude Code isn't installed. Install it from claude.com/claude-code."))
            return
        }
        guard probe.auth?.isSubscription == true else {
            emit(.error(
                code: DiggerHelperErrorCode.claudeNotSubscription,
                message: "Sign in to Claude Code with your subscription: run claude auth login"
            ))
            return
        }
        guard !self.cancelled else {
            emit(.error(code: DiggerHelperErrorCode.cancelled, message: "Stopped."))
            return
        }

        let process = Process()
        process.executableURL = claude
        process.arguments = Self.arguments(for: chat, kasetctl: HelperEnvironment.kasetctlPath)
        process.environment = HelperEnvironment.claudeEnvironment(claude: claude)
        process.currentDirectoryURL = HelperEnvironment.claudeWorkingDirectory
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let exit = ChildProcess.exitStream(for: process)
        do {
            try process.run()
        } catch {
            emit(.error(code: DiggerHelperErrorCode.claudeFailed, message: "Claude Code could not start."))
            return
        }
        self.process = process

        let stderrTask = Self.logErrors(errors)
        let outcome = await self.stream(output, process: process, emit: emit)

        var status: Int32 = -1
        for await value in exit {
            status = value
        }
        stderrTask.cancel()

        if let rejected = outcome.rejected {
            emit(.error(code: DiggerHelperErrorCode.claudeFailed, message: rejected))
        } else if self.cancelled {
            emit(.error(code: DiggerHelperErrorCode.cancelled, message: "Stopped."))
        } else if !outcome.finished {
            emit(.error(code: DiggerHelperErrorCode.claudeFailed, message: "Claude Code stopped unexpectedly (exit \(status))."))
        }
    }

    private struct StreamOutcome {
        var finished = false
        var rejected: String?
    }

    private static func logErrors(_ pipe: Pipe) -> Task<Void, Never> {
        Task.detached {
            do {
                for try await line in pipe.fileHandleForReading.bytes.lines {
                    HelperEnvironment.logger.error("claude stderr: \(line, privacy: .private)")
                }
            } catch {
                HelperEnvironment.logger.error("claude stderr closed with an error")
            }
        }
    }

    private func stream(_ output: Pipe, process: Process, emit: @MainActor (DiggerHelperEvent) -> Void) async -> StreamOutcome {
        var parser = ClaudeStreamParser()
        var sawInit = false
        var outcome = StreamOutcome()
        do {
            for try await line in output.fileHandleForReading.bytes.lines {
                if !sawInit, let info = ClaudeStreamParser.initInfo(line) {
                    sawInit = true
                    guard info.isSubscriptionDontAsk else {
                        outcome.rejected = "Claude Code did not start with your subscription in restricted mode, so DIGGER stopped it."
                        process.terminate()
                        break
                    }
                    continue
                }
                let events = parser.parse(line: line)
                if !sawInit, !events.isEmpty {
                    outcome.rejected = "Claude Code did not report its sign-in mode, so DIGGER stopped it."
                    process.terminate()
                    break
                }
                for event in events {
                    if case .done = event {
                        outcome.finished = true
                    }
                    emit(event)
                }
            }
        } catch {
            HelperEnvironment.logger.error("claude stdout closed with an error")
        }
        return outcome
    }

    static func arguments(for chat: DiggerHelperChat, kasetctl: String?) -> [String] {
        let prompt = if let context = chat.context, !context.isEmpty {
            "Kaset context:\n\(context)\n\nRequest: \(chat.prompt)"
        } else {
            chat.prompt
        }
        var allowed = ["Bash(kasetctl *)"]
        if let kasetctl {
            allowed.append("Bash(\(kasetctl) *)")
        }
        var arguments = [
            "-p", prompt,
            "--output-format", "stream-json",
            "--verbose",
            "--tools", "Bash",
            "--allowedTools",
        ]
        arguments += allowed
        arguments += [
            "--permission-mode", "dontAsk",
            "--setting-sources", "",
            "--strict-mcp-config",
            "--append-system-prompt", DiggerPrompts.systemPrompt + "\n\n" + DiggerPrompts.claudeToolGuide,
        ]
        if let model = chat.model, model != .default {
            arguments += ["--model", model.rawValue]
        }
        if chat.resume {
            arguments += ["--resume", chat.sessionID]
        } else {
            arguments += ["--session-id", chat.sessionID]
        }
        return arguments
    }
}
