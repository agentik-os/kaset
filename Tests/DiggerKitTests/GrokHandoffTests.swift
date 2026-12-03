import DiggerKit
import Foundation
import Testing

@Suite("Grok Bot handoff")
struct GrokHandoffTests {
    private let agent = GrokHandoff.defaultAgentID

    @Test("Constants")
    func constants() {
        #expect(GrokHandoff.bundleIdentifier == "com.anysphere.sand")
        #expect(GrokHandoff.defaultAgentID == "b659b8b2-8277-4301-99e6-d3b1699294ab")
    }

    @Test("Exact prompt URL for a short text")
    func shortText() {
        let url = GrokHandoff.promptURL(agentID: self.agent, text: "  Dig: \"Basic Channel\" & more?  ")
        #expect(url?.absoluteString ==
            "grokbot://app/v1/prompt?id=b659b8b2-8277-4301-99e6-d3b1699294ab&text=Dig%3A%20%22Basic%20Channel%22%20%26%20more%3F")
    }

    @Test("Agent URL")
    func agentURL() {
        #expect(GrokHandoff.agentURL(agentID: self.agent)?.absoluteString == "grokbot://app/v1/agent?id=b659b8b2-8277-4301-99e6-d3b1699294ab")
        #expect(GrokHandoff.agentURL(agentID: "bad id") == nil)
    }

    @Test("Text is trimmed to 1000 characters at a word boundary")
    func textLimit() throws {
        let text = Array(repeating: "crate", count: 400).joined(separator: " ")
        let url = try #require(GrokHandoff.promptURL(agentID: self.agent, text: text))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let decoded = try #require(components.queryItems?.first { $0.name == "text" }?.value)
        #expect(decoded.utf16.count <= 1000)
        #expect(decoded.hasSuffix("crate…"))
        #expect(url.absoluteString.utf8.count <= 2048)
    }

    @Test("Long non-ASCII text stays under the 2048-character URL limit")
    func urlLimit() throws {
        let text = String(repeating: "é ", count: 900)
        let url = try #require(GrokHandoff.promptURL(agentID: self.agent, text: text))
        #expect(url.absoluteString.utf8.count <= 2048)
        #expect(url.absoluteString.hasSuffix("%E2%80%A6"))
    }

    @Test("Empty text and bad agent ids give nil")
    func invalid() {
        #expect(GrokHandoff.promptURL(agentID: self.agent, text: "   \n ") == nil)
        #expect(GrokHandoff.promptURL(agentID: "", text: "x") == nil)
        #expect(GrokHandoff.promptURL(agentID: "a/b", text: "x") == nil)
        #expect(GrokHandoff.promptURL(agentID: String(repeating: "a", count: 129), text: "x") == nil)
        #expect(GrokHandoff.promptURL(agentID: "agént", text: "x") == nil)
        #expect(GrokHandoff.isValidAgentID(String(repeating: "a", count: 128)))
    }
}
