import DiggerKit
import Foundation
import Testing

@Suite("DIGGER helper protocol")
struct DiggerHelperProtocolTests {
    private func roundTripClient(_ message: DiggerHelperClientMessage) throws -> DiggerHelperClientMessage {
        let line = try DiggerHelperCodec.line(message)
        #expect(line.last == 0x0A)
        return try DiggerHelperCodec.clientMessage(from: line.dropLast())
    }

    private func roundTripServer(_ message: DiggerHelperServerMessage) throws -> DiggerHelperServerMessage {
        let line = try DiggerHelperCodec.line(message)
        return try DiggerHelperCodec.serverMessage(from: line.dropLast())
    }

    @Test("Client messages round-trip")
    func clientRoundTrip() throws {
        let messages: [DiggerHelperClientMessage] = [
            .hello(token: "mock-token"),
            .status(id: "s1"),
            .chat(DiggerHelperChat(id: "c1", sessionID: "00000000-0000-0000-0000-000000000000", resume: false, prompt: "dig", context: "ctx", model: .sonnet)),
            .chat(DiggerHelperChat(id: "c2", sessionID: "00000000-0000-0000-0000-000000000000", resume: true, prompt: "more")),
            .chat(DiggerHelperChat(
                id: "c3",
                sessionID: "01a23d97-cc13-7072-b2c1-dbf961f825a0",
                resume: true,
                prompt: "more",
                engine: .codex,
                codexModel: "gpt-6"
            )),
            .chat(DiggerHelperChat(id: "c4", sessionID: "00000000-0000-0000-0000-000000000000", resume: false, prompt: "json", toolsEnabled: false)),
            .cancel(id: "c1"),
        ]
        for message in messages {
            #expect(try self.roundTripClient(message) == message)
        }
    }

    @Test("Chats default to tools on, and only a completion-only chat sends tools=false")
    func toolsFlag() throws {
        let plain = try DiggerHelperCodec.line(DiggerHelperClientMessage.chat(DiggerHelperChat(id: "c", sessionID: "s", resume: false, prompt: "p")))
        #expect(String(bytes: plain, encoding: .utf8)?.contains("\"tools\"") == false)
        let completion = try DiggerHelperCodec.line(DiggerHelperClientMessage.chat(DiggerHelperChat(id: "c", sessionID: "s", resume: false, prompt: "p", toolsEnabled: false)))
        #expect(String(bytes: completion, encoding: .utf8)?.contains("\"tools\":false") == true)
        guard case let .chat(decoded) = try self.roundTripClient(.chat(DiggerHelperChat(id: "c", sessionID: "s", resume: false, prompt: "p"))) else {
            Issue.record("expected a chat")
            return
        }
        #expect(decoded.toolsEnabled)
    }

    @Test("Server messages round-trip")
    func serverRoundTrip() throws {
        let events: [DiggerHelperEvent] = [
            .started,
            .session("01a23d97-cc13-7072-b2c1-dbf961f825a0"),
            .text("hi"),
            .toolCall(toolUseID: "t", command: "kasetctl now-playing"),
            .toolResult(toolUseID: "t", output: "{}", isError: false),
            .permissionDenied(toolUseID: "t", command: "ls /"),
            .permissionDenied(toolUseID: nil, command: nil),
            .done(isError: false, result: "ok"),
            .error(code: DiggerHelperErrorCode.busy, message: "busy"),
        ]
        var messages: [DiggerHelperServerMessage] = [
            .hello(ok: true, helperVersion: "1.0"),
            .error(code: DiggerHelperErrorCode.unauthorized, message: nil),
            .status(DiggerHelperStatus(id: "s1", claudePath: "/usr/local/bin/claude", claudeVersion: "2.1.335", loggedIn: true, subscription: true, subscriptionType: "max", kasetctlPath: "/x/kasetctl", bundleID: "com.sertacozercan.Kaset")),
            .status(DiggerHelperStatus(
                id: "s2",
                loggedIn: false,
                subscription: false,
                codexPath: "/opt/homebrew/bin/codex",
                codexVersion: "0.173.0",
                codexSubscription: true,
                completionOnly: true
            )),
        ]
        messages += events.map { DiggerHelperServerMessage.event(id: "c1", event: $0) }
        for message in messages {
            #expect(try self.roundTripServer(message) == message)
        }
    }

    @Test("A status from a helper that predates completion-only requests reports no such capability")
    func statusWithoutCompletionOnly() throws {
        let line = #"{"v":1,"type":"status","id":"s","loggedIn":true,"subscription":true}"#
        let message = try DiggerHelperCodec.serverMessage(from: Data(line.utf8))
        guard case let .status(status) = message else {
            Issue.record("Expected a status")
            return
        }
        #expect(!status.completionOnly)
    }

    @Test("A chat without an engine is a Claude chat")
    func chatDefaultsToClaude() throws {
        let line = #"{"v":1,"type":"chat","id":"c","sessionID":"00000000-0000-0000-0000-000000000000","prompt":"dig"}"#
        let message = try DiggerHelperCodec.clientMessage(from: Data(line.utf8))
        guard case let .chat(chat) = message else {
            Issue.record("Expected a chat")
            return
        }
        #expect(chat.engine == .claude)
        #expect(chat.codexModel == nil)
    }

    @Test("Every message carries v 1 and a type")
    func versionAndType() throws {
        let line = try DiggerHelperCodec.line(DiggerHelperClientMessage.status(id: "x"))
        let json = try DiggerJSON(parsing: String(bytes: line, encoding: .utf8) ?? "")
        #expect(json["v"] == 1)
        #expect(json["type"] == "status")
    }

    @Test("Unknown types and versions fail")
    func unknownFails() {
        #expect(throws: (any Error).self) {
            try DiggerHelperCodec.clientMessage(from: Data(#"{"type":"exec","v":1,"id":"x"}"#.utf8))
        }
        #expect(throws: (any Error).self) {
            try DiggerHelperCodec.clientMessage(from: Data(#"{"type":"status","v":2,"id":"x"}"#.utf8))
        }
        #expect(throws: (any Error).self) {
            try DiggerHelperCodec.clientMessage(from: Data(#"{"type":"status","id":"x"}"#.utf8))
        }
        #expect(throws: (any Error).self) {
            try DiggerHelperCodec.serverMessage(from: Data(#"{"type":"event","v":1,"id":"x","event":{"kind":"shell"}}"#.utf8))
        }
    }

    @Test("Status never carries a token, email or organization")
    func statusHasNoSecrets() throws {
        let status = DiggerHelperServerMessage.status(DiggerHelperStatus(id: "s", loggedIn: true, subscription: true, subscriptionType: "max"))
        let text = try (String(bytes: DiggerHelperCodec.line(status), encoding: .utf8) ?? "")
        for word in ["token", "email", "org", "apiKey"] {
            #expect(!text.contains(word), "\(word)")
        }
    }

    @Test("Line buffer splits, keeps partial lines and enforces the limit")
    func lineBuffer() throws {
        var buffer = DiggerLineBuffer(maxLineBytes: 16)
        #expect(try buffer.append(Data("ab\ncd".utf8)) == [Data("ab".utf8)])
        #expect(try buffer.append(Data("e\n\nf\n".utf8)) == [Data("cde".utf8), Data("f".utf8)])
        #expect(throws: DiggerHelperProtocolError.lineTooLong) {
            try buffer.append(Data(String(repeating: "x", count: 20).utf8))
        }
    }

    @Test("Constant-time token comparison")
    func tokenComparison() {
        #expect(DiggerHelperProtocol.constantTimeEquals("mock-token", "mock-token"))
        #expect(!DiggerHelperProtocol.constantTimeEquals("mock-token", "mock-tokem"))
        #expect(!DiggerHelperProtocol.constantTimeEquals("mock-token", "mock-token-longer"))
        #expect(!DiggerHelperProtocol.constantTimeEquals("", "x"))
    }

    @Test("Endpoint file round-trips and lives in Kaset DIGGER")
    func endpointFile() throws {
        let file = HelperEndpointFile(port: 50123, token: "mock-token", pid: 12, helperVersion: "1.0", bundleID: "com.sertacozercan.Kaset")
        let decoded = try JSONDecoder().decode(HelperEndpointFile.self, from: JSONEncoder().encode(file))
        #expect(decoded == file)
        let url = DiggerHelperProtocol.endpointFileURL(home: URL(fileURLWithPath: "/Users/someone"))
        #expect(url.path == "/Users/someone/Library/Application Support/Kaset DIGGER/helper.json")
    }
}
