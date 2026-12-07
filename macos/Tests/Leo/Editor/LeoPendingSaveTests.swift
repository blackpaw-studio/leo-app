import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Offline saving (agent-edit spec, acceptance 5; plan decisions 7-8): ⌘S
/// on a disconnected machine marks the document save-pending and writes
/// nothing. When the machine reconnects, `LeoPendingSaveCoordinator` saves
/// that machine's pending documents one at a time through the ordinary
/// conflict check: written when unchanged, the conflict banner when the file
/// changed, the deleted banner when it went. Every external change alters
/// the file's size, since SFTP v3 mtimes are whole seconds.
@MainActor
@Suite(.hostOnly)
struct LeoPendingSaveTests {
    private static let devbox = LeoHostID.remote("devbox")
    private static let other = LeoHostID.remote("buildbox")

    /// A coordinator fed by `hosts`, with `store` registered.
    @MainActor private struct Harness {
        let hosts = CurrentValueSubject<Set<LeoHostID>, Never>([LeoPendingSaveTests.devbox, LeoPendingSaveTests.other])
        let store = LeoEditorDocumentStore()
        let coordinator: LeoPendingSaveCoordinator

        init() {
            coordinator = LeoPendingSaveCoordinator(connectedHosts: hosts.eraseToAnyPublisher())
            coordinator.register(store)
        }

        func open(_ path: String, _ access: any LeoFileAccess, host: LeoHostID = LeoPendingSaveTests.devbox) async throws -> LeoEditorDocument {
            try await store.acquire(LeoEditorFileID(host: host, path: path)) {
                try await LeoEditorDocument.open(LeoEditorFileID(host: host, path: path), access: access, policy: .default)
            }
        }

        func disconnect(_ host: LeoHostID = LeoPendingSaveTests.devbox) {
            hosts.send(hosts.value.subtracting([host]))
        }

        func reconnect(_ host: LeoHostID = LeoPendingSaveTests.devbox) async {
            hosts.send(hosts.value.union([host]))
            await coordinator.waitUntilIdle()
        }
    }

    /// Acceptance 5: ⌘S offline marks the save pending and never writes.
    @Test func commandSOfflineMarksPendingNoWrite() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let harness = Harness()
            let document = try await harness.open(try sandbox.file("a.txt", "one\n"), access)
            document.edit("mine\n", revision: document.contentRevision)
            harness.disconnect()
            access.isOffline = true

            #expect(await document.save() == .pending)
            #expect(await document.save() == .pending)

            #expect(access.writes.isEmpty)
            #expect(try sandbox.contents("a.txt") == "one\n")
            #expect(document.isPendingSave)
            #expect(document.isDirty)
            #expect(document.diskState == .inSync)
            #expect(document.errorMessage == nil)
        }
    }

    /// A connection error while the machine is connected (sshd's session
    /// limit, an sftp-server that died) is no reason to wait: no reconnect
    /// will come to save it. The save fails with the real error.
    @Test func disconnectedErrorWhileHostConnectedFailsWithError() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let harness = Harness()
            let document = try await harness.open(try sandbox.file("a.txt", "one\n"), access)
            document.edit("mine\n", revision: document.contentRevision)
            access.isOffline = true

            let message = LeoFileAccessError.disconnected.localizedDescription
            #expect(await document.save() == .failed(message))

            #expect(document.errorMessage == message)
            #expect(!document.isPendingSave)
            #expect(document.isDirty)
            #expect(access.writes.isEmpty)
        }
    }

    /// The same error once the registry has the machine disconnected: pending.
    @Test func disconnectedErrorWhileHostDisconnectedGoesPending() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let harness = Harness()
            let document = try await harness.open(try sandbox.file("a.txt", "one\n"), access)
            document.edit("mine\n", revision: document.contentRevision)
            access.isOffline = true
            harness.disconnect()

            #expect(await document.save() == .pending)

            #expect(document.isPendingSave)
            #expect(document.errorMessage == nil)
        }
    }

    @Test func reconnectUnchangedWrites() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let harness = Harness()
            let document = try await harness.open(try sandbox.file("a.txt", "one\n"), access)
            try await goPending(document, with: "mine\n", access, harness)

            access.isOffline = false
            await harness.reconnect()

            #expect(try sandbox.contents("a.txt") == "mine\n")
            #expect(access.writes.count == 1)
            #expect(!document.isPendingSave)
            #expect(!document.isDirty)
        }
    }

    /// The agent wrote while the machine was offline: the reconnect save is
    /// refused, the buffer kept, and the conflict banner shows their text.
    @Test func reconnectChangedShowsConflict() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let harness = Harness()
            let document = try await harness.open(try sandbox.file("a.txt", "one\n"), access)
            try await goPending(document, with: "mine\n", access, harness)
            try sandbox.file("a.txt", "one\ntheirs, while offline\n")

            access.isOffline = false
            await harness.reconnect()

            #expect(try sandbox.contents("a.txt") == "one\ntheirs, while offline\n")
            #expect(access.writes.isEmpty)
            #expect(document.diskState == .changed)
            #expect(document.theirsText == "one\ntheirs, while offline\n")
            #expect(document.text == "mine\n")
            #expect(document.isDirty)
            #expect(!document.isPendingSave)
        }
    }

    @Test func reconnectDeletedShowsDeleted() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let harness = Harness()
            let path = try sandbox.file("a.txt", "one\n")
            let document = try await harness.open(path, access)
            try await goPending(document, with: "mine\n", access, harness)
            try FileManager.default.removeItem(atPath: path)

            access.isOffline = false
            await harness.reconnect()

            #expect(!FileManager.default.fileExists(atPath: path))
            #expect(access.writes.isEmpty)
            #expect(document.diskState == .deleted)
            #expect(document.text == "mine\n")
            #expect(!document.isPendingSave)
        }
    }

    /// Typing on while the save waits keeps it pending, and the reconnect
    /// saves the text as it is then.
    @Test func editsWhilePendingSaveLatestText() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let harness = Harness()
            let document = try await harness.open(try sandbox.file("a.txt", "one\n"), access)
            try await goPending(document, with: "mine\n", access, harness)

            document.edit("mine, and more\n", revision: document.contentRevision)
            #expect(document.isPendingSave)
            access.isOffline = false
            await harness.reconnect()

            #expect(try sandbox.contents("a.txt") == "mine, and more\n")
            #expect(!document.isDirty)
        }
    }

    /// Undoing back to the saved text leaves nothing to save: no longer pending.
    @Test func cleanBufferIsNoLongerPending() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let harness = Harness()
            let document = try await harness.open(try sandbox.file("a.txt", "one\n"), access)
            try await goPending(document, with: "mine\n", access, harness)

            document.edit("one\n", revision: document.contentRevision)

            #expect(!document.isPendingSave)
            access.isOffline = false
            await harness.reconnect()
            #expect(access.writes.isEmpty)
        }
    }

    /// One machine's pending documents save one after another, never
    /// together; another machine's wait for its own reconnect.
    @Test(.timeLimit(.minutes(1)))
    func oneAtATimePerHost() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let harness = Harness()
            let first = try await harness.open(try sandbox.file("a.txt", "a\n"), access)
            let second = try await harness.open(try sandbox.file("b.txt", "b\n"), access)
            let elsewhere = try await harness.open(try sandbox.file("c.txt", "c\n"), access, host: Self.other)
            access.isOffline = true
            harness.disconnect(Self.other)
            harness.disconnect()
            for (document, text) in [(first, "a, mine\n"), (second, "b, mine\n"), (elsewhere, "c, mine\n")] {
                document.edit(text, revision: document.contentRevision)
                try #require(await document.save() == .pending)
            }
            access.isOffline = false
            access.gatesWrites = true

            harness.hosts.send(harness.hosts.value.union([Self.devbox]))
            // The reconnect's run starts on the main actor: its first save is
            // queued (never waited on below, so a missing one fails, not hangs).
            for _ in 0..<10 { await Task.yield() }
            try #require(first.isBusy, "the reconnect started saving")
            for _ in 0..<2 {
                await access.waitUntilWriting()
                // Every chance for a second save to start alongside this one.
                for _ in 0..<200 { await Task.yield() }
                #expect(access.writesInFlight == 1)
                access.release()
            }
            await harness.coordinator.waitUntilIdle()

            #expect(access.maxWritesInFlight == 1)
            #expect(access.writes == [sandbox.path("a.txt"), sandbox.path("b.txt")])
            #expect(try sandbox.contents("c.txt") == "c\n")
            #expect(elsewhere.isPendingSave)
        }
    }

    /// Reconnecting again (or twice in a row) never writes a pending save
    /// twice, and never saves edits that weren't pending.
    @Test func pendingSaveWrittenOnceAndOnlyPendingSaved() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let harness = Harness()
            let pending = try await harness.open(try sandbox.file("a.txt", "a\n"), access)
            let unsaved = try await harness.open(try sandbox.file("b.txt", "b\n"), access)
            try await goPending(pending, with: "a, mine\n", access, harness)
            unsaved.edit("b, not saved\n", revision: unsaved.contentRevision)
            pending.edit("a, mine, later\n", revision: pending.contentRevision)

            access.isOffline = false
            harness.hosts.send(harness.hosts.value.union([Self.devbox]))
            harness.disconnect()
            await harness.reconnect()
            harness.disconnect()
            await harness.reconnect()

            #expect(access.writes == [sandbox.path("a.txt")])
            #expect(try sandbox.contents("a.txt") == "a, mine, later\n")
            #expect(try sandbox.contents("b.txt") == "b\n")
            #expect(unsaved.isDirty)
        }
    }

    /// Plan R4: a document keeps its SFTP access across a tunnel drop. The
    /// access launches a fresh SFTP session over the restored tunnel on its
    /// next operation, so the reconnect save writes through it.
    @Test(.timeLimit(.minutes(1)))
    func reconnectWithFreshAccessWrites() async throws {
        let sandbox = try LeoFileSandbox()
        defer { sandbox.cleanUp() }
        let tunnel = LeoDroppableSFTPLauncher()
        let access = LeoFileAccessor.sftp(launcher: tunnel)
        let harness = Harness()
        let document = try await harness.open(try sandbox.file("a.txt", "one\n"), access)
        document.edit("mine\n", revision: document.contentRevision)

        harness.disconnect()
        tunnel.drop()
        #expect(await document.save() == .pending)
        #expect(try sandbox.contents("a.txt") == "one\n")
        let launchesWhileDown = tunnel.launches

        tunnel.restore()
        await harness.reconnect()

        #expect(try sandbox.contents("a.txt") == "mine\n")
        #expect(!document.isPendingSave)
        #expect(!document.isDirty)
        #expect(tunnel.launches > launchesWhileDown, "a fresh SFTP session over the restored tunnel")
        await access.close()
    }

    /// Offline, `document` saves `text`: pending.
    private func goPending(_ document: LeoEditorDocument, with text: String, _ access: LeoOfflineAccess, _ harness: Harness) async throws {
        document.edit(text, revision: document.contentRevision)
        harness.disconnect()
        access.isOffline = true
        try #require(await document.save() == .pending)
    }
}
