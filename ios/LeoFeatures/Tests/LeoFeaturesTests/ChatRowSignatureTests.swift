import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

@MainActor
struct ChatRowSignatureTests {
    private static let voice = LeoChatAttachment(id: "f1", filename: "v.m4a", mime: "audio/mp4", bytes: 3)

    private static func signatures(
        _ messages: [LeoChatMessage], state: ChatThread.State = ChatThreadTests.state(), playing: String? = nil
    ) -> [String: ChatRowSignature] {
        ChatRowSignature.signatures(items: LeoChatTranscript.items(for: messages), spacing: [:], state: state, playingAttachmentID: playing)
    }

    private static func changed(
        from old: [LeoChatMessage], to new: [LeoChatMessage], state: ChatThread.State = ChatThreadTests.state(), playing: String? = nil
    ) -> Set<String> {
        ChatRowSignature.changedIDs(previous: signatures(old), current: signatures(new, state: state, playing: playing))
    }

    private let a = LeoChatMessage.make("01", "a", second: 1)
    private let b = LeoChatMessage.make("02", "b", second: 2, state: "open")

    @Test func aNewMessageDoesNotReconfigureTheRowsAlreadyShown() {
        let c = LeoChatMessage.make("03", "c", second: 400)
        let ids = Self.changed(from: [a, b], to: [a, b, c])
        #expect(!ids.contains("01") && !ids.contains("02"))
        #expect(ids.contains("03"))
    }

    @Test func anEditedMessageReconfiguresOnlyItsRow() {
        let ids = Self.changed(from: [a, b], to: [.make("01", "edited", second: 1), b])
        #expect(ids == ["01"])
    }

    @Test func aDraftChangeReconfiguresOnlyItsRow() {
        var state = ChatThreadTests.state()
        state.answering = ["02"]
        #expect(Self.changed(from: [a, b], to: [a, b], state: state) == ["02"])
    }

    @Test func anAttachmentFileLoadingReconfiguresOnlyItsMessage() {
        let withFile = LeoChatMessage.make("03", second: 3, attachments: [Self.voice])
        var state = ChatThreadTests.state()
        state.attachmentFiles["f1"] = .loading
        #expect(Self.changed(from: [a, withFile], to: [a, withFile], state: state) == ["03"])
    }

    @Test func playbackReconfiguresOnlyTheMessageHoldingThatAttachment() {
        let withFile = LeoChatMessage.make("03", second: 3, attachments: [Self.voice])
        #expect(Self.changed(from: [a, withFile], to: [a, withFile], playing: "f1") == ["03"])
    }
}
