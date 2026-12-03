import DiggerKit
import Foundation
import os
import Security

enum HelperEnvironment {
    static let logger = Logger(subsystem: "com.sertacozercan.Kaset.digger-helper", category: "Helper")

    static var helperVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    static var kasetBundleID: String? {
        guard let id = Bundle.main.bundleIdentifier, id.hasSuffix(".digger-helper") else { return nil }
        return String(id.dropLast(".digger-helper".count))
    }

    static var home: URL {
        DiggerHelperProtocol.realHomeDirectory()
    }

    static var directory: URL {
        DiggerHelperProtocol.directory(home: home)
    }

    static var claudeWorkingDirectory: URL {
        directory.appendingPathComponent(DiggerHelperProtocol.claudeDirectoryName, isDirectory: true)
    }

    static var codexWorkingDirectory: URL {
        directory.appendingPathComponent(DiggerHelperProtocol.codexDirectoryName, isDirectory: true)
    }

    static var kasetHelpersDirectory: URL? {
        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else { return nil }
        return bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Helpers", isDirectory: true)
    }

    static var kasetctlPath: String? {
        var candidates: [URL] = []
        if let helpers = Self.kasetHelpersDirectory {
            candidates.append(helpers.appendingPathComponent("kasetctl"))
        }
        if let executable = Bundle.main.executableURL {
            candidates.append(executable.deletingLastPathComponent().appendingPathComponent("kasetctl"))
        }
        return candidates.map(\.path).first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func prepareDirectories() throws {
        let manager = FileManager.default
        for url in [Self.directory, Self.claudeWorkingDirectory, Self.codexWorkingDirectory] {
            try manager.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
    }

    static func makeToken() -> String? {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func writeEndpoint(_ endpoint: HelperEndpointFile) throws {
        let data = try JSONEncoder().encode(endpoint)
        let manager = FileManager.default
        let destination = DiggerHelperProtocol.endpointFileURL(home: Self.home)
        let temporary = Self.directory.appendingPathComponent(".helper-\(UUID().uuidString).json")
        guard manager.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try manager.moveItem(at: temporary, to: destination)
        }
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    }

    static func findClaude() async -> URL? {
        let home = Self.home.path
        return await Self.findExecutable("claude", candidates: [
            "\(home)/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            "\(home)/.claude/local/claude",
        ])
    }

    static func findCodex() async -> URL? {
        let home = Self.home.path
        return await Self.findExecutable("codex", candidates: [
            "\(home)/.local/bin/codex",
            "\(home)/.local/node/bin/codex",
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            "\(home)/.npm-global/bin/codex",
        ])
    }

    private static func findExecutable(_ name: String, candidates: [String]) async -> URL? {
        if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return URL(fileURLWithPath: path)
        }
        let result = await ChildProcess.capture(
            URL(fileURLWithPath: "/bin/zsh"),
            arguments: ["-lc", "command -v \(name)"],
            environment: Self.baseEnvironment(path: "/usr/bin:/bin:/usr/sbin:/sbin")
        )
        guard let result, result.status == 0 else { return nil }
        let path = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard path.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    static let removedEnvironmentKeys = [
        "ANTHROPIC_API_KEY",
        "ANTHROPIC_AUTH_TOKEN",
        "ANTHROPIC_BASE_URL",
        "CLAUDE_CODE_USE_BEDROCK",
        "CLAUDE_CODE_USE_VERTEX",
    ]

    static func baseEnvironment(path: String) -> [String: String] {
        let current = ProcessInfo.processInfo.environment
        var environment: [String: String] = [:]
        for key in ["HOME", "USER", "LOGNAME", "LANG", "TMPDIR"] {
            if let value = current[key] {
                environment[key] = value
            }
        }
        if environment["HOME"] == nil {
            environment["HOME"] = Self.home.path
        }
        environment["PATH"] = path
        for key in Self.removedEnvironmentKeys + CodexCommand.removedEnvironmentKeys {
            environment.removeValue(forKey: key)
        }
        return environment
    }

    static func codexEnvironment(codex: URL) -> [String: String] {
        var path = [codex.deletingLastPathComponent().path]
        let resolved = codex.resolvingSymlinksInPath().deletingLastPathComponent().path
        if !path.contains(resolved) {
            path.append(resolved)
        }
        path += ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var environment = Self.baseEnvironment(path: path.joined(separator: ":"))
        environment["NO_COLOR"] = "1"
        return environment
    }

    static func claudeEnvironment(claude: URL) -> [String: String] {
        var path: [String] = []
        if let helpers = Self.kasetHelpersDirectory {
            path.append(helpers.path)
        } else if let kasetctl = Self.kasetctlPath {
            path.append(URL(fileURLWithPath: kasetctl).deletingLastPathComponent().path)
        }
        path.append(claude.deletingLastPathComponent().path)
        path += ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var environment = Self.baseEnvironment(path: path.joined(separator: ":"))
        environment["KASET_DIGGER_ORIGIN"] = "claude"
        if let bundleID = Self.kasetBundleID {
            environment["KASET_BUNDLE_ID"] = bundleID
        }
        return environment
    }
}

struct ChildProcessResult: Sendable {
    let status: Int32
    let output: String
}

enum ChildProcess {
    static func capture(
        _ executable: URL,
        arguments: [String],
        environment: [String: String],
        includeStandardError: Bool = false,
        directory: URL = HelperEnvironment.claudeWorkingDirectory
    ) async -> ChildProcessResult? {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = directory
        let output = Pipe()
        process.standardOutput = output
        process.standardError = includeStandardError ? output : FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let exit = Self.exitStream(for: process)
        do {
            try process.run()
        } catch {
            return nil
        }
        var data = Data()
        do {
            for try await byte in output.fileHandleForReading.bytes {
                data.append(byte)
                if data.count > 262_144 {
                    break
                }
            }
        } catch {
            HelperEnvironment.logger.error("Could not read a child process output")
        }
        var status: Int32 = -1
        for await value in exit {
            status = value
        }
        return ChildProcessResult(status: status, output: String(bytes: data, encoding: .utf8) ?? "")
    }

    static func exitStream(for process: Process) -> AsyncStream<Int32> {
        let (stream, continuation) = AsyncStream<Int32>.makeStream()
        process.terminationHandler = { finished in
            continuation.yield(finished.terminationStatus)
            continuation.finish()
        }
        return stream
    }
}
