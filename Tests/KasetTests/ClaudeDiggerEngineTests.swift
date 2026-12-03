import DiggerKit
import Foundation
import Testing
@testable import Kaset

@Suite("Claude DIGGER engine sessions", .serialized, .tags(.service))
@MainActor
struct ClaudeDiggerEngineTests {
    private final class Recorder {
        var chats: [DiggerHelperChat] = []
        var cancelled: [String] = []
        var replies: [[DiggerHelperEvent]] = []
    }

    private func makeEngine(_ recorder: Recorder) -> ClaudeDiggerEngine {
        ClaudeDiggerEngine(
            startChat: { chat in
                recorder.chats.append(chat)
                let events = recorder.replies.isEmpty ? [] : recorder.replies.removeFirst()
                return AsyncThrowingStream { continuation in
                    for event in events {
                        continuation.yield(event)
                    }
                    continuation.finish()
                }
            },
            cancelChat: { recorder.cancelled.append($0) },
            model: { .default }
        )
    }

    private func drain(_ engine: ClaudeDiggerEngine, _ text: String) async throws -> [DiggerEngineEvent] {
        var events: [DiggerEngineEvent] = []
        for try await event in engine.send(text, context: "") {
            events.append(event)
        }
        return events
    }

    @Test("A turn stopped after Claude started resumes the same session next time")
    func stopAfterStartResumes() async throws {
        let recorder = Recorder()
        recorder.replies = [
            [.started, .error(code: DiggerHelperErrorCode.cancelled, message: "Stopped.")],
            [.started, .text("Here you go"), .done(isError: false, result: "Here you go")],
        ]
        let engine = self.makeEngine(recorder)
        let first = try await self.drain(engine, "dig dub techno")
        #expect(first.isEmpty)
        let second = try await self.drain(engine, "and more")
        #expect(second == [.text("Here you go")])
        #expect(recorder.chats.count == 2)
        #expect(recorder.chats[0].resume == false)
        #expect(recorder.chats[1].resume == true)
        #expect(recorder.chats[0].sessionID == recorder.chats[1].sessionID)
    }

    @Test("A failed first turn that never started Claude keeps a fresh session id")
    func failureBeforeStartKeepsNewSession() async throws {
        let recorder = Recorder()
        recorder.replies = [
            [.error(code: DiggerHelperErrorCode.claudeNotFound, message: "Claude Code isn't installed.")],
            [],
        ]
        let engine = self.makeEngine(recorder)
        let first = try await self.drain(engine, "dig")
        #expect(first == [.error("Claude Code isn't installed.")])
        _ = try await self.drain(engine, "dig again")
        #expect(recorder.chats.map(\.resume) == [false, false])
    }

    @Test("New chat starts a new session")
    func resetStartsNewSession() async throws {
        let recorder = Recorder()
        recorder.replies = [[.started, .done(isError: false, result: nil)], []]
        let engine = self.makeEngine(recorder)
        _ = try await self.drain(engine, "dig")
        engine.reset()
        _ = try await self.drain(engine, "fresh")
        #expect(recorder.chats.map(\.resume) == [false, false])
        #expect(recorder.chats[0].sessionID != recorder.chats[1].sessionID)
    }
}
