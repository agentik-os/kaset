import AppKit
import DiggerKit
import Foundation

enum KasetctlExit: Int32 {
    case ok = 0
    case failure = 1
    case usage = 2
    case notRunning = 3
    case automationDenied = 4
    case timeout = 5
}

enum Kasetctl {
    static let knownBundleIDs = ["com.sertacozercan.Kaset", "com.sertacozercan.Kaset.debug"]

    static func run(_ argv: [String]) -> KasetctlExit {
        let invocation: KasetctlInvocation
        do {
            invocation = try KasetctlArguments.parse(argv)
        } catch {
            Self.write(Self.failure(tool: "", code: DiggerToolError.Code.usage, message: error.message).prettyJSONString)
            Self.write(KasetctlArguments.usage, to: .standardError)
            return .usage
        }

        switch invocation.mode {
        case .help:
            Self.write(KasetctlArguments.usage)
            return .ok
        case .listTools:
            Self.write(DiggerTool.schemasJSON().prettyString())
            return .ok
        case .status:
            return Self.status(invocation)
        case .mcp:
            return Self.serveMCP(invocation)
        case .call:
            guard let tool = invocation.tool else {
                Self.write(KasetctlArguments.usage, to: .standardError)
                return .usage
            }
            return Self.call(tool, invocation: invocation)
        }
    }

    static func targetApplication(_ invocation: KasetctlInvocation) -> NSRunningApplication? {
        if let pid = invocation.pid {
            return NSRunningApplication(processIdentifier: pid)
        }
        let requested = invocation.bundleID ?? ProcessInfo.processInfo.environment["KASET_BUNDLE_ID"].flatMap { $0.isEmpty ? nil : $0 }
        let candidates = requested.map { [$0] } ?? Self.knownBundleIDs
        for bundleID in candidates {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first(where: { !$0.isTerminated }) {
                return app
            }
        }
        return nil
    }

    static func status(_ invocation: KasetctlInvocation) -> KasetctlExit {
        guard let app = self.targetApplication(invocation) else {
            self.write(DiggerJSON.object(["running": false]).prettyString())
            return .notRunning
        }
        var object: [String: DiggerJSON] = [
            "running": true,
            "pid": .number(Double(app.processIdentifier)),
        ]
        if let bundleID = app.bundleIdentifier {
            object["bundleID"] = .string(bundleID)
        }
        if let url = app.bundleURL, let version = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            object["version"] = .string(version)
        }
        Self.write(DiggerJSON.object(object).prettyString())
        return .ok
    }

    static func call(_ tool: DiggerTool, invocation: KasetctlInvocation) -> KasetctlExit {
        let (envelope, exit) = Self.send(tool, arguments: invocation.arguments, invocation: invocation, timeout: invocation.timeout)
        Self.write(envelope.prettyJSONString)
        return exit
    }

    static func serveMCP(_ invocation: KasetctlInvocation) -> KasetctlExit {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        while let line = readLine(strippingNewline: true) {
            let reply = DiggerMCPServer.handle(line: line, version: version) { tool, arguments in
                Self.send(tool, arguments: arguments, invocation: invocation, timeout: tool.defaultTimeout).envelope
            }
            if let reply {
                Self.write(reply)
            }
        }
        return .ok
    }

    static func send(
        _ tool: DiggerTool,
        arguments: DiggerJSON,
        invocation: KasetctlInvocation,
        timeout: TimeInterval
    ) -> (envelope: DiggerToolEnvelope, exit: KasetctlExit) {
        guard let app = self.targetApplication(invocation) else {
            return self.failure(tool, code: DiggerToolError.Code.kasetNotRunning, message: self.notRunningMessage, exit: .notRunning)
        }
        let target = NSAppleEventDescriptor(processIdentifier: app.processIdentifier)
        let event = NSAppleEventDescriptor(
            eventClass: Self.fourCC("Kast"),
            eventID: Self.fourCC("dtoo"),
            targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(NSAppleEventDescriptor(string: tool.rawValue), forKeyword: AEKeyword(keyDirectObject))
        event.setParam(NSAppleEventDescriptor(string: arguments.encodedString()), forKeyword: Self.fourCC("Karg"))
        event.setParam(NSAppleEventDescriptor(string: Self.origin), forKeyword: Self.fourCC("Korg"))

        let reply: NSAppleEventDescriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: timeout)
        } catch let error as NSError {
            return Self.mapSendError(error.code, tool: tool, app: app)
        }

        if let errorNumber = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value, errorNumber != 0 {
            let message = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorString))?.stringValue
            if let mapped = Self.mappedExit(Int(errorNumber)) {
                return Self.mapSendError(Int(errorNumber), tool: tool, app: app, exit: mapped)
            }
            return Self.failure(tool, code: DiggerToolError.Code.badReply, message: message ?? "Kaset answered with error \(errorNumber).", exit: .failure)
        }

        guard let text = reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let envelope = try? DiggerToolEnvelope(jsonString: text)
        else {
            return Self.failure(tool, code: DiggerToolError.Code.badReply, message: "Kaset did not answer with JSON. Update Kaset.", exit: .failure)
        }
        return (envelope, envelope.ok ? .ok : .failure)
    }

    static func mappedExit(_ code: Int) -> KasetctlExit? {
        switch code {
        case -1743: .automationDenied
        case -1712: .timeout
        case -600, -609: .notRunning
        default: nil
        }
    }

    static func mapSendError(
        _ code: Int,
        tool: DiggerTool,
        app: NSRunningApplication,
        exit: KasetctlExit? = nil
    ) -> (envelope: DiggerToolEnvelope, exit: KasetctlExit) {
        switch exit ?? self.mappedExit(code) {
        case .automationDenied:
            let host = ProcessInfo.processInfo.environment["__CFBundleIdentifier"] ?? "this app"
            return Self.failure(
                tool,
                code: DiggerToolError.Code.automationDenied,
                message: "Allow \(host) to control Kaset in System Settings → Privacy & Security → Automation.",
                exit: .automationDenied
            )
        case .timeout:
            return self.failure(tool, code: DiggerToolError.Code.timeout, message: "Kaset did not answer in time. Try again with --timeout.", exit: .timeout)
        case .notRunning:
            return self.failure(tool, code: DiggerToolError.Code.kasetNotRunning, message: self.notRunningMessage, exit: .notRunning)
        default:
            let name = app.localizedName ?? "Kaset"
            return Self.failure(tool, code: DiggerToolError.Code.badReply, message: "Could not reach \(name) (Apple Event error \(code)).", exit: .failure)
        }
    }

    static var origin: String {
        let environment = ProcessInfo.processInfo.environment
        if let origin = environment["KASET_DIGGER_ORIGIN"], !origin.isEmpty {
            return String(origin.prefix(32))
        }
        if environment["__CFBundleIdentifier"] == GrokHandoff.bundleIdentifier {
            return "grok"
        }
        return "kasetctl"
    }

    static let notRunningMessage = "Open Kaset first (open -b com.sertacozercan.Kaset)."

    static func failure(
        _ tool: DiggerTool,
        code: String,
        message: String,
        exit: KasetctlExit
    ) -> (envelope: DiggerToolEnvelope, exit: KasetctlExit) {
        (self.failure(tool: tool.rawValue, code: code, message: message), exit)
    }

    static func failure(tool: String, code: String, message: String) -> DiggerToolEnvelope {
        .failure(tool: tool, error: DiggerToolError(code: code, message: message))
    }

    static func fourCC(_ text: String) -> FourCharCode {
        text.utf8.reduce(FourCharCode(0)) { ($0 << 8) | FourCharCode($1) }
    }

    static func write(_ text: String, to handle: FileHandle = .standardOutput) {
        handle.write(Data((text.hasSuffix("\n") ? text : text + "\n").utf8))
    }
}

exit(Kasetctl.run(Array(CommandLine.arguments.dropFirst())).rawValue)
