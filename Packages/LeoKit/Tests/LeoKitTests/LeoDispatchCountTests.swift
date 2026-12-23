import Testing

@testable import LeoKit

/// How many of an agent's listed dispatches are running, and which number to show.
struct LeoDispatchCountTests {
    private func dispatch(_ id: String, _ status: String, stalled: Bool = false) -> LeoDispatch {
        LeoDispatch(id: id, status: status, stalled: stalled)
    }

    @Test func aStalledDispatchIsListedButNotCountedAsRunning() {
        let count = LeoDispatchCount([dispatch("a", "running"), dispatch("b", "running", stalled: true), dispatch("c", "idle")])
        #expect(count.running == 1)
        #expect(count.listed == 3)
        #expect(count.badge == .running(1))
        #expect(count.summary == "1 of 3 running")
    }

    @Test(arguments: ["idle", "settling", "queued"]) func withNoneRunningTheListedNumberShows(status: String) {
        let count = LeoDispatchCount([dispatch("a", status), dispatch("b", "running", stalled: true)])
        #expect(count.badge == .listed(2))
        #expect(count.summary == "2 open")
        #expect(count.spoken == "2 dispatches open")
    }

    @Test func noDispatchesShowNothing() {
        let count = LeoDispatchCount([])
        #expect(count.badge == nil)
        #expect(count.spoken == nil)
    }

    @Test func allRunningDropsTheTotal() {
        let count = LeoDispatchCount([dispatch("a", "running")])
        #expect(count.summary == "1 running")
        #expect(count.spoken == "1 dispatch running")
    }

    @Test func pluralsReadAsPlurals() {
        let count = LeoDispatchCount([dispatch("a", "running"), dispatch("b", "running")])
        #expect(count.summary == "2 running")
        #expect(count.spoken == "2 dispatches running")
        #expect(LeoDispatchCount([dispatch("a", "idle")]).spoken == "1 dispatch open")
    }
}
