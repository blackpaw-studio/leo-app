import Foundation
import Testing

@testable import LeoKit

struct LeoTurnSnapshotsClientTests {
    static func turnJSON(seq: Int, extra: String = "") -> String {
        """
        {"seq":\(seq),"prompt_preview":"fix it","started_at":"2026-12-21T10:00:00Z","ended_at":"2026-12-21T10:05:00Z",\
        "outcome":"completed","baseline":"prompt","files_changed":2,"additions":5,"deletions":1,"undoable":true,\
        "undone":false,"redoable":false,"shared":true,"baseline_commit":"aaa111","end_commit":"bbb222"\(extra)}
        """
    }

    static func list(_ turns: [String], extra: String = #""root":"/work/repo","#) -> (Int, String) {
        (200, #"{"ok":true,"data":{"supported":true,\#(extra)"turns":[\#(turns.joined(separator: ","))]}}"#)
    }

    enum Wire: String, CaseIterable, Sendable {
        case socket, web

        func client(_ script: [(Int, String)]) -> (client: any LeoTurnSnapshotsClient, requests: @Sendable () async -> [LeoHTTPRequest]) {
            switch self {
            case .socket:
                let transport = FakeSocketTransport(sequence: script)
                return (LeoSocketDaemonClient(socketPath: "/tmp/leo.sock", transport: transport), { await transport.requests })
            case .web:
                let transport = FakeWebTransport(sequence: script)
                return (LeoWebDaemonClient(transport: transport), { await transport.requests })
            }
        }
    }

    // MARK: list

    @Test(arguments: Wire.allCases)
    func listDecodesFromItsRoute(wire: Wire) async throws {
        let (client, requests) = wire.client([Self.list([Self.turnJSON(seq: 3)])])

        let list = try await client.turns(agent: "alpha")

        #expect(list.supported && list.root == "/work/repo")
        let turn = try #require(list.turns.first)
        #expect(turn.seq == 3 && turn.promptPreview == "fix it" && turn.outcome == .completed)
        #expect(turn.filesChanged == 2 && turn.additions == 5 && turn.deletions == 1)
        #expect(turn.undoable && !turn.undone && !turn.redoable && turn.shared && !turn.isRunning)
        #expect(turn.baselineCommit == "aaa111" && turn.endCommit == "bbb222")
        #expect(turn.startedAt == Date(timeIntervalSince1970: 1_797_847_200))
        let sent = try #require(await requests().first)
        #expect(sent.method == "GET" && sent.path == "/api/v1/agents/alpha/turns")
    }

    @Test func aRunningTurnHasNoEndCommitAndAMissingRootIsNil() async throws {
        let running = #"{"seq":4,"outcome":"running","baseline_commit":"ccc333"}"#
        let (client, _) = Wire.socket.client([Self.list([running], extra: "")])

        let list = try await client.turns(agent: "alpha")

        #expect(list.root == nil)
        let turn = try #require(list.turns.first)
        #expect(turn.isRunning && turn.endCommit == nil && turn.endedAt == nil && turn.startedAt == nil)
        #expect(turn.promptPreview == "" && turn.filesChanged == 0)
        #expect(!turn.undoable && !turn.undone && !turn.redoable && !turn.shared)
    }

    @Test func anUnknownOutcomeOrReasonStillDecodes() async throws {
        let odd = Self.turnJSON(seq: 1).replacingOccurrences(of: "\"completed\"", with: "\"melted\"")
        let (client, _) = Wire.socket.client([Self.list([odd])])
        #expect(try await client.turns(agent: "alpha").turns.first?.outcome == LeoTurnSnapshot.Outcome(rawValue: "melted"))

        let (unsupported, _) = Wire.socket.client([(200, #"{"ok":true,"data":{"supported":false,"reason":"phase_of_moon"}}"#)])
        let list = try await unsupported.turns(agent: "alpha")
        #expect(!list.supported && list.reason == "phase_of_moon" && list.turns.isEmpty)
    }

    // MARK: undo and redo

    @Test(arguments: Wire.allCases)
    func undoAndRedoPostToTheirRoutesAndReturnTheTurn(wire: Wire) async throws {
        let ok = (200, #"{"ok":true,"data":{"turn":\#(Self.turnJSON(seq: 7))}}"#)
        let (client, requests) = wire.client([ok, ok])

        #expect(try await client.undoTurn(agent: "alpha", seq: 7).seq == 7)
        #expect(try await client.redoTurn(agent: "alpha", seq: 7).seq == 7)

        let sent = await requests()
        #expect(sent.map(\.method) == ["POST", "POST"])
        #expect(sent.map(\.path) == ["/api/v1/agents/alpha/turns/7/undo", "/api/v1/agents/alpha/turns/7/redo"])
    }

    @Test func theAgentNameIsEncodedAsOnePathSegment() async throws {
        let (client, requests) = Wire.web.client([Self.list([])])

        _ = try await client.turns(agent: "a b/../c")

        #expect(await requests().first?.path == "/api/v1/agents/a%20b%2F..%2Fc/turns")
        await #expect(throws: LeoDaemonError.self) { _ = try await client.turns(agent: "") }
    }

    static let errors: [(Int, String, LeoTurnError)] = [
        (409, #"{"ok":false,"code":"drifted","data":{"paths":["a.txt","b/c"]}}"#, .drifted(paths: ["a.txt", "b/c"])),
        (409, #"{"ok":false,"code":"not_undoable","error":"no"}"#, .notUndoable),
        (409, #"{"ok":false,"code":"not_redoable"}"#, .notRedoable()),
        (409, #"{"ok":false,"code":"not_redoable","error":""}"#, .notRedoable()),
        (409, #"{"ok":false,"code":"not_redoable","error":"a restore is still finishing"}"#, .notRedoable(message: "a restore is still finishing")),
        (409, #"{"ok":false,"code":"running"}"#, .running),
        (422, #"{"ok":false,"code":"unsupported","data":{"reason":"harness"}}"#, .unsupported(reason: "harness")),
        (500, #"{"ok":false,"code":"partial","data":{"paths":["x"]}}"#, .partial(paths: ["x"])),
        (500, #"{"ok":false,"code":"partial"}"#, .partial(paths: []))
    ]

    @Test(arguments: Wire.allCases, errors)
    func eachErrorCodeMapsToItsCase(wire: Wire, reply: (Int, String, LeoTurnError)) async {
        let (client, _) = wire.client([(reply.0, reply.1)])
        await #expect(throws: reply.2) { _ = try await client.undoTurn(agent: "alpha", seq: 1) }
    }

    @Test func aRefusedRedoSaysWhatTheDaemonSaysElseItsOwnWords() {
        #expect(LeoTurnError.notRedoable(message: "a restore is still finishing").localizedDescription == "a restore is still finishing")
        #expect(LeoTurnError.notRedoable().localizedDescription == "This undo can't be redone.")
    }

    @Test(arguments: [(404, "not found"), (500, #"{"ok":false,"error":"boom"}"#), (409, #"{"ok":false,"code":"other"}"#)])
    func anyOtherFailureStaysADaemonError(status: Int, body: String) async {
        let (client, _) = Wire.socket.client([(status, body)])
        await #expect(throws: LeoDaemonError.self) { _ = try await client.redoTurn(agent: "alpha", seq: 1) }
    }

    // MARK: event and capability

    @Test func theTurnsChangedEventDecodes() {
        let frame = LeoSSEEvent(name: "agent_turns_changed", data: #"{"seq":9,"agent":"alpha"}"#, id: nil)
        #expect(LeoActivityClient.decode(frame) == .agentTurnsChanged(seq: 9, agent: "alpha"))
        #expect(LeoActivityClient.decode(frame)?.sequence == 9)
    }

    @Test(arguments: [#"{"seq":9}"#, #"{"seq":9,"agent":""}"#, #"{"seq":9,"agent":4}"#])
    func aMalformedTurnsChangedEventOnlyAdvancesTheSequence(payload: String) {
        let frame = LeoSSEEvent(name: "agent_turns_changed", data: payload, id: nil)
        #expect(LeoActivityClient.decode(frame) == .other(seq: 9, type: "agent_turns_changed"))
    }

    @Test func theTurnSnapshotsFeatureIsRead() {
        #expect(LeoDaemonFeatures(["turn_snapshots"]).contains(.turnSnapshots))
        #expect(!LeoDaemonFeatures(["bridge_turns"]).contains(.turnSnapshots))
    }
}
