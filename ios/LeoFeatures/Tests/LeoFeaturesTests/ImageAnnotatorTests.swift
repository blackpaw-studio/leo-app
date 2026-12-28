import ComposableArchitecture
import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

extension ImageAnnotationAttachment {
    /// A 100 x 100 image with one box, unless told otherwise.
    static func make(_ filename: String = "page.png", marks: Int = 1) -> Self {
        let blank = ImageAnnotation(pixelSize: CGSize(width: 100, height: 100))
        return ImageAnnotationAttachment(
            source: ImageAnnotationSource(url: URL(filePath: "/exports/\(filename)/source"), filename: filename),
            annotation: (0..<marks).reduce(blank) { annotation, index in
                annotation.adding(ImageMark(
                    id: UUID(1_000 + index), color: .red, shape: .box(CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5))
                ))
            }
        )
    }
}

extension ImageAnnotationExport {
    static func make(_ attachment: ImageAnnotationAttachment, name: String = "page-annotated.png") -> Self {
        ImageAnnotationExport(url: URL(filePath: "/exports/\(name)"), filename: name, mime: "image/png", attachment: attachment)
    }
}

extension ImageAnnotator.State {
    static func make(marks: Int = 0, origin: Origin = .thread) -> Self {
        let attachment = ImageAnnotationAttachment.make(marks: marks)
        return Self(source: attachment.source, annotation: attachment.annotation, origin: origin)
    }
}

/// Holds a request until the test lets it go, cancelled or not.
final class Gate: Sendable {
    private let waiting = LockIsolated<CheckedContinuation<Void, Never>?>(nil)

    func wait() async {
        await withCheckedContinuation { continuation in waiting.setValue(continuation) }
    }

    func reached() async {
        while waiting.value == nil { await Task.yield() }
    }

    func open() { waiting.value?.resume() }
}

@MainActor
struct ImageAnnotatorTests {
    static let box = ImageMark.Shape.box(CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4))
    struct Unreadable: Error, LocalizedError { var errorDescription: String? { "can't be read" } }

    static func store(
        _ state: ImageAnnotator.State, export: @escaping @Sendable (ImageAnnotationAttachment) async throws -> ImageAnnotationExport = { .make($0) }
    ) -> TestStoreOf<ImageAnnotator> {
        TestStore(initialState: state) {
            ImageAnnotator()
        } withDependencies: {
            $0.uuid = .incrementing
            $0.imageAnnotation.export = { attachment, _ in try await export(attachment) }
        }
    }

    @Test func nothingCanFinishUntilThereIsAMark() async {
        let store = Self.store(.make())
        #expect(!store.state.canFinish)
        await store.send(.sendTapped)
        await store.send(.addTapped)

        await store.send(.edit(.draw(Self.box))) { $0.editing = $0.editing.adding(Self.box, id: UUID(0)) }
        #expect(store.state.canFinish)
    }

    @Test func leavingWithoutUnsavedMarksClosesAtOnce() async {
        let store = Self.store(.make(marks: 1, origin: .composer(UUID(9))))
        await store.send(.cancelTapped)
        await store.receive(\.delegate.closed)
    }

    @Test func leavingWithUnsavedMarksAsksFirst() async {
        let store = Self.store(.make())
        await store.send(.edit(.draw(Self.box))) { $0.editing = $0.editing.adding(Self.box, id: UUID(0)) }
        await store.send(.cancelTapped) { $0.discardPrompt = ImageAnnotator.discardPrompt }
        await store.send(\.discardPrompt.keepEditing) { $0.discardPrompt = nil }
        #expect(store.state.editing.annotation.marks.count == 1)
    }

    @Test func aTypedButUncommittedMarkCountsAsUnsaved() async {
        let store = Self.store(.make())
        await store.send(.edit(.beginText(at: CGPoint(x: 0.2, y: 0.2)))) {
            $0.editing = $0.editing.beginningText(at: CGPoint(x: 0.2, y: 0.2))
        }
        await store.send(.edit(.type("Too low"))) { $0.editing = $0.editing.typing("Too low") }
        await store.send(.cancelTapped) { $0.discardPrompt = ImageAnnotator.discardPrompt }
    }

    @Test func sendingExportsWithTheTypedTextAndHandsOverTheCaption() async {
        let store = Self.store(.make())
        await store.send(.edit(.beginText(at: CGPoint(x: 0.2, y: 0.2)))) {
            $0.editing = $0.editing.beginningText(at: CGPoint(x: 0.2, y: 0.2))
        }
        await store.send(.edit(.type("Too low"))) { $0.editing = $0.editing.typing("Too low") }
        await store.send(.binding(.set(\.caption, "Move it up"))) { $0.caption = "Move it up" }

        await store.send(.sendTapped) {
            $0.editing = $0.editing.committingText(newID: UUID(0))
            $0.phase = .exporting(.send)
        }
        let exported = ImageAnnotationExport.make(store.state.attachment)
        #expect(exported.attachment.annotation.marks.count == 1)
        await store.receive(\.exportResponse) { $0.phase = .sending }
        await store.receive { action in
            guard case .delegate(.send(let export, let caption)) = action else { return false }
            return export == exported && caption == "Move it up"
        }
    }

    @Test func twoTapsSendOnce() async {
        let exports = LockIsolated(0)
        let gate = AsyncStream<Void>.makeStream()
        let store = Self.store(.make(marks: 1)) { attachment in
            exports.withValue { $0 += 1 }
            for await _ in gate.stream { break }
            return .make(attachment)
        }
        await store.send(.sendTapped) { $0.phase = .exporting(.send) }
        await store.send(.sendTapped)
        await store.send(.addTapped)
        gate.continuation.yield()
        await store.receive(\.exportResponse) { $0.phase = .sending }
        await store.receive(\.delegate.send)
        await store.send(.sendTapped)
        #expect(exports.value == 1)
    }

    @Test func theMarksCannotChangeWhileBusy() async {
        var state = ImageAnnotator.State.make(marks: 1)
        state.phase = .sending
        let store = Self.store(state)
        await store.send(.edit(.clearAll))
    }

    @Test(arguments: [ImageAnnotator.State.Phase.exporting(.add), .exporting(.send), .sending])
    func closingWhileBusyGoesBackToEditingAndThenAsks(phase: ImageAnnotator.State.Phase) async {
        var state = ImageAnnotator.State.make()
        state.editing = state.editing.adding(Self.box, id: UUID(0))
        state.caption = "Move it up"
        state.phase = phase
        let store = Self.store(state)
        await store.send(.cancelTapped) { $0.phase = .editing }
        #expect(store.state.canFinish)
        await store.send(.cancelTapped) { $0.discardPrompt = ImageAnnotator.discardPrompt }
    }

    @Test(arguments: [ImageAnnotator.Finish.add, .send])
    func aCancelledExportThatFinishesLateIsDeletedAndChangesNothing(finish: ImageAnnotator.Finish) async {
        let gate = Gate()
        let discarded = LockIsolated<[URL]>([])
        let store = Self.store(.make(marks: 1)) { attachment in
            await gate.wait()
            return .make(attachment)
        }
        store.dependencies.imageAnnotation.discard = { url in discarded.withValue { $0.append(url) } }
        await store.send(finish == .send ? .sendTapped : .addTapped) { $0.phase = .exporting(finish) }
        await gate.reached()
        await store.send(.cancelTapped) { $0.phase = .editing }
        gate.open()
        await store.finish()
        #expect(discarded.value == [ImageAnnotationExport.make(.make()).url])
    }

    @Test func aFailedExportKeepsEverythingAndCanBeRetried() async {
        let attempts = LockIsolated(0)
        let store = Self.store(.make(marks: 1)) { attachment in
            attempts.withValue { $0 += 1 }
            if attempts.value == 1 { throw Unreadable() }
            return .make(attachment)
        }
        await store.send(.binding(.set(\.caption, "Look"))) { $0.caption = "Look" }
        await store.send(.addTapped) { $0.phase = .exporting(.add) }
        await store.receive(\.exportResponse) { $0.phase = .failed(.add, "can't be read") }
        #expect(store.state.caption == "Look")
        #expect(store.state.editing.annotation.marks.count == 1)

        await store.send(.addTapped) { $0.phase = .exporting(.add) }
        await store.receive(\.exportResponse) { $0.phase = .editing }
        await store.receive(\.delegate.add)
    }

    @Test func aReopenedAttachmentUpdatesAndNeverSends() async {
        let store = Self.store(.make(marks: 1, origin: .composer(UUID(9))))
        #expect(!store.state.offersSend)
        await store.send(.sendTapped)
        await store.send(.addTapped) { $0.phase = .exporting(.add) }
        await store.receive(\.exportResponse) { $0.phase = .editing }
        await store.receive(\.delegate.update)
    }
}
