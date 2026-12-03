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

    @Test("The instructions mention every kasetctl verb")
    func mentionsVerbs() {
        for verb in KasetctlArguments.verbs {
            #expect(DiggerPrompts.grokInstructions.contains("kasetctl \(verb)") || DiggerPrompts.grokInstructions.contains("| \(verb)"), "\(verb)")
        }
    }

    @Test("The Claude guide mentions every kasetctl verb")
    func claudeGuideMentionsVerbs() {
        for verb in KasetctlArguments.verbs where verb != "status" {
            #expect(DiggerPrompts.claudeToolGuide.contains(verb), "\(verb)")
        }
    }

    @Test("The prompts carry the hard rules")
    func hardRules() {
        #expect(DiggerPrompts.systemPrompt.contains("Never invent"))
        #expect(DiggerPrompts.systemPrompt.contains("never buys anything"))
        #expect(DiggerPrompts.systemPrompt.contains("confirmation"))
        #expect(DiggerPrompts.grokInstructions.contains("kaset_not_running"))
        #expect(DiggerPrompts.grokInstructions.contains("automation_denied"))
    }
}
