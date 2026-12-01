import Foundation
import Testing

@testable import LeoKit

/// A scripted daemon: it enforces `If-Match` like the real one and records every call.
private actor ScriptedSetupAPI: LeoSetupConfigAPI {
    private(set) var calls: [String] = []
    private(set) var ifMatches: [String] = []
    private var revisionNumber = 1
    private var failures: [String: any Error] = [:]
    private var conflictsOnce: Set<String> = []
    private var conflictsAlways: Set<String> = []
    private var templates: Set<String>
    private var configured: Bool
    /// The new daemon's `POST profiles` creates an absent `delegation:` block; an old one answers 404.
    private let createsDelegationBlock: Bool
    private var profiles: Set<String> = []
    private var roles: Set<String> = []
    private var restart = LeoConfigRestartRequired(service: false, agents: true)

    init(templates: Set<String> = ["assistant"], delegationConfigured: Bool = true, createsDelegationBlock: Bool = true) {
        self.templates = templates
        configured = delegationConfigured
        self.createsDelegationBlock = createsDelegationBlock
    }

    var revision: String { "r\(revisionNumber)" }

    func fail(_ call: String, with error: any Error) { failures[call] = error }
    func conflictOnce(_ call: String) { conflictsOnce.insert(call) }
    func conflictAlways(_ call: String) { conflictsAlways.insert(call) }
    func externalChange(templates added: [String] = []) {
        templates.formUnion(added)
        revisionNumber += 1
    }
    func clearFailure(_ call: String) { failures[call] = nil }

    private func write(_ call: String, ifMatch: String, apply: () -> Void = {}) throws -> LeoSetupWriteReply {
        calls.append(call)
        ifMatches.append(ifMatch)
        if isDelegationWrite(call), !configured {
            guard call.hasPrefix("addProfile:"), createsDelegationBlock else {
                throw LeoDaemonError.daemon(code: "delegation_not_configured", message: "delegation not configured", matches: [])
            }
            configured = true
        }
        if conflictsAlways.contains(call) || conflictsOnce.remove(call) != nil {
            revisionNumber += 1
            throw LeoConfigError.conflict(currentRevision: revision)
        }
        if let error = failures[call] { throw error }
        guard ifMatch == revision else { throw LeoConfigError.conflict(currentRevision: revision) }
        apply()
        revisionNumber += 1
        return LeoSetupWriteReply(revision: revision, restartRequired: restart)
    }

    private func isDelegationWrite(_ call: String) -> Bool {
        ["addProfile:", "addRole:", "setCell:", "useFor:"].contains { call.hasPrefix($0) }
    }

    func currentRevision() async throws -> String { calls.append("revision"); return revision }
    func templateNames() async throws -> Set<String> { calls.append("templates"); return templates }
    func delegation() async throws -> LeoDelegationDocument {
        calls.append("delegation")
        return LeoDelegationDocument(
            revision: revision, configured: configured,
            roles: roles.map { LeoDelegationRole(name: $0) }, profiles: profiles.map { LeoDelegationProfile(name: $0) }
        )
    }

    func addTemplate(name: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("addTemplate:\(name)", ifMatch: ifMatch) { templates.insert(name) }
    }
    func updateTemplate(name: String, values: [String: LeoConfigValue], ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("updateTemplate:\(name):\(values.keys.sorted().joined(separator: ","))", ifMatch: ifMatch)
    }
    func addProfile(_ name: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("addProfile:\(name)", ifMatch: ifMatch) { profiles.insert(name) }
    }
    func addRole(name: String, template: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("addRole:\(name)", ifMatch: ifMatch) { roles.insert(name) }
    }
    func setCell(profile: String, role: String, target: LeoDelegationTarget, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("setCell:\(profile):\(role)", ifMatch: ifMatch)
    }
    func setRoleUseFor(role: String, text: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("useFor:\(role)", ifMatch: ifMatch)
    }
}

private actor SpawnRecorder {
    private(set) var requests: [LeoSpawnRequest] = []
    var error: (any Error)?
    func setError(_ error: (any Error)?) { self.error = error }
    func spawn(_ request: LeoSpawnRequest) throws -> LeoAgent {
        requests.append(request)
        if let error { throw error }
        return LeoAgent(name: request.name ?? "agent", template: request.template)
    }
}

private actor ProgressLog {
    private(set) var events: [String] = []
    func record(_ index: Int, _ state: LeoSetupItemState) { events.append("\(index):\(state.label)") }
}

private extension LeoSetupItemState {
    var label: String {
        switch self {
        case .pending: "pending"
        case .running: "running"
        case .done: "done"
        case .skipped: "skipped"
        case .failed: "failed"
        }
    }
}

struct LeoSetupExecutorTests {
    private static let codingValues: [String: LeoConfigValue] = ["harness": .string("claude"), "model": .string("sonnet")]
    private static let review = LeoDelegationTarget(template: "leo-codex-reader", effort: "high")

    private let spawner = SpawnRecorder()

    private func executor(_ api: ScriptedSetupAPI, tracker: LeoConfigRevisionTracker = LeoConfigRevisionTracker()) -> LeoSetupExecutor {
        LeoSetupExecutor(api: api, revisions: tracker, spawn: { [spawner] in try await spawner.spawn($0) })
    }

    private let fullRun: [LeoSetupWrite] = [
        .createTemplate("coding"),
        .setTemplateValues(name: "coding", values: codingValues),
        .addProfile("balanced"),
        .addRole(name: "review", template: "leo-codex-reader"),
        .setCell(profile: "balanced", role: "review", target: review),
        .setRoleUseFor(role: "review", text: "Reviews."),
        .spawn(LeoSpawnRequest(template: "coding", name: "app", workspace: "/x/app")),
    ]

    @Test("role write failure stops before spawn and reports daemon text")
    func roleFailureStopsBeforeSpawn() async {
        let api = ScriptedSetupAPI()
        await api.fail("addRole:review", with: LeoDaemonError.daemon(code: "invalid", message: "template \"leo-codex-reader\" does not exist", matches: []))
        let outcome = await executor(api).run(fullRun, progress: { _, _ in })
        #expect(await spawner.requests.isEmpty)
        #expect(outcome.failure?.message == "template \"leo-codex-reader\" does not exist")
        #expect(outcome.failure?.index == 3)
        #expect(outcome.states[0] == .done && outcome.states[2] == .done)
        #expect(outcome.states[4] == .pending && outcome.states[6] == .pending)
        #expect(!outcome.isComplete)
    }

    @Test("a template is added by name only, then its values are written; revisions chain")
    func templateAddThenUpdate() async {
        let api = ScriptedSetupAPI()
        let outcome = await executor(api).run([.createTemplate("coding"), .setTemplateValues(name: "coding", values: Self.codingValues)], progress: { _, _ in })
        #expect(await api.calls.filter { $0.hasSuffix("coding") || $0.contains("updateTemplate") } == ["addTemplate:coding", "updateTemplate:coding:harness,model"])
        let matches = await api.ifMatches
        #expect(matches == ["r1", "r2"])
        #expect(outcome.isComplete)
    }

    @Test("a template with no values needs no update")
    func emptyTemplateSkipsUpdate() async {
        let api = ScriptedSetupAPI()
        _ = await executor(api).run([.createTemplate("bare"), .setTemplateValues(name: "bare", values: [:])], progress: { _, _ in })
        #expect(await api.calls.contains { $0.hasPrefix("updateTemplate") } == false)
    }

    @Test("writes run templates, then delegation, then spawn, whatever the input order")
    func fixedPhaseOrder() async {
        let api = ScriptedSetupAPI()
        let shuffled = [fullRun[6]] + Array(fullRun[2...5]) + [fullRun[0], fullRun[1]]
        let outcome = await executor(api).run(shuffled, progress: { _, _ in })
        let writes = await api.calls.filter { $0 != "delegation" && $0 != "revision" && $0 != "templates" }
        #expect(writes.first == "addTemplate:coding")
        #expect(writes.firstIndex(of: "addProfile:balanced")! < writes.firstIndex(of: "addRole:review")!)
        #expect(await spawner.requests.count == 1)
        #expect(outcome.writes == LeoSetupExecutor.ordered(shuffled))
        #expect(outcome.isComplete)
    }

    @Test("a stale revision is refetched once and the write retried")
    func conflictRetriesOnce() async {
        let api = ScriptedSetupAPI()
        await api.conflictOnce("addProfile:balanced")
        let outcome = await executor(api).run([.addProfile("balanced")], progress: { _, _ in })
        #expect(await api.calls.filter { $0 == "addProfile:balanced" }.count == 2)
        #expect(outcome.isComplete)
    }

    @Test("a second conflict fails visibly instead of looping")
    func secondConflictFails() async {
        let api = ScriptedSetupAPI()
        await api.conflictAlways("addProfile:balanced")
        let outcome = await executor(api).run([.addProfile("balanced"), .addRole(name: "r", template: "t")], progress: { _, _ in })
        #expect(await api.calls.filter { $0 == "addProfile:balanced" }.count == 2)
        #expect(outcome.failure?.index == 0)
        #expect(outcome.failure?.message == LeoConfigError.conflict(currentRevision: "").errorDescription)
        #expect(outcome.states[1] == .pending)
    }

    @Test("an item another client created meanwhile is skipped, not duplicated")
    func conflictThenAlreadyThere() async {
        let api = ScriptedSetupAPI()
        await api.conflictOnce("addTemplate:coding")
        await api.externalChange(templates: ["coding"])
        let outcome = await executor(api).run([.createTemplate("coding"), .setTemplateValues(name: "coding", values: Self.codingValues)], progress: { _, _ in })
        #expect(await api.calls.filter { $0 == "addTemplate:coding" }.count == 1)
        guard case .skipped = outcome.states[0] else { Issue.record("expected skipped, got \(outcome.states[0])"); return }
    }

    @Test("retry resumes from the failed item and repeats nothing")
    func retryResumes() async {
        let api = ScriptedSetupAPI()
        await api.fail("setCell:balanced:review", with: LeoDaemonError.daemon(code: nil, message: "effort rejected", matches: []))
        let first = await executor(api).run(fullRun, progress: { _, _ in })
        #expect(first.failure?.index == 4)
        await api.clearFailure("setCell:balanced:review")
        let before = await api.calls.count
        let second = await executor(api).run(fullRun, resuming: first, progress: { _, _ in })
        let retried = await api.calls.dropFirst(before).filter { !["revision", "delegation", "templates"].contains($0) }
        #expect(retried == ["setCell:balanced:review", "useFor:review"])
        #expect(await spawner.requests.count == 1)
        #expect(second.isComplete)
        #expect(second.agent?.name == "app")
    }

    @Test("a fresh machine: profile first (it creates the block), then roles and cells, no skips")
    func freshMachineCreatesTheBlock() async {
        let api = ScriptedSetupAPI(delegationConfigured: false)
        let outcome = await executor(api).run(fullRun, progress: { _, _ in })
        #expect(outcome.isComplete && outcome.failure == nil && !outcome.delegationUnavailable)
        #expect(outcome.states.allSatisfy { $0 == .done })
        let delegation = await api.calls.filter { ["addProfile", "addRole", "setCell", "useFor"].contains(where: $0.hasPrefix) }
        #expect(delegation == ["addProfile:balanced", "addRole:review", "setCell:balanced:review", "useFor:review"])
    }

    @Test("an older daemon still answering 404 delegation_not_configured: delegation is skipped visibly, spawn still runs")
    func olderDaemonSkipsDelegation() async {
        let api = ScriptedSetupAPI(delegationConfigured: false, createsDelegationBlock: false)
        let outcome = await executor(api).run(fullRun, progress: { _, _ in })
        #expect(outcome.delegationUnavailable)
        #expect(outcome.failure == nil)
        for index in 2...5 {
            guard case .skipped(let reason) = outcome.states[index] else { Issue.record("item \(index): \(outcome.states[index])"); return }
            #expect(reason.contains("delegation") && reason.contains("Update leo"))
        }
        #expect(await api.calls.filter { $0.hasPrefix("addRole") || $0.hasPrefix("setCell") }.isEmpty)
        #expect(await spawner.requests.count == 1)
        #expect(outcome.isComplete)
    }

    @Test("values write fails → retry writes only the values, not the template again")
    func valuesFailureRetriesOnlyValues() async {
        let api = ScriptedSetupAPI()
        let writes: [LeoSetupWrite] = [.createTemplate("coding"), .setTemplateValues(name: "coding", values: Self.codingValues)]
        await api.fail("updateTemplate:coding:harness,model", with: LeoDaemonError.daemon(code: nil, message: "model rejected", matches: []))
        let first = await executor(api).run(writes, progress: { _, _ in })
        #expect(first.failure?.index == 1 && first.failure?.message == "model rejected")
        #expect(first.states[0] == .done)
        await api.clearFailure("updateTemplate:coding:harness,model")
        let before = await api.calls.count
        let second = await executor(api).run(writes, resuming: first, progress: { _, _ in })
        #expect(await api.calls.dropFirst(before).filter { $0 != "revision" } == ["updateTemplate:coding:harness,model"])
        #expect(await api.calls.filter { $0 == "addTemplate:coding" }.count == 1)
        #expect(second.isComplete)
    }

    @Test("a created template whose values failed is reported pending; writing the values clears it")
    func pendingValuesTrackCreateAndValues() async {
        let api = ScriptedSetupAPI()
        let writes: [LeoSetupWrite] = [.createTemplate("coding"), .setTemplateValues(name: "coding", values: Self.codingValues)]
        await api.fail("updateTemplate:coding:harness,model", with: LeoDaemonError.daemon(code: nil, message: "boom", matches: []))
        let first = await executor(api).run(writes, progress: { _, _ in })
        #expect(first.pendingValues(from: []) == ["coding"])
        await api.clearFailure("updateTemplate:coding:harness,model")
        let second = await executor(api).run(writes, resuming: first, progress: { _, _ in })
        #expect(second.pendingValues(from: first.pendingValues(from: [])) == [])
    }

    @Test("a carried pending template stays pending while its values keep failing, and clears on success")
    func carriedPendingValues() async {
        let api = ScriptedSetupAPI(templates: ["assistant", "coding"])
        let writes: [LeoSetupWrite] = [.setTemplateValues(name: "coding", values: Self.codingValues)]
        await api.fail("updateTemplate:coding:harness,model", with: LeoDaemonError.daemon(code: nil, message: "boom", matches: []))
        let failed = await executor(api).run(writes, progress: { _, _ in })
        #expect(failed.pendingValues(from: ["coding"]) == ["coding"])
        await api.clearFailure("updateTemplate:coding:harness,model")
        let done = await executor(api).run(writes, progress: { _, _ in })
        #expect(done.pendingValues(from: ["coding", "other"]) == ["other"])
    }

    @Test("a failed or skipped create never marks a template pending, and one with no values write isn't either")
    func createNotDoneIsNotPending() async {
        let api = ScriptedSetupAPI()
        await api.fail("addTemplate:bad", with: LeoDaemonError.daemon(code: nil, message: "no", matches: []))
        let failed = await executor(api).run([.createTemplate("bad"), .setTemplateValues(name: "bad", values: Self.codingValues)], progress: { _, _ in })
        #expect(failed.pendingValues(from: []) == [])
        let bare = await executor(api).run([.createTemplate("bare")], progress: { _, _ in })
        #expect(bare.pendingValues(from: []) == [])
        await api.externalChange(templates: ["taken"])
        let skipped = await executor(api).run([.createTemplate("taken")], progress: { _, _ in })
        #expect(skipped.pendingValues(from: []) == [])
    }

    @Test("a 422 name-taken on create counts as already done when the template is there")
    func nameTakenOnCreateIsDone() async {
        let api = ScriptedSetupAPI()
        await api.fail("addTemplate:coding", with: LeoConfigError.invalid([LeoConfigFieldError(field: "name", message: "template \"coding\" already exists")]))
        await api.externalChange(templates: ["coding"])
        let outcome = await executor(api).run([.createTemplate("coding"), .setTemplateValues(name: "coding", values: Self.codingValues)], progress: { _, _ in })
        #expect(outcome.failure == nil)
        guard case .skipped = outcome.states[0] else { Issue.record("expected skipped, got \(outcome.states[0])"); return }
        #expect(outcome.states[1] == .done)
    }

    @Test("a 422 on create for a template that isn't there is a real failure")
    func rejectedCreateFails() async {
        let api = ScriptedSetupAPI()
        await api.fail("addTemplate:bad name", with: LeoConfigError.invalid([LeoConfigFieldError(field: "name", message: "invalid name")]))
        let outcome = await executor(api).run([.createTemplate("bad name")], progress: { _, _ in })
        #expect(outcome.failure?.message == "invalid name")
    }

    @Test("a spawn failure keeps the written config and reports the daemon text")
    func spawnFailure() async {
        let api = ScriptedSetupAPI()
        await spawner.setError(LeoDaemonError.daemon(code: nil, message: "claude: command not found", matches: []))
        let outcome = await executor(api).run(fullRun, progress: { _, _ in })
        #expect(outcome.failure?.index == 6)
        #expect(outcome.failure?.message == "claude: command not found")
        #expect(outcome.states[0..<6].allSatisfy { $0 == .done })
        #expect(outcome.agent == nil)
    }

    @Test("spawn passes the chosen template and folder, and never a repo")
    func spawnUsesWorkspace() async {
        let api = ScriptedSetupAPI(templates: ["assistant", "coding"])
        let request = LeoSpawnRequest(template: "coding", name: "app", workspace: "/x/app")
        let outcome = await executor(api).run([.spawn(request)], progress: { _, _ in })
        #expect(await spawner.requests == [request])
        #expect(await spawner.requests.first?.repo == nil)
        #expect(await api.calls.filter { $0.contains("Template") }.isEmpty)
        #expect(outcome.isComplete)
    }

    @Test("kept items are reported as skipped and never touch the daemon")
    func keptItems() async {
        let api = ScriptedSetupAPI()
        let outcome = await executor(api).run([.kept(LeoSetupKept(item: "coding", reason: "template already exists"))], progress: { _, _ in })
        #expect(outcome.states == [.skipped("template already exists")])
        #expect(await api.calls.isEmpty)
    }

    @Test("progress reports each item running then settled, in order")
    func progressEvents() async {
        let api = ScriptedSetupAPI()
        let log = ProgressLog()
        let events = LockedBox<[(Int, LeoSetupItemState)]>([])
        _ = await executor(api).run([.addProfile("p"), .addProfile("q")], progress: { index, state in events.mutate { $0.append((index, state)) } })
        for (index, state) in events.value { await log.record(index, state) }
        #expect(await log.events == ["0:running", "0:done", "1:running", "1:done"])
    }

    @Test("the shared tracker learns each write so other panes don't see a conflict")
    func trackerRecordsWrites() async {
        let api = ScriptedSetupAPI()
        let tracker = LeoConfigRevisionTracker()
        _ = await executor(api, tracker: tracker).run([.addProfile("a"), .addProfile("b")], progress: { _, _ in })
        #expect(tracker.resolve("r1") == "r3")
    }

    @Test("restart-required flags from the daemon are collected")
    func restartCollected() async {
        let api = ScriptedSetupAPI()
        let outcome = await executor(api).run([.addProfile("a")], progress: { _, _ in })
        #expect(outcome.restartRequired.agents)
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value { lock.withLock { stored } }
    func mutate(_ body: (inout Value) -> Void) { lock.withLock { body(&stored) } }
}
