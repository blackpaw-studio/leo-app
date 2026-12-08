#if DEBUG
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoNavigationFixtureSpecTests {
    @Test
    func parsesSpecRejectsRelativePath() throws {
        let spec = try LeoNavigationFixtureSpec.parse("Dionysus:/src/leo-app?row=leo-app&open=macos/A.swift").get()
        #expect(spec == LeoNavigationFixtureSpec(host: .remote("Dionysus"), workspace: "/src/leo-app", row: "leo-app", open: "macos/A.swift"))
        let bare = try LeoNavigationFixtureSpec.parse("local:/tmp/tree").get()
        #expect(bare == LeoNavigationFixtureSpec(host: .local, workspace: "/tmp/tree", row: nil, open: nil))

        #expect(throws: LeoNavigationFixtureError.self) { try LeoNavigationFixtureSpec.parse("local:tmp/tree").get() }
        #expect(throws: LeoNavigationFixtureError.self) { try LeoNavigationFixtureSpec.parse("/tmp/tree").get() }
        #expect(throws: LeoNavigationFixtureError.self) { try LeoNavigationFixtureSpec.parse(":/tmp/tree").get() }
        #expect(throws: LeoNavigationFixtureError.self) { try LeoNavigationFixtureSpec.parse("local:/tmp/tree?bogus=1").get() }
        #expect(throws: LeoNavigationFixtureError.self) { try LeoNavigationFixtureSpec.parse("local:/tmp/tree?open=/abs").get() }
    }

    @Test
    func aQuestionMarkInThePathStaysInThePath() throws {
        let spec = try LeoNavigationFixtureSpec.parse("local:/tmp/what?/tree?open=a.swift").get()
        #expect(spec.workspace == "/tmp/what?/tree")
        #expect(spec.open == "a.swift")
    }

    @Test
    func stepsSplitAtTheFirstColon() throws {
        #expect(try LeoNavigationFixtureStep.parse("quickopen").get() == LeoNavigationFixtureStep(verb: "quickopen", argument: nil))
        #expect(try LeoNavigationFixtureStep.parse("query:name:42").get() == LeoNavigationFixtureStep(verb: "query", argument: "name:42"))
        #expect(try LeoNavigationFixtureStep.parse("query:").get() == LeoNavigationFixtureStep(verb: "query", argument: ""))
        #expect(throws: LeoNavigationFixtureError.self) { try LeoNavigationFixtureStep.parse("").get() }
    }

    @MainActor
    @Test
    func aRegisteredVerbRunsAndAnUnknownOneIsRejected() async {
        let fixture = LeoNavigationFixture(spec: nil)
        var seen: [String?] = []
        fixture.register("ping") { argument in seen.append(argument); return true }

        let ran = await fixture.perform(LeoNavigationFixtureStep(verb: "ping", argument: "x"))
        let unknown = await fixture.perform(LeoNavigationFixtureStep(verb: "nope", argument: nil))

        #expect(ran && seen == ["x"])
        #expect(!unknown)
    }

    @MainActor private final class Driver: LeoQuickOpenDriving {
        var log: [String] = []
        func fixturePresent() async { log.append("present") }
        func fixtureQuery(_ text: String) async { log.append("query:\(text)") }
        func fixtureMove(by delta: Int) { log.append("move:\(delta)") }
        func fixtureAccept(_ target: LeoQuickOpenController.Target) async { log.append("accept:\(target)") }
        func fixtureDismiss() { log.append("dismiss") }
    }

    @MainActor
    @Test
    func quickOpenVerbsDriveThePanel() async {
        let fixture = LeoNavigationFixture(spec: nil)
        let driver = Driver()
        var machine: [Bool] = []
        fixture.registerQuickOpenVerbs(driver: driver, setMachineEnabled: { machine.append($0) })

        for text in ["quickopen", "query:lettabs:44", "move:down", "move:up", "accept", "acceptSide", "reveal", "escape", "machine:off", "machine:on"] {
            let step = try? LeoNavigationFixtureStep.parse(text).get()
            #expect(step != nil)
            if let step { #expect(await fixture.perform(step), "\(text)") }
        }
        let bad = await fixture.perform(LeoNavigationFixtureStep(verb: "move", argument: "sideways"))

        #expect(driver.log == ["present", "query:lettabs:44", "move:1", "move:-1", "accept:editor", "accept:side", "accept:reveal", "dismiss"])
        #expect(machine == [false, true])
        #expect(!bad)
    }
}
#endif
