#if DEBUG
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The DEBUG-only `LEO_AGENT_EDIT_FIXTURE` spec and the steps a capture
/// script posts to it.
struct LeoAgentEditFixtureSpecTests {
    @Test func parsesLocalAndRemoteSpecs() throws {
        let local = try LeoAgentEditFixtureSpec.parse("local:/tmp/a b.txt?row=scratch").get()
        #expect(local == LeoAgentEditFixtureSpec(host: .local, path: "/tmp/a b.txt", row: "scratch"))
        let remote = try LeoAgentEditFixtureSpec.parse("Dionysus:/home/e/x.swift?row=r1").get()
        #expect(remote.host == .remote("Dionysus"))
        #expect(remote.path == "/home/e/x.swift")
        #expect(try LeoAgentEditFixtureSpec.parse("local:/tmp/a.txt").get().row == nil)
    }

    @Test func parsesEveryStep() {
        let steps = ["edit:3:hello: world", "save", "compare", "choose:agents", "choose:mine", "machine:off", "machine:on"]
            .map { LeoAgentEditFixtureStep.parse($0) }
        #expect(steps == [
            .success(.edit(line: 3, text: "hello: world")), .success(.save), .success(.compare),
            .success(.choose(.theirs)), .success(.choose(.mine)),
            .success(.machine(isEnabled: false)), .success(.machine(isEnabled: true)),
        ])
    }

    @Test func aSequencePrefixOnTheNotificationObjectIsStripped() {
        #expect(LeoAgentEditFixture.stepText(fromNotificationObject: "1796|edit:2:a|b") == "edit:2:a|b")
        #expect(LeoAgentEditFixture.stepText(fromNotificationObject: "save") == "save")
        #expect(LeoAgentEditFixture.stepText(fromNotificationObject: "|save") == "|save")
    }

    @Test func replacesTheFirstAndLastLine() {
        #expect(LeoAgentEditFixtureStep.replacingLine(1, in: "a\nb\nc", with: "X") == "X\nb\nc")
        #expect(LeoAgentEditFixtureStep.replacingLine(3, in: "a\nb\nc\n", with: "X") == "a\nb\nX\n")
    }

    @Test func replacingALineOutOfRangeIsNil() {
        #expect(LeoAgentEditFixtureStep.replacingLine(4, in: "a\nb\nc", with: "X") == nil)
        #expect(LeoAgentEditFixtureStep.replacingLine(0, in: "a", with: "X") == nil)
    }

    @Test func replacingACRLFLineKeepsItsCarriageReturn() {
        #expect(LeoAgentEditFixtureStep.replacingLine(2, in: "a\r\nb\r\nc", with: "X") == "a\r\nX\r\nc")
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

    @Test func waitingForARowFindsItOnALaterTry() async {
        var tries = 0
        var sleeps = 0
        let found = await LeoAgentEditFixture.waitFor(attempts: 5, interval: .milliseconds(1), sleep: { _ in sleeps += 1 },
            find: { () -> String? in
                tries += 1
                return tries == 3 ? "scratch" : nil
            }
        )
        #expect(found == "scratch")
        #expect(sleeps == 2)
    }

    @Test func waitingForARowThatNeverComesGivesUpAfterTheLastTry() async {
        var tries = 0
        let found = await LeoAgentEditFixture.waitFor(attempts: 3, interval: .milliseconds(1), sleep: { _ in },
            find: { () -> String? in
                tries += 1
                return nil
            }
        )
        #expect(found == nil)
        #expect(tries == 3)
    }
}
#endif
