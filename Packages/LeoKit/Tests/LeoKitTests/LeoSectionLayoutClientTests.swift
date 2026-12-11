import Foundation
import Testing

@testable import LeoKit

/// A socket transport that answers each request with the next of `sequence`
/// (then the last), recording requests and the socket they went to.
actor FakeSocketTransport: LeoDaemonTransport {
    private var queued: [(Int, String)]
    private let last: (Int, String)
    private(set) var requests: [LeoHTTPRequest] = []
    private(set) var socketPaths: [String] = []

    init(sequence: [(Int, String)]) {
        queued = sequence
        last = sequence.last ?? (200, #"{"ok":true}"#)
    }

    func send(_ request: LeoHTTPRequest, socketPath: String, timeout _: TimeInterval) async throws -> LeoHTTPResponse {
        requests.append(request)
        socketPaths.append(socketPath)
        let next = queued.isEmpty ? last : queued.removeFirst()
        return LeoHTTPResponse(status: next.0, body: Data(next.1.utf8))
    }
}

struct LeoSectionLayoutClientTests {
    static let idA = LeoSectionOperationTests.idA
    static let idB = LeoSectionOperationTests.idB
    static let idC = LeoSectionOperationTests.idC

    static func sectionJSON(_ id: String, _ name: String, _ agents: [String] = []) -> String {
        let list = agents.map { "\"\($0)\"" }.joined(separator: ",")
        return #"{"id":"\#(id)","name":"\#(name)","density":"rows","agents":[\#(list)]}"#
    }

    static func ok(rev: Int, _ sections: [String]) -> (Int, String) {
        (200, #"{"ok":true,"data":{"rev":\#(rev),"sections":[\#(sections.joined(separator: ","))]}}"#)
    }

    static func conflict(rev: Int, _ sections: [String]) -> (Int, String) {
        (409, #"{"ok":false,"code":"conflict","error":"stale base_rev","data":{"rev":\#(rev),"sections":[\#(sections.joined(separator: ","))]}}"#)
    }

    static let invalid = (400, #"{"ok":false,"code":"invalid_layout","error":"section name too long"}"#)

    static let stored = LeoSectionLayout(rev: 7, sections: [LeoAgentSection(id: idA, name: "A", density: .rows, agents: ["x"])])

    /// One client per transport; both answer the same script.
    enum Wire: String, CaseIterable, Sendable {
        case socket, web

        var path: String { self == .socket ? "/sidebar/layout" : "/api/v1/sidebar/layout" }

        func client(_ script: [(Int, String)]) -> (client: any LeoSectionLayoutClient, requests: @Sendable () async -> [LeoHTTPRequest]) {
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

    // MARK: transport

    @Test(arguments: Wire.allCases)
    func fetchReadsTheLayoutFromItsRoute(wire: Wire) async throws {
        let (client, requests) = wire.client([Self.ok(rev: 7, [Self.sectionJSON(Self.idA, "A", ["x"])])])

        #expect(try await client.fetchLayout() == Self.stored)
        let sent = try #require(await requests().first)
        #expect(sent.method == "GET" && sent.path == wire.path && sent.body == nil)
    }

    /// 404: an old daemon. 503: a daemon whose layout store failed at boot,
    /// which still advertises the flag.
    @Test(arguments: Wire.allCases, [404, 503])
    func fetchOfADaemonWithoutALayoutIsNilNotAnError(wire: Wire, status: Int) async throws {
        let (client, _) = wire.client([(status, #"{"ok":false,"error":"unavailable"}"#)])
        #expect(try await client.fetchLayout() == nil)
    }

    @Test(arguments: Wire.allCases)
    func fetchOfOtherFailuresStillThrows(wire: Wire) async {
        let (client, _) = wire.client([(500, #"{"ok":false,"error":"boom"}"#)])
        await #expect(throws: LeoDaemonError.self) { _ = try await client.fetchLayout() }
    }

    @Test(arguments: Wire.allCases)
    func putSendsBaseRevAndSectionsAndReturnsTheStoredLayout(wire: Wire) async throws {
        let (client, requests) = wire.client([Self.ok(rev: 8, [Self.sectionJSON(Self.idA, "A", ["x"])])])
        let sections = Self.stored.sections

        let result = try await client.putLayout(baseRev: 7, sections: sections)

        #expect(result.rev == 8 && result.sections == sections)
        let sent = try #require(await requests().first)
        #expect(sent.method == "PUT" && sent.path == wire.path)
        let body = try JSONDecoder().decode(LeoSectionLayoutPutBody.self, from: try #require(sent.body))
        #expect(body == LeoSectionLayoutPutBody(baseRev: 7, sections: sections))
    }

    @Test(arguments: Wire.allCases)
    func aStaleBaseRevIsAConflictCarryingTheServerLayout(wire: Wire) async {
        let (client, _) = wire.client([Self.conflict(rev: 9, [Self.sectionJSON(Self.idB, "B")])])
        let server = LeoSectionLayout(rev: 9, sections: [LeoAgentSection(id: Self.idB, name: "B", density: .rows)])

        await #expect(throws: LeoSectionLayoutError.conflict(current: server)) {
            _ = try await client.putLayout(baseRev: 7, sections: [])
        }
    }

    @Test(arguments: Wire.allCases)
    func aRejectedLayoutSurfacesTheDaemonsMessage(wire: Wire) async {
        let (client, _) = wire.client([Self.invalid])
        await #expect(throws: LeoDaemonError.daemon(code: "invalid_layout", message: "section name too long", matches: [])) {
            _ = try await client.putLayout(baseRev: 7, sections: [])
        }
    }

    // MARK: apply rules

    @Test(arguments: Wire.allCases)
    func applyRulesPostsAndReturnsWhatWasPlaced(wire: Wire) async throws {
        let body = #"{"ok":true,"data":{"placed":[{"agent":"incident-db","section":"Incident"}],"created_sections":["Incident"]}}"#
        let (client, requests) = wire.client([(200, body)])

        let result = try await client.applySectionRules()

        #expect(result == LeoSectionRulesResult(placed: [.init(agent: "incident-db", section: "Incident")], createdSections: ["Incident"]))
        let sent = try #require(await requests().first)
        #expect(sent.method == "POST" && sent.path == wire.path + "/apply-rules")
    }

    @Test(arguments: Wire.allCases)
    func applyRulesToleratesEmptyOrMissingArrays(wire: Wire) async throws {
        let (client, _) = wire.client([(200, #"{"ok":true,"data":{"placed":[],"created_sections":null}}"#)])
        #expect(try await client.applySectionRules() == LeoSectionRulesResult(placed: [], createdSections: []))
    }

    @Test(arguments: Wire.allCases, [(503, "unavailable"), (422, "invalid_layout")])
    func applyRulesFailuresSurfaceTheDaemonsError(wire: Wire, failure: (Int, String)) async {
        let (client, _) = wire.client([(failure.0, #"{"ok":false,"code":"\#(failure.1)","error":"nope"}"#)])
        await #expect(throws: LeoDaemonError.daemon(code: failure.1, message: "nope", matches: [])) {
            _ = try await client.applySectionRules()
        }
    }

    @Test func sectionRulesIsAdvertisedByItsFlag() {
        #expect(LeoDaemonFeatures(["section_rules"]).contains(.sectionRules))
        #expect(!LeoDaemonFeatures(["sidebar_layout"]).contains(.sectionRules))
    }

    // MARK: writer

    private static let renameA = LeoSectionOperation.rename(id: idA, name: "Renamed")
    private static let writer = LeoSectionLayoutWriter()

    @Test(arguments: Wire.allCases)
    func writerSendsTheEditedLayoutAgainstTheCurrentRev(wire: Wire) async throws {
        let (client, requests) = wire.client([Self.ok(rev: 8, [Self.sectionJSON(Self.idA, "Renamed", ["x"])])])

        let result = try await Self.writer.apply(Self.renameA, to: Self.stored, via: client)

        #expect(result.rev == 8 && result.sections.first?.name == "Renamed")
        let sent = try await requests()
        #expect(sent.count == 1)
        let body = try JSONDecoder().decode(LeoSectionLayoutPutBody.self, from: try #require(sent.first?.body))
        #expect(body.baseRev == 7 && body.sections.first?.name == "Renamed")
    }

    @Test(arguments: Wire.allCases)
    func writerReappliesOperationOnConflictAndRetriesOnce(wire: Wire) async throws {
        let serverSections = [Self.sectionJSON(Self.idA, "A", ["x"]), Self.sectionJSON(Self.idB, "Other client's", ["y"])]
        let (client, requests) = wire.client([
            Self.conflict(rev: 9, serverSections),
            Self.ok(rev: 10, [Self.sectionJSON(Self.idA, "Renamed", ["x"]), Self.sectionJSON(Self.idB, "Other client's", ["y"])]),
        ])

        let result = try await Self.writer.apply(Self.renameA, to: Self.stored, via: client)

        #expect(result.rev == 10)
        let sent = try await requests()
        #expect(sent.count == 2)
        let retry = try JSONDecoder().decode(LeoSectionLayoutPutBody.self, from: try #require(sent.last?.body))
        #expect(retry.baseRev == 9)
        #expect(retry.sections.map(\.name) == ["Renamed", "Other client's"])
    }

    @Test(arguments: Wire.allCases)
    func aSecondConflictThrowsCarryingTheServerLayout(wire: Wire) async throws {
        let (client, requests) = wire.client([
            Self.conflict(rev: 9, [Self.sectionJSON(Self.idA, "A")]),
            Self.conflict(rev: 11, [Self.sectionJSON(Self.idA, "Theirs")]),
        ])
        let theirs = LeoSectionLayout(rev: 11, sections: [LeoAgentSection(id: Self.idA, name: "Theirs", density: .rows)])

        await #expect(throws: LeoSectionLayoutError.retryFailed(server: theirs)) {
            _ = try await Self.writer.apply(Self.renameA, to: Self.stored, via: client)
        }
        #expect(try await requests().count == 2)
    }

    @Test(arguments: Wire.allCases)
    func aRejectedLayoutIsNotRetried(wire: Wire) async throws {
        let (client, requests) = wire.client([Self.invalid])
        await #expect(throws: LeoDaemonError.daemon(code: "invalid_layout", message: "section name too long", matches: [])) {
            _ = try await Self.writer.apply(Self.renameA, to: Self.stored, via: client)
        }
        #expect(try await requests().count == 1)
    }

    @Test(arguments: Wire.allCases)
    func anOperationInvalidAfterTheConflictThrowsTheServerLayoutWithoutRetrying(wire: Wire) async throws {
        let (client, requests) = wire.client([Self.conflict(rev: 9, [Self.sectionJSON(Self.idB, "B")])])
        let server = LeoSectionLayout(rev: 9, sections: [LeoAgentSection(id: Self.idB, name: "B", density: .rows)])

        await #expect(throws: LeoSectionLayoutError.reapplyFailed(.sectionMissing(Self.idA), server: server)) {
            _ = try await Self.writer.apply(Self.renameA, to: Self.stored, via: client)
        }
        #expect(try await requests().count == 1)
    }

    @Test(arguments: Wire.allCases)
    func anOperationThatBreaksALimitOnTheServerLayoutAlsoCarriesIt(wire: Wire) async throws {
        let twenty = (0..<20).map { Self.sectionJSON(UUID().uuidString, "S\($0)") }
        let (client, requests) = wire.client([Self.conflict(rev: 9, twenty)])
        let create = LeoSectionOperation.create(id: Self.idC, name: "One more", density: .rows, agents: [], index: nil)

        do {
            _ = try await Self.writer.apply(create, to: Self.stored, via: client)
            Issue.record("expected the write to fail")
        } catch LeoSectionLayoutError.reapplyFailed(let reason, let server) {
            #expect(reason == .tooManySections)
            #expect(server.rev == 9 && server.sections.count == 20)
        }
        #expect(try await requests().count == 1)
    }

    @Test(arguments: Wire.allCases)
    func anOperationInvalidLocallyNeverReachesTheWire(wire: Wire) async throws {
        let (client, requests) = wire.client([Self.ok(rev: 8, [])])

        await #expect(throws: LeoSectionError.invalidName) {
            _ = try await Self.writer.apply(.rename(id: Self.idA, name: "   "), to: Self.stored, via: client)
        }
        #expect(try await requests().isEmpty)
    }
}
