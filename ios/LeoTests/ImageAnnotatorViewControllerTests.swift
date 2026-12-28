import ComposableArchitecture
import Foundation
import LeoFeatures
import LeoKit
import Testing
import UIKit

@testable import Leo

/// The annotation editor's bars: what can be tapped when, and what a failure
/// or a reopened attachment changes.
@MainActor
struct ImageAnnotatorViewControllerTests {
    private static let size = CGSize(width: 300, height: 600)
    private static let phone = CGSize(width: 375, height: 667)

    private static func image() -> CGImage {
        UIGraphicsImageRenderer(size: size, format: .init(for: .init(displayScale: 1))).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }.cgImage!
    }

    private static func state(marks: Int = 0, origin: ImageAnnotator.State.Origin = .thread) -> ImageAnnotator.State {
        let annotation = (0..<marks).reduce(ImageAnnotation(pixelSize: size)) { annotation, _ in
            annotation.adding(ImageMark(color: .red, shape: .box(CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.3))))
        }
        return ImageAnnotator.State(
            source: ImageAnnotationSource(url: URL(filePath: "/tmp/page.png"), filename: "page.png"), annotation: annotation, origin: origin
        )
    }

    /// An editor on screen in a window of `size`. The keyboard's layout guide,
    /// which the bars hang from, only works in a window.
    @MainActor
    private final class Host {
        let store: StoreOf<ImageAnnotator>
        let controller: ImageAnnotatorViewController
        private let window: UIWindow

        init(_ state: ImageAnnotator.State, size: CGSize = phone) {
            store = Store(initialState: state) {
                ImageAnnotator()
            } withDependencies: {
                $0.uuid = UUIDGenerator { UUID() }
            }
            controller = ImageAnnotatorViewController(store: store, loadImage: { _ in image() })
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
            window.frame = CGRect(origin: .zero, size: size)
            window.rootViewController = controller
            window.isHidden = false
            window.layoutIfNeeded()
        }
    }

    @Test func finishingWaitsForTheFirstMark() async {
        let host = Host(Self.state())
        let (controller, store) = (host.controller, host.store)
        #expect(controller.sendButton.isEnabled == false)
        #expect(controller.addButton.isEnabled == false)
        #expect(controller.undoButton.isEnabled == false)
        #expect(controller.clearButton.isEnabled == false)

        store.send(.edit(.draw(.box(CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.3)))))
        await settle { controller.sendButton.isEnabled }
        #expect(controller.addButton.isEnabled)
        #expect(controller.undoButton.isEnabled)
        #expect(controller.clearButton.isEnabled)

        store.send(.edit(.clearAll))
        await settle { !controller.sendButton.isEnabled }
        #expect(controller.undoButton.isEnabled, "Clear All can be undone")
    }

    @Test(arguments: [CGSize(width: 375, height: 667), CGSize(width: 1_024, height: 768)])
    func aReopenedAttachmentOffersOnlyUpdate(size: CGSize) {
        let host = Host(Self.state(marks: 1, origin: .composer(UUID())), size: size)
        let controller = host.controller
        #expect(controller.addButton.configuration?.title == "Update")
        #expect(controller.addButton.isEnabled)
        #expect(!Self.isShown(controller.sendButton, in: controller))
        #expect(!Self.isShown(controller.captionField, in: controller))
    }

    @Test func aFailedSendSaysWhyAndOffersTryAgain() {
        var state = Self.state(marks: 1)
        state.caption = "Move it up"
        state.phase = .failed(.send, "The connection was lost.")
        let host = Host(state)
        let controller = host.controller
        #expect(controller.errorLabel.text?.contains("The connection was lost.") == true)
        #expect(Self.isShown(controller.errorLabel, in: controller))
        #expect(controller.sendButton.configuration?.title == "Try Again")
        #expect(controller.sendButton.isEnabled)
        #expect(controller.addButton.configuration?.title == "Add to Message")
        #expect(controller.captionField.text == "Move it up")
    }

    @Test(arguments: [ImageAnnotator.State.Phase.exporting(.send), .exporting(.add), .sending])
    func onlyCloseWorksWhileBusyAndGoesBackToEditing(phase: ImageAnnotator.State.Phase) async {
        var state = Self.state(marks: 1)
        state.caption = "Move it up"
        state.phase = phase
        let host = Host(state)
        let controller = host.controller
        for button in [controller.sendButton, controller.addButton, controller.undoButton, controller.clearButton] {
            #expect(button.isEnabled == false)
        }
        #expect(controller.captionField.isEnabled == false)
        #expect(controller.canvas.isUserInteractionEnabled == false)
        #expect(controller.closeButton.isEnabled)

        controller.closeButton.sendActions(for: .primaryActionTriggered)
        await settle { controller.sendButton.isEnabled }
        #expect(controller.addButton.isEnabled)
        #expect(controller.captionField.text == "Move it up")
        #expect(host.store.editing.annotation.marks.count == 1)
    }

    @Test func typingATextMarkSwapsTheToolsForTheColors() async throws {
        let host = Host(Self.state())
        let (controller, store) = (host.controller, host.store)
        #expect(Self.isShown(try #require(controller.toolBar.toolButtons[.pen]), in: controller))
        #expect(!Self.isShown(try #require(controller.toolBar.colorButtons[.blue]), in: controller))

        store.send(.edit(.beginText(at: CGPoint(x: 0.2, y: 0.2))))
        let blue = try #require(controller.toolBar.colorButtons[.blue])
        await settle { Self.isShown(blue, in: controller) }
        blue.sendActions(for: .primaryActionTriggered)
        #expect(store.editing.textEntry?.color == .blue)
        #expect(!Self.isShown(controller.captionField, in: controller))
    }

    /// Every size the bars have to fit: the smallest phone, upright and on its
    /// side, a large phone, an iPad, and a narrow iPad window.
    @Test(arguments: [
        CGSize(width: 375, height: 667), CGSize(width: 667, height: 375), CGSize(width: 440, height: 956),
        CGSize(width: 1_024, height: 1_366), CGSize(width: 320, height: 700)
    ])
    func everyControlFitsWithAFullSizeTouchTarget(size: CGSize) {
        let host = Host(Self.state(marks: 1), size: size)
        let controller = host.controller
        let bars: [UIView] = [
            controller.closeButton, controller.undoButton, controller.redoButton, controller.clearButton,
            controller.captionField, controller.sendButton, controller.addButton, controller.toolBar.paletteButton
        ] + Array(controller.toolBar.toolButtons.values)
        let frames = bars.map { $0.convert($0.bounds, to: controller.view) }
        for (control, frame) in zip(bars, frames) {
            let name = control.accessibilityIdentifier ?? "?"
            #expect(controller.view.bounds.contains(frame), "\(name) is on screen")
            #expect(frame.width >= 43.9 && frame.height >= 43.9, "\(name) can be hit")
        }
        for (index, frame) in frames.enumerated() {
            for other in frames[(index + 1)...] {
                let overlap = frame.intersection(other)
                #expect(overlap.isNull || overlap.width < 1 || overlap.height < 1, "controls overlap")
            }
        }
        #expect(controller.canvas.frame.height > 100, "the image keeps room")
    }

    // MARK: Composer chip

    @Test func tappingAChipsBodyEditsAndOnlyTheCrossRemoves() throws {
        let source = ImageAnnotationSource(url: URL(filePath: "/tmp/source"), filename: "page.png")
        let file = ChatFile(
            id: UUID(), url: URL(filePath: "/tmp/annotated.png"), filename: "page-annotated.png", mime: "image/png", kind: .photo,
            annotated: ImageAnnotationAttachment(source: source, annotation: ImageAnnotation(pixelSize: Self.size))
        )
        var state = Composer.State()
        state.attachments = [file]
        let store = Store(initialState: state) { Composer() }
        var edited: [ChatFile.ID] = []
        let composer = ComposerView(store: store, pick: { _ in }, pasteAttachments: { _ in }, editAnnotated: { edited.append($0) })
        composer.frame = CGRect(x: 0, y: 0, width: 375, height: 120)
        composer.layoutIfNeeded()
        let chip = try #require(Self.descendants(of: composer).compactMap { $0 as? AnnotatedChipView }.first)

        chip.editButton.sendActions(for: .primaryActionTriggered)
        #expect(edited == [file.id])
        #expect(store.attachments.count == 1)
        #expect(!chip.editButton.frame.intersects(chip.removeButton.frame))

        chip.removeButton.sendActions(for: .primaryActionTriggered)
        #expect(store.attachments.isEmpty)
    }

    // MARK: Support

    private static func isShown(_ view: UIView, in controller: UIViewController) -> Bool {
        let ancestors = sequence(first: view, next: \.superview)
        return view.isDescendant(of: controller.view) && ancestors.allSatisfy { !$0.isHidden }
    }

    private static func descendants(of view: UIView) -> [UIView] {
        view.subviews + view.subviews.flatMap(descendants)
    }
}
