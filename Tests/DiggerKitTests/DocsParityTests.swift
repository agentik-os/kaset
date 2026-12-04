import DiggerKit
import Foundation
import Testing

@Suite("DIGGER docs parity")
struct DocsParityTests {
    private func doc() throws -> String {
        try String(contentsOf: DiggerFixtures.repositoryRoot.appendingPathComponent("docs/digger-kaset.md"), encoding: .utf8)
    }

    @Test("docs/digger-kaset.md contains the Grok instructions verbatim")
    func containsInstructions() throws {
        #expect(try self.doc().contains(DiggerPrompts.grokInstructions))
    }

    @Test("The instructions mention every kasetctl verb an agent uses")
    func mentionsVerbs() {
        for verb in KasetctlArguments.agentVerbs {
            #expect(DiggerPrompts.grokInstructions.contains("kasetctl \(verb)") || DiggerPrompts.grokInstructions.contains("| \(verb)"), "\(verb)")
        }
    }

    @Test("The Claude guide mentions every kasetctl verb")
    func claudeGuideMentionsVerbs() {
        for verb in KasetctlArguments.agentVerbs where verb != "status" {
            #expect(DiggerPrompts.claudeToolGuide.contains(verb), "\(verb)")
        }
    }

    @Test("mcp is a transport verb that the docs describe")
    func mcpVerb() throws {
        #expect(KasetctlArguments.verbs.contains("mcp"))
        #expect(!KasetctlArguments.agentVerbs.contains("mcp"))
        #expect(KasetctlArguments.usage.contains("mcp"))
        #expect(try self.doc().contains("kasetctl mcp"))
    }

    @Test("Every tool is documented in docs/digger-kaset.md")
    func toolsDocumented() throws {
        let doc = try self.doc()
        for tool in DiggerTool.allCases {
            #expect(doc.contains("`\(tool.rawValue)`"), "\(tool.rawValue)")
        }
    }

    @Test("The Codex guide limits Codex to the kaset MCP tools")
    func codexGuide() {
        #expect(DiggerPrompts.codexToolGuide.contains("kaset MCP tools"))
        #expect(DiggerPrompts.codexToolGuide.contains("no shell"))
        #expect(DiggerPrompts.codexToolGuide.contains("like_current"))
    }

    @Test("The prompts carry the hard rules")
    func hardRules() {
        #expect(DiggerPrompts.systemPrompt.contains("Never invent"))
        #expect(DiggerPrompts.systemPrompt.contains("never buys anything"))
        #expect(DiggerPrompts.systemPrompt.contains("confirmation"))
        #expect(DiggerPrompts.systemPrompt.contains("memory_search"))
        #expect(DiggerPrompts.systemPrompt.contains("data_chores"))
        #expect(DiggerPrompts.systemPrompt.contains("Never claim the user liked"))
        #expect(DiggerPrompts.grokInstructions.contains("Never claim the user liked"))
        #expect(DiggerPrompts.grokInstructions.contains("--reason"))
        #expect(DiggerPrompts.grokInstructions.contains("kaset_not_running"))
        #expect(DiggerPrompts.grokInstructions.contains("automation_denied"))
    }
}
