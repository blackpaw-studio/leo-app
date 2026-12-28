import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Marked-up images leaving the editor: into the composer's draft, or
/// straight to the agent without touching it.
@MainActor final class LeoChatAnnotationSendTests {
    private static let alpha = LeoAgentID(host: .local, name: "alpha")
    private static let elsewhere = LeoAgentID(host: .remote("box"), name: "alpha")

    private let client = FakeChatClient()
    private let directory = FileManager.default.temporaryDirectory.appending(path: "leo-annotation-send-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: directory) }

    private func shownModel() async -> LeoChatPaneModel {
        let model = LeoChatPaneModel(clients: [.local: client], recorder: FakeVoiceRecorder(), attachmentDirectory: directory)
        await model.show(Self.alpha)
        return model
    }

    private func export(_ name: String = "page.png", for model: LeoChatPaneModel) async throws -> ImageAnnotationExport {
        let source = try AnnotationFixture.image(name, in: directory.appending(path: "originals"))
        return try await ImageAnnotationExporter.export(AnnotationFixture.attachment(source), into: model.newAnnotationFolder())
    }

    private func plainFile(_ name: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: name)
        try Data(name.utf8).write(to: url)
        return url
    }

    private func names(_ model: LeoChatPaneModel) -> [String] { model.draft(for: Self.alpha).files.map(\.filename) }

    // MARK: Add to Message

    @Test func addingKeepsTheTextAndFilesAlreadyThere() async throws {
        let model = await shownModel()
        model.setText("Look at this")
        try model.addFiles([try plainFile("log.txt")], to: Self.alpha)
        model.addAnnotated(try await export(for: model), caption: "The total is cut off", to: Self.alpha)
        #expect(model.draft(for: Self.alpha).text == "Look at this\nThe total is cut off")
        #expect(names(model) == ["log.txt", "page-annotated.png"])
        #expect(await client.sent.isEmpty)
    }

    @Test func updatingKeepsThePlaceAndLeavesNoDuplicate() async throws {
        let model = await shownModel()
        model.addAnnotated(try await export("a.png", for: model), caption: "", to: Self.alpha)
        try model.addFiles([try plainFile("log.txt")], to: Self.alpha)
        let old = try #require(model.draft(for: Self.alpha).files.first)
        let updated = try await export("a.png", for: model)
        model.replaceAnnotated(old.id, with: updated, in: Self.alpha)
        #expect(names(model) == ["a-annotated.png", "log.txt"])
        #expect(model.draft(for: Self.alpha).files.first?.url == updated.url)
        #expect(!FileManager.default.fileExists(atPath: old.url.path))
    }

    @Test func aSendAlreadyCarryingTheOldVersionKeepsTheUpdatedOne() async throws {
        let model = await shownModel()
        model.addAnnotated(try await export(for: model), caption: "", to: Self.alpha)
        let old = try #require(model.draft(for: Self.alpha).files.first)
        await client.holdSends()
        let sending = Task { await model.send() }
        while await client.sent.isEmpty { await Task.yield() }
        let updated = try await export(for: model)
        model.replaceAnnotated(old.id, with: updated, in: Self.alpha)
        // The send still needs the version it is carrying.
        #expect(FileManager.default.fileExists(atPath: old.url.path))
        await client.releaseSend()
        await sending.value
        #expect(model.draft(for: Self.alpha).files.map(\.url) == [updated.url])
        #expect(FileManager.default.fileExists(atPath: updated.url.path))
    }

    @Test func removingAnImageDeletesItsExportAndNothingOfTheUsers() async throws {
        let model = await shownModel()
        let own = try plainFile("log.txt")
        model.addAnnotated(try await export(for: model), caption: "", to: Self.alpha)
        try model.addFiles([own], to: Self.alpha)
        let files = model.draft(for: Self.alpha).files
        files.forEach { model.removeFile($0.id) }
        #expect(!FileManager.default.fileExists(atPath: files[0].url.path))
        #expect(FileManager.default.fileExists(atPath: own.path))
    }

    @Test(arguments: [false, true])
    func anImageRemovedWhileItIsSendingIsDeletedWhenTheSendEnds(sendFails: Bool) async throws {
        let model = await shownModel()
        if sendFails { await client.enqueueSend(.failure(.init(message: "offline"))) }
        model.addAnnotated(try await export(for: model), caption: "", to: Self.alpha)
        let file = try #require(model.draft(for: Self.alpha).files.first)
        await client.holdSends()
        let sending = Task { await model.send() }
        while await client.sent.isEmpty { await Task.yield() }
        model.removeFile(file.id)
        #expect(FileManager.default.fileExists(atPath: file.url.path))
        await client.releaseSend()
        await sending.value
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
    }

    @Test func updatingAFileThatHasGoneAddsItInstead() async throws {
        let model = await shownModel()
        try model.addFiles([try plainFile("log.txt")], to: Self.alpha)
        model.replaceAnnotated(UUID(), with: try await export(for: model), in: Self.alpha)
        #expect(names(model) == ["log.txt", "page-annotated.png"])
    }

    // MARK: Send

    @Test func sendingLeavesTheComposerAloneEvenWhileItIsSending() async throws {
        await client.enqueuePage([chatMessage("t", kind: .task, task: "digest", at: 1)])
        let model = await shownModel()
        model.setText("half a thought")
        model.setReply(to: "t")
        try model.addFiles([try plainFile("log.txt")], to: Self.alpha)
        let image = try await export(for: model)
        await client.holdSends()
        let composer = Task { await model.send() }
        while await client.sent.isEmpty { await Task.yield() }
        let draft = model.draft(for: Self.alpha)
        let inFlight = model.sending

        let direct = Task { try await model.sendAnnotated(image, caption: " Fix this ", to: Self.alpha, refusal: nil) }
        while await client.sent.count < 2 { await Task.yield() }
        #expect(model.draft(for: Self.alpha) == draft)
        #expect(model.sending == inFlight)
        await client.releaseSend()
        try await direct.value
        await composer.value

        let sent = try #require(await client.sent.last?.draft)
        #expect(sent.text == "Fix this")
        #expect(sent.replyTo == nil)
        #expect(sent.attachmentIDs.count == 1)
        #expect(await client.uploads.last?.filename == "page-annotated.png")
        #expect(model.timeline.message(id: "sent-2") != nil)
    }

    enum Obstacle: CaseIterable { case uploadFails, refused, disconnected }

    @Test(arguments: Obstacle.allCases)
    func aSendThatCantGoOutThrowsWhyAndTouchesNothing(_ obstacle: Obstacle) async throws {
        let model = await shownModel()
        model.setText("half a thought")
        let draft = model.draft(for: Self.alpha)
        let image = try await export(for: model)
        if obstacle == .uploadFails { await client.failUploads("too big") }
        let agent = obstacle == .disconnected ? Self.elsewhere : Self.alpha
        let refusal = obstacle == .refused ? "alpha isn\u{2019}t running" : nil

        let error = await #expect(throws: (any Error).self) {
            try await model.sendAnnotated(image, caption: "", to: agent, refusal: refusal)
        }
        let expected = switch obstacle {
        case .uploadFails: "too big"
        case .refused: "alpha isn\u{2019}t running"
        case .disconnected: "box isn't connected."
        }
        #expect(error?.localizedDescription == expected)
        #expect(await client.sent.isEmpty)
        #expect(model.draft(for: Self.alpha) == draft)
        #expect(model.notice == nil)
        // Trying again needs the export.
        #expect(FileManager.default.fileExists(atPath: image.url.path))
    }

    // MARK: Text and cleanup

    @Test func onlyMarkedUpImagesGetTextOfTheirOwn() async throws {
        let model = await shownModel()
        model.addAnnotated(try await export("a.png", for: model), caption: "", to: Self.alpha)
        await model.send()
        model.addAnnotated(try await export("a.png", for: model), caption: "", to: Self.alpha)
        model.addAnnotated(try await export("b.png", for: model), caption: "", to: Self.alpha)
        await model.send()
        model.addAnnotated(try await export("a.png", for: model), caption: "", to: Self.alpha)
        try model.addFiles([try plainFile("log.txt")], to: Self.alpha)
        await model.send()
        #expect(await client.sent.map(\.draft.text) == ["Marked up a.png", "Marked up 2 images", ""])
        // The default text is not mistaken for text typed since.
        #expect(model.draft(for: Self.alpha) == .empty)
    }

    @Test func aSentImagesFilesAreDeletedAndTheUsersOwnAreKept() async throws {
        let model = await shownModel()
        let own = try plainFile("log.txt")
        let added = try await export(for: model)
        model.addAnnotated(added, caption: "", to: Self.alpha)
        try model.addFiles([own], to: Self.alpha)
        await model.send()
        let direct = try await export(for: model)
        try await model.sendAnnotated(direct, caption: "", to: Self.alpha, refusal: nil)
        let files = FileManager.default
        #expect(!files.fileExists(atPath: added.url.path))
        #expect(!files.fileExists(atPath: direct.url.path))
        #expect(files.fileExists(atPath: own.path))
    }
}
