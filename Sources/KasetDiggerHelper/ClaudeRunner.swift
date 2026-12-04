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
        async let claudeProbe = self.probe()
        async let codexProbe = CodexRunner.shared.probe()
        let (probe, codex) = await (claudeProbe, codexProbe)
        return DiggerHelperStatus(
            id: id,
            claudePath: probe.claude?.path,
            claudeVersion: probe.version,
            loggedIn: probe.auth?.loggedIn ?? false,
            subscription: probe.auth?.isSubscription ?? false,
            subscriptionType: probe.auth?.isSubscription == true ? probe.auth?.subscriptionType : nil,
            kasetctlPath: HelperEnvironment.kasetctlPath,
            bundleID: HelperEnvironment.kasetBundleID,
            codexPath: codex.codex?.path,
            codexVersion: codex.version,
            codexSubscription: codex.auth?.isSubscription ?? false,
            completionOnly: true
        )
    }

    func cancel(id: String) {
        guard self.activeChatID == id else { return }
        self.cancelled = true
        guard let process = self.process else { return }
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
        var request = chat
        var outcome = await self.launch(request, claude: claude, emit: emit)
        if outcome.shouldRetryFlipped, !self.cancelled {
            request.resume.toggle()
            outcome = await self.launch(request, claude: claude, emit: emit)
        }

        if outcome.launchFailed {
            emit(.error(code: DiggerHelperErrorCode.claudeFailed, message: "Claude Code could not start."))
        } else if let rejected = outcome.stream.rejected {
            emit(.error(code: DiggerHelperErrorCode.claudeFailed, message: rejected))
        } else if self.cancelled {
            emit(.error(code: DiggerHelperErrorCode.cancelled, message: "Stopped."))
        } else if !outcome.stream.finished {
            emit(.error(code: DiggerHelperErrorCode.claudeFailed, message: "Claude Code stopped unexpectedly (exit \(outcome.status))."))
        }
    }

    private struct LaunchOutcome {
        var launchFailed = false
        var status: Int32 = -1
        var stream = StreamOutcome()

        var shouldRetryFlipped: Bool {
            !self.launchFailed && !self.stream.sawInit && self.stream.rejected == nil && self.status != 0
        }
    }

    private func launch(
        _ chat: DiggerHelperChat,
        claude: URL,
        emit: @escaping @MainActor (DiggerHelperEvent) -> Void
    ) async -> LaunchOutcome {
        var outcome = LaunchOutcome()
        guard !self.cancelled else { return outcome }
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
            outcome.launchFailed = true
            return outcome
        }
        self.process = process

        let stderrTask = Self.logErrors(errors)
        outcome.stream = await self.stream(output, process: process, toolsEnabled: chat.toolsEnabled, emit: emit)

        for await value in exit {
            outcome.status = value
        }
        stderrTask.cancel()
        self.process = nil
        return outcome
    }

    private struct StreamOutcome {
        var sawInit = false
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

    private func stream(_ output: Pipe, process: Process, toolsEnabled: Bool, emit: @MainActor (DiggerHelperEvent) -> Void) async -> StreamOutcome {
        var parser = ClaudeStreamParser()
        var outcome = StreamOutcome()
        do {
            for try await line in output.fileHandleForReading.bytes.lines {
                if !outcome.sawInit, let info = ClaudeStreamParser.initInfo(line) {
                    outcome.sawInit = true
                    guard toolsEnabled || info.tools.isEmpty else {
                        outcome.rejected = "Claude Code started with tools for a completion-only request, so DIGGER stopped it."
                        process.terminate()
                        break
                    }
                    guard info.isSubscriptionDontAsk else {
                        outcome.rejected = "Claude Code did not start with your subscription in restricted mode, so DIGGER stopped it."
                        process.terminate()
                        break
                    }
                    emit(.started)
                    continue
                }
                let events = parser.parse(line: line)
                if !outcome.sawInit, !events.isEmpty {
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
        guard chat.toolsEnabled else {
            var arguments = [
                "-p", prompt,
                "--output-format", "stream-json",
                "--verbose",
                "--tools", "",
                "--permission-mode", "dontAsk",
                "--setting-sources", "",
                "--strict-mcp-config",
            ]
            if let model = chat.model, model != .default {
                arguments += ["--model", model.rawValue]
            }
            arguments += ["--session-id", chat.sessionID]
            return arguments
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
