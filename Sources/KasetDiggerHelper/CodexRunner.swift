import DiggerKit
import Foundation

@MainActor
final class CodexRunner {
    struct Probe {
        let codex: URL?
        let version: String?
        let auth: CodexAuthStatus?
    }

    static let shared = CodexRunner()

    private(set) var activeChatID: String?
    private var process: Process?
    private var cancelled = false

    var isBusy: Bool {
        self.activeChatID != nil
    }

    func probe() async -> Probe {
        guard let codex = await HelperEnvironment.findCodex() else {
            return Probe(codex: nil, version: nil, auth: nil)
        }
        let environment = HelperEnvironment.codexEnvironment(codex: codex)
        let directory = HelperEnvironment.codexWorkingDirectory
        async let versionResult = ChildProcess.capture(codex, arguments: ["--version"], environment: environment, directory: directory)
        async let authResult = ChildProcess.capture(
            codex,
            arguments: ["login", "status"],
            environment: environment,
            includeStandardError: true,
            directory: directory
        )
        let (versionOutput, authOutput) = await (versionResult, authResult)
        let version = versionOutput.flatMap { CodexAuthStatus.version($0.output) }
        let auth = authOutput.map { CodexAuthStatus.parse($0.output) }
        return Probe(codex: codex, version: version, auth: auth)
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
        guard let codex = probe.codex else {
            emit(.error(code: DiggerHelperErrorCode.codexNotFound, message: "The Codex CLI isn't installed. Install it with npm install -g @openai/codex."))
            return
        }
        guard probe.auth?.isSubscription == true else {
            emit(.error(
                code: DiggerHelperErrorCode.codexNotSubscription,
                message: "Sign in to Codex with your ChatGPT plan: run codex login"
            ))
            return
        }
        guard let kasetctl = HelperEnvironment.kasetctlPath else {
            emit(.error(code: DiggerHelperErrorCode.codexFailed, message: "kasetctl is missing from Kaset. Reinstall Kaset."))
            return
        }

        let outcome = await self.launch(chat, codex: codex, kasetctl: kasetctl, emit: emit)
        if outcome.launchFailed {
            emit(.error(code: DiggerHelperErrorCode.codexFailed, message: "Codex could not start."))
        } else if let rejected = outcome.rejected {
            emit(.error(code: DiggerHelperErrorCode.codexFailed, message: rejected))
        } else if self.cancelled {
            emit(.error(code: DiggerHelperErrorCode.cancelled, message: "Stopped."))
        } else if !outcome.parser.finished {
            let reason = outcome.parser.lastError ?? "exit \(outcome.status)"
            emit(.error(code: DiggerHelperErrorCode.codexFailed, message: "Codex stopped unexpectedly (\(reason))."))
        }
    }

    private struct LaunchOutcome {
        var launchFailed = false
        var status: Int32 = -1
        var parser = CodexStreamParser()
        var rejected: String?
    }

    private func launch(
        _ chat: DiggerHelperChat,
        codex: URL,
        kasetctl: String,
        emit: @escaping @MainActor (DiggerHelperEvent) -> Void
    ) async -> LaunchOutcome {
        var outcome = LaunchOutcome()
        guard !self.cancelled else { return outcome }
        let process = Process()
        process.executableURL = codex
        process.arguments = CodexCommand.arguments(for: chat, kasetctl: kasetctl, bundleID: HelperEnvironment.kasetBundleID)
        process.environment = HelperEnvironment.codexEnvironment(codex: codex)
        process.currentDirectoryURL = HelperEnvironment.codexWorkingDirectory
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

        let stderrTask = Self.drain(errors)
        do {
            for try await line in output.fileHandleForReading.bytes.lines {
                let events = outcome.parser.parse(line: line)
                for event in events {
                    emit(event)
                }
                if let command = outcome.parser.forbiddenItem, outcome.rejected == nil {
                    outcome.rejected = "Codex tried to use a tool outside Kaset (\(command)), so DIGGER stopped it."
                    process.terminate()
                    break
                }
            }
        } catch {
            HelperEnvironment.logger.error("codex stdout closed with an error")
        }

        for await value in exit {
            outcome.status = value
        }
        stderrTask.cancel()
        self.process = nil
        return outcome
    }

    private static func drain(_ pipe: Pipe) -> Task<Void, Never> {
        Task.detached {
            do {
                for try await line in pipe.fileHandleForReading.bytes.lines {
                    HelperEnvironment.logger.error("codex stderr: \(line, privacy: .private)")
                }
            } catch {
                HelperEnvironment.logger.error("codex stderr closed with an error")
            }
        }
    }
}
