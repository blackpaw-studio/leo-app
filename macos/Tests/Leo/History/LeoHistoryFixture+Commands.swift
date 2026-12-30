import Foundation

@testable import Ghostty

extension LeoHistoryFixture {
    @discardableResult
    func go(_ direction: LeoNavigationHistory.Direction, in window: LeoWindowSession) -> Bool {
        LeoHistoryCommands.go(direction, history: window.history, model: model, terminals: window.terminals, from: window.id)
    }

    /// Lets the tasks a command started run until `isDone`, without the clock.
    func settle(_ isDone: () -> Bool) async {
        for _ in 0 ..< 10_000 where !isDone() { await Task.yield() }
    }

    /// Lets tasks with no visible outcome finish.
    func drain() async {
        for _ in 0 ..< 1000 { await Task.yield() }
    }
}
