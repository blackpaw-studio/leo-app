import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The image editor's finishing rules: what each button does, that nothing
/// goes out twice, and that a failure loses nothing.
@MainActor struct LeoImageAnnotatorModelTests {
    /// Scripted export and send, with what reached them.
    @MainActor final class Outlet {
        struct Failure: LocalizedError { let errorDescription: String? }

        var sendFailures: [String] = []
        var exportFailures: [String] = []
        private(set) var added: [(marks: Int, caption: String)] = []
        private(set) var sent: [(marks: Int, caption: String)] = []
        private(set) var outcomes: [LeoImageAnnotatorModel.Outcome] = []
        /// Exports by number, as they started and as they were thrown away.
        private(set) var exported: [Int] = []
        private(set) var discarded: [Int] = []
        private var isHoldingSends = false
        private var held: [CheckedContinuation<Void, Never>] = []
        private var isHoldingExports = false
        private var heldExports: [CheckedContinuation<Void, Never>] = []

        /// Held work ignores being cancelled, as a request already answered does.
        func holdSends() { isHoldingSends = true }
        func holdExports() { isHoldingExports = true }

        func releaseExports() {
            isHoldingExports = false
            heldExports.forEach { $0.resume() }
            heldExports = []
        }

        func finished(_ outcome: LeoImageAnnotatorModel.Outcome) { outcomes.append(outcome) }

        func releaseSends() {
            isHoldingSends = false
            held.forEach { $0.resume() }
            held = []
        }

        func model(origin: LeoImageAnnotatorModel.Origin = .thread, boxes: Int = 0) -> LeoImageAnnotatorModel {
            let source = ImageAnnotationSource(url: URL(filePath: "/nowhere/page.png"), filename: "page.png")
            let blank = ImageAnnotation(pixelSize: CGSize(width: 200, height: 100))
            let annotation = (0..<boxes).reduce(blank) { annotation, _ in annotation.adding(AnnotationFixture.box()) }
            let model = LeoImageAnnotatorModel(
                attachment: ImageAnnotationAttachment(source: source, annotation: annotation), origin: origin,
                actions: .init(
                    export: { [self] in
                        let number = exported.count + 1
                        exported.append(number)
                        if isHoldingExports { await withCheckedContinuation { heldExports.append($0) } }
                        if !exportFailures.isEmpty { throw Failure(errorDescription: exportFailures.removeFirst()) }
                        return ImageAnnotationExport(
                            url: URL(filePath: "/nowhere/\(number)"), filename: "page-annotated.png", mime: "image/png", attachment: $0)
                    },
                    addToMessage: { [self] in added.append(($0.attachment.annotation.marks.count, $1)) },
                    send: { [self] export, caption, refusal in
                        sent.append((export.attachment.annotation.marks.count, caption))
                        if isHoldingSends { await withCheckedContinuation { held.append($0) } }
                        if let refusal { throw Failure(errorDescription: refusal) }
                        if !sendFailures.isEmpty { throw Failure(errorDescription: sendFailures.removeFirst()) }
                    },
                    discardExport: { [self] in discarded.append(Int($0.url.lastPathComponent) ?? 0) }))
            model.onFinish = { [self] in finished($0) }
            return model
        }
    }

    private let outlet = Outlet()

    private func draw(_ model: LeoImageAnnotatorModel) {
        model.edit { $0.adding(AnnotationFixture.boxShape, id: UUID()) }
    }

    @Test func thereIsNothingToFinishUntilSomethingIsDrawn() async {
        let model = outlet.model()
        #expect(!model.canFinish)
        await model.send(refusal: nil)
        await model.addToMessage()
        #expect(outlet.sent.isEmpty && outlet.added.isEmpty)
        draw(model)
        #expect(model.canFinish)
    }

    @Test func pressingSendTwiceDeliversOnce() async {
        outlet.holdSends()
        let model = outlet.model(boxes: 1)
        model.caption = "Fix this"
        let first = Task { await model.send(refusal: nil) }
        while outlet.sent.isEmpty { await Task.yield() }
        #expect(model.isBusy)
        await model.send(refusal: nil)
        await model.addToMessage()
        draw(model)
        outlet.releaseSends()
        await first.value
        #expect(outlet.sent.map(\.caption) == ["Fix this"])
        #expect(outlet.added.isEmpty)
        #expect(outlet.outcomes == [.sent])
        #expect(model.editing.annotation.marks.count == 1)
    }

    @Test func aFailedSendKeepsTheMarksAndCaptionAndCanBeRetried() async {
        outlet.sendFailures = ["The connection was lost."]
        let model = outlet.model(boxes: 1)
        model.caption = "Fix this"
        await model.send(refusal: nil)
        #expect(model.phase == .failed("Couldn\u{2019}t send: The connection was lost.", .send))
        #expect(model.caption == "Fix this")
        #expect(model.canFinish && !model.isBusy)
        #expect(outlet.outcomes.isEmpty)
        await model.send(refusal: nil)
        #expect(outlet.sent.map(\.caption) == ["Fix this", "Fix this"])
        #expect(outlet.outcomes == [.sent])
    }

    @Test func aRefusedSendSaysWhyInTheSendGatesOwnWords() async {
        let model = outlet.model(boxes: 1)
        let refusing = LeoImageAnnotatorModel(
            attachment: ImageAnnotationAttachment(source: model.source, annotation: model.editing.annotation), origin: .thread,
            actions: .init(
                export: { ImageAnnotationExport(url: model.source.url, filename: "a.png", mime: "image/png", attachment: $0) },
                addToMessage: { _, _ in },
                send: { throw LeoChatPaneModel.SendRefused(reason: $2 ?? "") }, discardExport: { _ in }))
        await refusing.send(refusal: "alpha isn\u{2019}t running.")
        #expect(refusing.phase == .failed("alpha isn\u{2019}t running.", .send))
    }

    // MARK: Cancelling while busy

    /// An unreachable machine can hold a send for minutes.
    @Test(arguments: [false, true])
    func cancellingASendGoesBackToEditingWhateverTheSendDoesLater(failsLate: Bool) async {
        if failsLate { outlet.sendFailures = ["The request timed out."] }
        outlet.holdSends()
        let model = outlet.model()
        draw(model)
        model.caption = "Fix this"
        let sending = Task { await model.send(refusal: nil) }
        while outlet.sent.isEmpty { await Task.yield() }
        model.cancel()
        #expect(model.phase == .editing)
        #expect(!model.isConfirmingDiscard)
        outlet.releaseSends()
        await sending.value
        #expect(model.phase == .editing)
        #expect(outlet.outcomes.isEmpty)
        #expect(model.caption == "Fix this")
        #expect(model.editing.annotation.marks.count == 1)
        // Only now does Cancel ask to leave.
        model.cancel()
        #expect(model.isConfirmingDiscard)
    }

    @Test func aCancelledExportIsThrownAwayAndGoesNowhere() async {
        outlet.holdExports()
        let model = outlet.model(boxes: 1)
        let adding = Task { await model.addToMessage() }
        while outlet.exported.isEmpty { await Task.yield() }
        model.cancel()
        #expect(model.phase == .editing)
        outlet.releaseExports()
        await adding.value
        #expect(outlet.discarded == [1])
        #expect(outlet.added.isEmpty && outlet.outcomes.isEmpty)
    }

    @Test func aCancelledSendEndingLateLeavesTheNextOneAlone() async {
        outlet.sendFailures = ["The request timed out."]
        outlet.holdSends()
        let model = outlet.model(boxes: 1)
        let first = Task { await model.send(refusal: nil) }
        while outlet.sent.isEmpty { await Task.yield() }
        model.cancel()
        outlet.holdExports()
        let second = Task { await model.send(refusal: nil) }
        for _ in 0..<100 where outlet.exported.count < 2 { await Task.yield() }
        outlet.releaseSends()
        await first.value
        #expect(model.phase == .exporting)
        outlet.releaseExports()
        await second.value
        #expect(outlet.outcomes == [.sent])
        #expect(outlet.discarded.isEmpty)
    }

    @Test func escapeStopsASendAndTouchesNothingElse() async {
        outlet.holdSends()
        let model = outlet.model(boxes: 1)
        model.edit { $0.selecting(at: CGPoint(x: 0.4, y: 0.4), tolerance: 4) }
        let sending = Task { await model.send(refusal: nil) }
        while outlet.sent.isEmpty { await Task.yield() }
        model.escape()
        #expect(model.phase == .editing)
        #expect(model.editing.selection != nil)
        outlet.releaseSends()
        await sending.value
        #expect(outlet.outcomes.isEmpty)
    }

    @Test func aFailedExportKeepsTheEditorOpen() async {
        outlet.exportFailures = ["This image can't be read."]
        let model = outlet.model(boxes: 1)
        await model.addToMessage()
        #expect(model.phase == .failed("This image can't be read.", .addToMessage))
        #expect(outlet.added.isEmpty && outlet.outcomes.isEmpty)
        await model.addToMessage()
        #expect(outlet.outcomes == [.addedToMessage])
    }

    @Test func textStillBeingTypedGoesOutWithTheImage() async {
        let model = outlet.model()
        model.edit { $0.beginningText(at: CGPoint(x: 0.5, y: 0.5)).typing("Cut off") }
        model.caption = "See the total"
        await model.addToMessage()
        #expect(outlet.added.map(\.marks) == [1])
        #expect(outlet.added.map(\.caption) == ["See the total"])
    }

    @Test func aReopenedAttachmentOffersOnlyUpdate() async {
        let model = outlet.model(origin: .composer(fileID: UUID()), boxes: 1)
        #expect(!model.offersSend)
        await model.send(refusal: nil)
        #expect(outlet.sent.isEmpty)
        await model.addToMessage()
        #expect(outlet.outcomes == [.addedToMessage])
    }

    @Test func cancellingAsksOnlyWhenMarksWouldBeLost() {
        let untouched = outlet.model(origin: .composer(fileID: UUID()), boxes: 1)
        untouched.cancel()
        #expect(outlet.outcomes == [.cancelled])

        let marked = outlet.model()
        draw(marked)
        marked.cancel()
        #expect(marked.isConfirmingDiscard)
        #expect(outlet.outcomes == [.cancelled])
        marked.discard()
        #expect(outlet.outcomes == [.cancelled, .cancelled])
    }

    @Test func escapeEndsTextThenTheSelectionThenTheEditor() {
        let model = outlet.model(boxes: 1)
        model.edit { $0.selecting(at: CGPoint(x: 0.4, y: 0.4), tolerance: 4) }
        model.edit { $0.beginningText(at: CGPoint(x: 0.8, y: 0.8)).typing("Hi") }
        model.escape()
        #expect(model.editing.textEntry == nil)
        #expect(model.editing.annotation.marks.count == 2)
        model.edit { $0.selecting(at: CGPoint(x: 0.4, y: 0.4), tolerance: 4) }
        #expect(model.editing.selection != nil)
        model.escape()
        #expect(model.editing.selection == nil)
        #expect(!model.isConfirmingDiscard)
        model.escape()
        #expect(model.isConfirmingDiscard)
    }
}
