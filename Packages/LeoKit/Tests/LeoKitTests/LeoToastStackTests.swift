import Foundation
import Testing

@testable import LeoKit

@Suite("LeoToastStack")
struct LeoToastStackTests {
    private func agent(_ name: String) -> LeoToastTarget { .agent(LeoAgentID(host: .local, name: name)) }

    private func toast(_ name: String, kind: LeoToast.Kind = .finished) -> LeoToast {
        LeoToast(target: agent(name), kind: kind, title: "\(name) · localhost", line: "line", postedAt: Date(timeIntervalSince1970: 0))
    }

    @Test("shows at most three, newest first, and counts the overflow")
    func capAndOverflow() {
        var stack = LeoToastStack()
        for (index, name) in ["a", "b", "c", "d", "e"].enumerated() {
            stack.push(toast(name, kind: .needsInput), now: TimeInterval(index))
        }
        #expect(stack.visible.map(\.target) == [agent("e"), agent("d"), agent("c")])
        #expect(stack.overflowCount == 2)
    }

    @Test("auto-dismisses at six seconds, not at 5.9")
    func autoDismiss() {
        var stack = LeoToastStack()
        let item = toast("a")
        stack.push(item, now: 0)
        #expect(stack.tick(now: 5.9).isEmpty)
        #expect(stack.tick(now: 6) == [item.id])
        #expect(stack.visible.isEmpty)
    }

    @Test("hovering pauses the timer and resumes with the remaining time")
    func hoverPauses() {
        var stack = LeoToastStack()
        let item = toast("a")
        stack.push(item, now: 0)
        stack.setHovering(id: item.id, true, now: 4)
        #expect(stack.tick(now: 14).isEmpty)
        #expect(stack.nextDeadline == nil)
        stack.setHovering(id: item.id, false, now: 14)
        #expect(stack.tick(now: 15.9).isEmpty)
        #expect(stack.tick(now: 16) == [item.id])
    }

    @Test("needs-input toasts never expire")
    func needsInputPersists() {
        var stack = LeoToastStack()
        stack.push(toast("a", kind: .needsInput), now: 0)
        #expect(stack.tick(now: 10_000).isEmpty)
        #expect(stack.visible.count == 1)
        #expect(stack.nextDeadline == nil)
    }

    @Test("a toast for the same target replaces the older one and restarts its timer")
    func sameTargetReplaces() {
        var stack = LeoToastStack()
        stack.push(toast("a"), now: 0)
        let newer = toast("a", kind: .errored)
        stack.push(newer, now: 5)
        #expect(stack.visible == [newer])
        #expect(stack.tick(now: 6).isEmpty)
        #expect(stack.tick(now: 11) == [newer.id])
    }

    @Test("an agent target and a chat target for the same agent are separate toasts")
    func chatAndAgentCoexist() {
        var stack = LeoToastStack()
        let id = LeoAgentID(host: .local, name: "a")
        stack.push(LeoToast(target: .agent(id), kind: .finished, title: "t", line: "l", postedAt: .distantPast), now: 0)
        stack.push(LeoToast(target: .chat(id), kind: .chat, title: "t", line: "l", postedAt: .distantPast), now: 0)
        #expect(stack.visible.count == 2)
    }

    @Test("dismiss(target:) clears a needs-input toast; dismiss(id:) removes one")
    func dismissals() {
        var stack = LeoToastStack()
        let waiting = toast("a", kind: .needsInput)
        let done = toast("b")
        stack.push(waiting, now: 0)
        stack.push(done, now: 0)
        stack.dismiss(target: agent("a"))
        #expect(stack.visible == [done])
        stack.dismiss(id: done.id)
        #expect(stack.visible.isEmpty)
    }

    @Test("when a toast expires the next overflowed one moves into view")
    func overflowPromotes() {
        var stack = LeoToastStack()
        stack.push(toast("a"), now: 0)
        for name in ["b", "c", "d"] { stack.push(toast(name, kind: .needsInput), now: 1) }
        #expect(stack.overflowCount == 1)
        #expect(stack.visible.map(\.target) == [agent("d"), agent("c"), agent("b")])
        stack.dismiss(target: agent("d"))
        #expect(stack.visible.map(\.target) == [agent("c"), agent("b"), agent("a")])
        #expect(stack.overflowCount == 0)
    }

    @Test("an overflowed toast's timer runs while it is hidden")
    func hiddenToastsStillExpire() {
        var stack = LeoToastStack()
        let old = toast("a")
        stack.push(old, now: 0)
        for name in ["b", "c", "d"] { stack.push(toast(name, kind: .needsInput), now: 1) }
        #expect(stack.tick(now: 6) == [old.id])
        #expect(stack.overflowCount == 0)
    }

    @Test("nextDeadline is the earliest running timer")
    func nextDeadline() {
        var stack = LeoToastStack()
        stack.push(toast("a"), now: 2)
        stack.push(toast("b"), now: 3)
        #expect(stack.nextDeadline == 8)
    }

    @Test("dismissing by target and kind leaves a toast of another kind, even past the cap")
    func dismissByKind() {
        var stack = LeoToastStack()
        stack.push(toast("a", kind: .needsInput), now: 0)
        for (index, name) in ["b", "c", "d"].enumerated() { stack.push(toast(name), now: TimeInterval(index + 1)) }
        stack.dismiss(target: agent("a"), kind: .finished)
        #expect(stack.overflowCount == 1)
        stack.dismiss(target: agent("a"), kind: .needsInput)
        #expect(stack.overflowCount == 0)
        #expect(stack.visible.map(\.target) == [agent("d"), agent("c"), agent("b")])
    }

    // MARK: Reconciling after a baseline

    private func remote(_ name: String, kind: LeoToast.Kind) -> LeoToast {
        LeoToast(
            target: .agent(LeoAgentID(host: .remote("mars"), name: name)), kind: kind, title: "t", line: "l",
            postedAt: Date(timeIntervalSince1970: 0))
    }

    @Test("a baseline drops needs-input toasts of agents no longer waiting, on that host only")
    func baselineDropsAnsweredNeedsInput() {
        var stack = LeoToastStack()
        stack.push(remote("answered", kind: .needsInput), now: 0)
        stack.push(remote("waiting", kind: .needsInput), now: 0)
        stack.push(remote("done", kind: .finished), now: 0)
        stack.push(toast("other-host", kind: .needsInput), now: 0)

        stack.dismissNeedsInput(on: .remote("mars"), exceptWaiting: ["waiting"])

        let remaining = Set(stack.visible.map(\.target))
        #expect(remaining == [
            .agent(LeoAgentID(host: .remote("mars"), name: "waiting")),
            .agent(LeoAgentID(host: .remote("mars"), name: "done")),
            agent("other-host"),
        ])
    }

    @Test("agents missing from the list lose every toast, chat included, on that host only")
    func deletedAgentsLoseAllToasts() {
        var stack = LeoToastStack()
        let gone = LeoAgentID(host: .remote("mars"), name: "gone")
        stack.push(remote("gone", kind: .needsInput), now: 0)
        stack.push(LeoToast(target: .chat(gone), kind: .chat, title: "t", line: "l", postedAt: .distantPast), now: 0)
        stack.push(remote("kept", kind: .finished), now: 0)
        stack.push(toast("gone", kind: .needsInput), now: 0)  // same name, other host

        stack.dismissAgents(on: .remote("mars"), exceptListed: ["kept"])

        #expect(Set(stack.visible.map(\.target)) == [
            .agent(LeoAgentID(host: .remote("mars"), name: "kept")), agent("gone"),
        ])
    }
}
