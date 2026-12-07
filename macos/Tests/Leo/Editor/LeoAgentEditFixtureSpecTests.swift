#if DEBUG
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The DEBUG-only `LEO_AGENT_EDIT_FIXTURE` spec and the steps a capture
/// script posts to it.
struct LeoAgentEditFixtureSpecTests {
    @Test func parsesSpecAndSteps() throws {
        let local = try LeoAgentEditFixtureSpec.parse("local:/tmp/a b.txt?row=scratch").get()
        #expect(local == LeoAgentEditFixtureSpec(host: .local, path: "/tmp/a b.txt", row: "scratch"))
        let remote = try LeoAgentEditFixtureSpec.parse("Dionysus:/home/e/x.swift?row=r1").get()
        #expect(remote.host == .remote("Dionysus"))
        #expect(remote.path == "/home/e/x.swift")
        #expect(try LeoAgentEditFixtureSpec.parse("local:/tmp/a.txt").get().row == nil)

        let steps = ["edit:3:hello: world", "save", "compare", "machine:off", "machine:on"]
            .map { LeoAgentEditFixtureStep.parse($0) }
        #expect(steps == [
            .success(.edit(line: 3, text: "hello: world")), .success(.save), .success(.compare),
            .success(.machine(isEnabled: false)), .success(.machine(isEnabled: true)),
        ])
    }

    @Test func rejectsRelativePath() {
        for spec in ["local:a.txt?row=x", "local:?row=x", "local", ":/tmp/a", "local:../a?row=x"] {
            #expect(throws: LeoAgentEditFixtureError.self) { try LeoAgentEditFixtureSpec.parse(spec).get() }
        }
    }

    @Test func rejectsUnknownStep() {
        for step in ["", "bogus", "edit:x:y", "edit:0:y", "edit:2", "machine:maybe", "save:now"] {
            #expect(throws: LeoAgentEditFixtureError.self) { try LeoAgentEditFixtureStep.parse(step).get() }
        }
    }
}
#endif
