import Combine
import Foundation

@testable import Ghostty
@testable import LeoKit

/// A daemon's turn routes the test programs and inspects.
final class LeoFakeTurnSnapshotsClient: LeoTurnSnapshotsClient, @unchecked Sendable {
    enum Call: Equatable { case list, undo(Int), redo(Int) }

    struct State {
        var list = LeoTurnList(supported: true, root: "/turn-root")
        /// The list once an undo or redo has been asked for, whatever its outcome.
        var listAfterChange: LeoTurnList?
        var listFailure: Error?
        var changeFailure: Error?
        var listGate: LeoDiffGate?
        var changeGate: LeoDiffGate?
    }

    private let lock = NSLock()
    private var state = State()
    private var log: [Call] = []

    init(_ configure: (inout State) -> Void = { _ in }) { configure(&state) }

    var calls: [Call] { lock.withLock { log } }
    var listCalls: Int { calls.filter { $0 == .list }.count }
    var changeCalls: [Call] { calls.filter { $0 != .list } }
    func update(_ body: (inout State) -> Void) { lock.withLock { body(&state) } }

    private func record(_ call: Call) -> State {
        lock.withLock {
            log.append(call)
            return state
        }
    }

    func turns(agent _: String) async throws -> LeoTurnList {
        let snapshot = record(.list)
        if let gate = snapshot.listGate { await gate.wait() }
        if let failure = snapshot.listFailure { throw failure }
        return snapshot.list
    }

    func undoTurn(agent _: String, seq: Int) async throws -> LeoTurnSnapshot { try await change(.undo(seq), seq: seq) }
    func redoTurn(agent _: String, seq: Int) async throws -> LeoTurnSnapshot { try await change(.redo(seq), seq: seq) }

    private func change(_ call: Call, seq: Int) async throws -> LeoTurnSnapshot {
        let snapshot = record(call)
        if let gate = snapshot.changeGate { await gate.wait() }
        lock.withLock { if let after = state.listAfterChange { state.list = after } }
        if let failure = snapshot.changeFailure { throw failure }
        return (snapshot.listAfterChange ?? snapshot.list).turn(seq: seq) ?? LeoTurnFixtures.turn(seq)
    }
}

enum LeoTurnFixtures {
    static func turn(
        _ seq: Int, preview: String = "do it", undoable: Bool = false, undone: Bool = false, redoable: Bool = false,
        shared: Bool = false, running: Bool = false
    ) -> LeoTurnSnapshot {
        LeoTurnSnapshot(
            seq: seq, promptPreview: preview, undoable: undoable, undone: undone, redoable: redoable, shared: shared,
            baselineCommit: "base\(seq)", endCommit: running ? nil : "end\(seq)")
    }

    static func range(_ seq: Int) -> LeoTurnRange { LeoTurnRange(seq: seq, baseline: "base\(seq)", end: "end\(seq)") }

    static func list(_ turns: [LeoTurnSnapshot], root: String? = "/turn-root") -> LeoTurnList {
        LeoTurnList(supported: true, root: root, turns: turns)
    }
}

/// A rig whose model has turn routes: `turnSource` is git at the turn root, `source` the Files root's.
@MainActor
final class LeoTurnRig {
    let turnSource: LeoFakeChangesSource
    let client: LeoFakeTurnSnapshotsClient
    let turnChanges = PassthroughSubject<Void, Never>()
    let base: LeoChangesRig
    /// The roots `turnSource` was asked for.
    private(set) var turnRoots: [String?] = []

    var model: LeoChangesModel { base.model }
    var source: LeoFakeChangesSource { base.source }

    init(
        turns: [LeoTurnSnapshot] = [LeoTurnFixtures.turn(2, undoable: true), LeoTurnFixtures.turn(1)],
        hasClient: Bool = true,
        source: LeoFakeChangesSource = LeoFakeChangesSource(),
        configure: (inout LeoChangesDependencies) -> Void = { _ in }
    ) {
        let turnSource = LeoFakeChangesSource { state in
            state.root = "/turn-root"
            for turn in turns {
                let scope = LeoDiffScope.turn(LeoTurnFixtures.range(turn.seq))
                state.lists[scope] = LeoChangesFixtures.set(
                    [LeoChangesFixtures.listed("turn\(turn.seq).swift")], scope: scope, base: nil)
            }
        }
        let client = LeoFakeTurnSnapshotsClient { $0.list = LeoTurnFixtures.list(turns) }
        self.turnSource = turnSource
        self.client = client
        var roots: (@MainActor (String?) -> Void)?
        let changes = turnChanges.eraseToAnyPublisher()
        base = LeoChangesRig(source) { dependencies in
            if hasClient { dependencies.turns = { LeoAgentTurns(client: client, agent: "alfred") } }
            dependencies.turnSource = { root in
                roots?(root)
                return turnSource
            }
            dependencies.turnChanges = changes
            configure(&dependencies)
        }
        roots = { [weak self] in self?.turnRoots.append($0) }
    }

    /// Opens Changes and waits for the turn list.
    func open() async {
        await model.open()
        await model.settle()
    }
}
