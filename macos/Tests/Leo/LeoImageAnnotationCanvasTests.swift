import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Mouse and keyboard on the editor's canvas, in a window off screen.
@MainActor struct LeoImageAnnotationCanvasTests {
    /// A key press never reaches a window behind the canvas.
    private final class BackstopView: NSView {
        private(set) var commands: [Selector] = []
        override func doCommand(by selector: Selector) { commands.append(selector) }
    }

    private final class KeyableWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    /// A 400 × 200 image fitted into a smaller canvas.
    @MainActor private final class Stage {
        static let pixelSize = CGSize(width: 400, height: 200)
        let outlet = LeoImageAnnotatorModelTests.Outlet()
        let model: LeoImageAnnotatorModel
        let canvas: LeoImageAnnotationCanvasView
        let backstop = BackstopView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        let window: NSWindow

        init(marks: [ImageMark] = []) throws {
            let context = try #require(CGContext(
                data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            let image = try #require(context.makeImage())
            let annotation = marks.reduce(ImageAnnotation(pixelSize: Self.pixelSize)) { $0.adding($1) }
            let outlet = outlet
            model = LeoImageAnnotatorModel(
                attachment: ImageAnnotationAttachment(
                    source: ImageAnnotationSource(url: URL(filePath: "/nowhere/a.png"), filename: "a.png"), annotation: annotation),
                origin: .thread,
                actions: .init(
                    export: { ImageAnnotationExport(url: URL(filePath: "/nowhere/b.png"), filename: "b.png", mime: "image/png", attachment: $0) },
                    addToMessage: { _, _ in }, send: { _, _, _ in }, discardExport: { _ in }))
            model.onFinish = { outlet.finished($0) }
            canvas = LeoImageAnnotationCanvasView(model: model, image: image)
            window = KeyableWindow(
                contentRect: NSRect(x: -6000, y: -6000, width: 300, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            canvas.frame = backstop.bounds
            backstop.addSubview(canvas)
            window.contentView = backstop
            window.orderBack(nil)
            canvas.layoutSubtreeIfNeeded()
            canvas.overlay.takeFocus()
        }

        deinit { MainActor.assumeIsolated { window.close() } }

        var marks: [ImageMark] { model.editing.annotation.marks }
        var entry: LeoImageAnnotationTextEntry? { canvas.overlay.textEntry }

        func pick(_ tool: ImageAnnotationTool) {
            model.edit { $0.picking(tool) }
            canvas.overlay.refresh()
        }

        /// A normalized image point in window coordinates.
        private func location(_ point: CGPoint) -> CGPoint {
            let rect = canvas.overlay.imageRect()
            return canvas.overlay.convert(
                CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height), to: nil)
        }

        private func mouse(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: location(point), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: clicks, pressure: 1))
        }

        /// Through normalized image points, as a real drag goes.
        func drag(_ points: [CGPoint]) throws {
            let target = canvas.overlay
            target.mouseDown(with: try mouse(.leftMouseDown, points[0]))
            for point in points.dropFirst() { target.mouseDragged(with: try mouse(.leftMouseDragged, point)) }
            target.mouseUp(with: try mouse(.leftMouseUp, points[points.count - 1]))
        }

        func click(_ point: CGPoint, clicks: Int = 1) throws {
            canvas.overlay.mouseDown(with: try mouse(.leftMouseDown, point, clicks: clicks))
            canvas.overlay.mouseUp(with: try mouse(.leftMouseUp, point, clicks: clicks))
        }

        /// To whatever has the keyboard.
        func press(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) throws {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode))
            window.firstResponder?.keyDown(with: event)
        }

        func pressEscape() throws { try press("\u{1b}", keyCode: 53) }
        func pressDelete() throws { try press("\u{7f}", keyCode: 51) }
    }

    /// Mouse locations are whole points at most fractions of a pixel off.
    private static let tolerance = 0.01

    private func isNear(_ a: CGPoint, _ b: CGPoint) -> Bool {
        abs(a.x - b.x) < Self.tolerance && abs(a.y - b.y) < Self.tolerance
    }

    private static let box = ImageMark(id: UUID(), color: .red, shape: .box(CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)))
    /// On the box's edge.
    private static let onBox = CGPoint(x: 0.4, y: 0.2)
    private static let label = ImageMark(id: UUID(), color: .red, shape: .text("Cut off", at: CGPoint(x: 0.3, y: 0.3)))

    private func center(of mark: ImageMark) -> CGPoint {
        let bounds = ImageAnnotationRenderer.bounds(of: mark, pixelSize: Stage.pixelSize)
        return CGPoint(x: bounds.midX, y: bounds.midY)
    }

    private func boxOrigin(_ stage: Stage) -> CGPoint? {
        guard case .box(let rect)? = stage.marks.first?.shape else { return nil }
        return rect.origin
    }

    // MARK: Focus

    /// Opening the editor asks for the keys before SwiftUI has put the canvas
    /// in the window; Escape and Delete would then do nothing until a click.
    @Test func keysAskedForBeforeTheCanvasIsInItsWindowArriveWithIt() async throws {
        let stage = try Stage()
        stage.canvas.removeFromSuperview()
        stage.canvas.update(focusRequest: 1)
        await mainQueueDrained()
        stage.backstop.addSubview(stage.canvas)
        await mainQueueDrained()
        #expect(stage.window.firstResponder === stage.canvas.overlay)
    }

    private func mainQueueDrained() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    // MARK: Drawing

    @Test(arguments: [false, true])
    func aDragDrawsOneMarkWhereItWasOnTheImage(isZoomed: Bool) throws {
        let stage = try Stage()
        if isZoomed {
            stage.canvas.setMagnification(2)
            stage.canvas.layoutSubtreeIfNeeded()
        }
        stage.pick(.arrow)
        // Inside what a zoomed canvas shows of the image's middle.
        let start = CGPoint(x: 0.45, y: 0.4), end = CGPoint(x: 0.55, y: 0.6)
        try stage.drag([start, CGPoint(x: 0.5, y: 0.5), end])
        #expect(stage.marks.count == 1)
        guard case .arrow(let from, let to)? = stage.marks.first?.shape else {
            Issue.record("Expected an arrow")
            return
        }
        #expect(isNear(from, start))
        #expect(isNear(to, end))
        stage.model.edit { $0.undoing() }
        #expect(stage.marks.isEmpty)
    }

    @Test(arguments: [ImageAnnotationTool.pen, .arrow, .box, .select])
    func aClickWithoutADragDrawsNothing(tool: ImageAnnotationTool) throws {
        let stage = try Stage()
        stage.pick(tool)
        try stage.click(CGPoint(x: 0.5, y: 0.5))
        #expect(stage.marks.isEmpty)
    }

    @Test func aDragThatLeavesTheImageStopsAtItsEdge() throws {
        let stage = try Stage()
        stage.pick(.box)
        try stage.drag([CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1.02, y: 1.3)])
        guard case .box(let rect)? = stage.marks.first?.shape else {
            Issue.record("Expected a box")
            return
        }
        #expect(isNear(CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: 1, y: 1)))
    }

    // MARK: Selecting

    @Test func aMarkIsMovedByDraggingAndDeletedByKey() throws {
        let stage = try Stage(marks: [Self.box])
        stage.pick(.select)
        try stage.drag([Self.onBox, CGPoint(x: 0.5, y: 0.3)])
        #expect(boxOrigin(stage).map { isNear($0, CGPoint(x: 0.3, y: 0.3)) } == true)
        try stage.pressDelete()
        #expect(stage.marks.isEmpty)
        stage.window.firstResponder?.tryToPerform(Selector(("undo:")), with: nil)
        #expect(stage.marks.count == 1)
        stage.window.firstResponder?.tryToPerform(Selector(("undo:")), with: nil)
        #expect(boxOrigin(stage).map { isNear($0, CGPoint(x: 0.2, y: 0.2)) } == true)
        stage.window.firstResponder?.tryToPerform(Selector(("redo:")), with: nil)
        #expect(boxOrigin(stage).map { isNear($0, CGPoint(x: 0.3, y: 0.3)) } == true)
    }

    /// A narrow pane: a box over the selected text, a circle under it, and
    /// room at the left only a little lower than the text's middle.
    @Test func editAndDeleteSlideAlongASideToStayClearOfMarks() {
        let bounds = CGRect(x: 0, y: 0, width: 320, height: 400)
        let selected = CGRect(x: 228, y: 156, width: 48, height: 25)
        let box = CGRect(x: 219, y: 120, width: 85, height: 39), circle = CGRect(x: 176, y: 193, width: 41, height: 22)
        let bar = LeoImageAnnotationSelectionBar.frame(
            size: CGSize(width: 129, height: 27), beside: selected, in: bounds, avoiding: [box, circle])
        #expect(bounds.contains(bar))
        #expect(!bar.intersects(selected) && !bar.intersects(box) && !bar.intersects(circle))
    }

    @Test func deleteStaysClearOfAMarkRightUnderTheSelection() throws {
        let under = ImageMark(id: UUID(), color: .red, shape: .text("Cut off", at: CGPoint(x: 0.35, y: 0.65)))
        let stage = try Stage(marks: [Self.box, under])
        stage.pick(.select)
        try stage.click(Self.onBox)
        let overlay = stage.canvas.overlay, image = overlay.imageRect()
        let bar = try #require(overlay.subviews.first { $0 is LeoImageAnnotationSelectionBar })
        let bounds = ImageAnnotationRenderer.bounds(of: under, pixelSize: Stage.pixelSize)
        let covered = CGRect(
            x: image.minX + bounds.minX * image.width, y: image.minY + bounds.minY * image.height,
            width: bounds.width * image.width, height: bounds.height * image.height)
        #expect(!bar.isHidden)
        #expect(overlay.bounds.contains(bar.frame))
        #expect(!bar.frame.intersects(covered))
    }

    @Test func doubleClickingTextEditsItInPlace() throws {
        let stage = try Stage(marks: [Self.label])
        stage.pick(.select)
        let point = center(of: Self.label)
        try stage.click(point)
        #expect(stage.model.editing.selection == Self.label.id)
        try stage.click(point, clicks: 2)
        let entry = try #require(stage.entry)
        #expect(entry.string == "Cut off")
        #expect(stage.window.firstResponder === entry)
        entry.insertText("!", replacementRange: NSRange(location: 7, length: 0))
        try stage.click(CGPoint(x: 0.9, y: 0.9))
        #expect(stage.marks.map(\.shape) == [.text("Cut off!", at: CGPoint(x: 0.3, y: 0.3))])
    }

    // MARK: Text

    @Test func clickingElsewhereCommitsWhatAnInputMethodIsStillComposing() throws {
        let stage = try Stage()
        stage.pick(.text)
        try stage.click(CGPoint(x: 0.3, y: 0.3))
        let entry = try #require(stage.entry)
        entry.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        try stage.click(CGPoint(x: 0.8, y: 0.8))
        // The click that commits doesn't also start new text.
        #expect(stage.entry == nil)
        #expect(stage.marks.count == 1)
        guard case .text(let text, _)? = stage.marks.first?.shape else {
            Issue.record("Expected text")
            return
        }
        #expect(text == "にほん")
        #expect(stage.window.firstResponder === stage.canvas.overlay)
    }

    enum Ending: CaseIterable { case send, addToMessage, tool }

    /// Nothing tells the canvas first when a button outside it is pressed.
    @Test(arguments: Ending.allCases)
    func finishingKeepsWhatAnInputMethodIsStillComposing(_ ending: Ending) async throws {
        let stage = try Stage()
        stage.pick(.text)
        try stage.click(CGPoint(x: 0.3, y: 0.3))
        try #require(stage.entry).setMarkedText(
            "にほん", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        switch ending {
        case .send: await stage.model.send(refusal: nil)
        case .addToMessage: await stage.model.addToMessage()
        case .tool: stage.model.edit { $0.picking(.pen) }
        }
        stage.canvas.update(focusRequest: 0)
        #expect(stage.entry == nil)
        #expect(stage.marks.count == 1)
        guard case .text(let text, _)? = stage.marks.first?.shape else {
            Issue.record("Expected text")
            return
        }
        #expect(text == "にほん")
    }

    @Test func undoWhileTypingUndoesTypingAndKeepsTheTextOpen() throws {
        let stage = try Stage(marks: [Self.box])
        stage.pick(.text)
        try stage.click(CGPoint(x: 0.7, y: 0.7))
        let entry = try #require(stage.entry)
        let undo = NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        #expect(!entry.validateMenuItem(undo))
        entry.insertText("Hi", replacementRange: NSRange(location: 0, length: 0))
        #expect(entry.validateMenuItem(undo))

        stage.window.firstResponder?.tryToPerform(Selector(("undo:")), with: nil)
        #expect(stage.entry === entry)
        #expect(stage.model.editing.textEntry?.text == "")
        #expect(stage.marks.count == 1)
        #expect(entry.validateMenuItem(redo))
        stage.window.firstResponder?.tryToPerform(Selector(("redo:")), with: nil)
        #expect(stage.model.editing.textEntry?.text == "Hi")
    }

    @Test func pickingAToolWhileTypingCommitsTheTextAndKeepsTheKeyboard() async throws {
        let stage = try Stage()
        stage.pick(.text)
        try stage.click(CGPoint(x: 0.3, y: 0.3))
        try #require(stage.entry).insertText("Hi", replacementRange: NSRange(location: 0, length: 0))
        stage.model.edit { $0.picking(.pen) }
        stage.canvas.update(focusRequest: 0)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        #expect(stage.marks.count == 1)
        #expect(stage.window.firstResponder === stage.canvas.overlay)
    }

    /// Small system text is spaced wider, so a smaller font would overflow.
    @Test func typedTextIsAsWideAsTheTextItBecomes() throws {
        let stage = try Stage()
        stage.canvas.frame.size = CGSize(width: 120, height: 300)
        stage.canvas.layoutSubtreeIfNeeded()
        stage.pick(.text)
        try stage.click(CGPoint(x: 0.1, y: 0.5))
        let entry = try #require(stage.entry)
        entry.insertText("The total is cut off", replacementRange: NSRange(location: 0, length: 0))
        let layout = try #require(entry.layoutManager), container = try #require(entry.textContainer)
        layout.ensureLayout(for: container)
        let typed = layout.usedRect(for: container).width + 2 * entry.textContainerInset.width
        // Half a point: rounding between the two layouts, far below a letter.
        #expect(abs(typed - entry.textFrame.width) < 0.5)
    }

    @Test func escapeWhileComposingLeavesTheTextOpen() throws {
        let stage = try Stage()
        stage.pick(.text)
        try stage.click(CGPoint(x: 0.3, y: 0.3))
        let entry = try #require(stage.entry)
        entry.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        entry.cancelOperation(nil)
        #expect(stage.entry === entry)
        #expect(stage.model.editing.textEntry != nil)
    }

    @Test func typedTextNeverReachesTheWindowsUndo() throws {
        let stage = try Stage()
        stage.pick(.text)
        try stage.click(CGPoint(x: 0.3, y: 0.3))
        let entry = try #require(stage.entry)
        entry.insertText("Hi", replacementRange: NSRange(location: 0, length: 0))
        #expect(stage.window.undoManager?.canUndo != true)
        #expect(entry.undoManager?.canUndo == true)
    }

    @Test func aParkedEditorComesBackWithItsTextStillOpen() async throws {
        let stage = try Stage()
        stage.pick(.text)
        try stage.click(CGPoint(x: 0.3, y: 0.3))
        try #require(stage.entry).insertText("Half", replacementRange: NSRange(location: 0, length: 0))
        stage.canvas.removeFromSuperview()
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        #expect(stage.model.editing.textEntry?.text == "Half")
        #expect(stage.marks.isEmpty)
    }

    // MARK: Keys

    @Test func escapeEndsTextThenTheSelectionThenAsksToLeave() throws {
        let stage = try Stage(marks: [Self.box])
        stage.pick(.text)
        try stage.click(CGPoint(x: 0.7, y: 0.7))
        try #require(stage.entry).insertText("Hi", replacementRange: NSRange(location: 0, length: 0))
        try stage.pressEscape()
        #expect(stage.entry == nil)
        #expect(stage.marks.count == 2)

        stage.pick(.select)
        try stage.click(Self.onBox)
        #expect(stage.model.editing.selection == Self.box.id)
        try stage.pressEscape()
        #expect(stage.model.editing.selection == nil)
        #expect(!stage.model.isConfirmingDiscard)
        try stage.pressEscape()
        #expect(stage.model.isConfirmingDiscard)
    }

    @Test func arrowKeysDoNothingAndGoNowhereElse() throws {
        let stage = try Stage(marks: [Self.box])
        stage.pick(.select)
        try stage.click(Self.onBox)
        let before = stage.model.editing
        for (character, code) in [(NSLeftArrowFunctionKey, 123), (NSRightArrowFunctionKey, 124), (NSDownArrowFunctionKey, 125)] {
            let characters = String(UnicodeScalar(UInt16(character)).map(Character.init) ?? " ")
            try stage.press(characters, keyCode: UInt16(code), modifiers: [.function, .numericPad])
        }
        #expect(stage.model.editing == before)
        #expect(stage.backstop.commands.isEmpty)
        #expect(stage.outlet.outcomes.isEmpty)
    }

    // MARK: Zoom

    @Test func theImageRefitsTheCanvasUntilTheUserZooms() throws {
        let stage = try Stage()
        let fitted = stage.canvas.overlay.imageRect()
        #expect(stage.canvas.bounds.contains(fitted))
        stage.canvas.frame.size = CGSize(width: 200, height: 300)
        stage.canvas.layoutSubtreeIfNeeded()
        let refitted = stage.canvas.overlay.imageRect()
        #expect(refitted.width < fitted.width)
        #expect(stage.canvas.bounds.contains(refitted))

        stage.canvas.setMagnification(2)
        stage.canvas.frame.size = CGSize(width: 250, height: 300)
        stage.canvas.layoutSubtreeIfNeeded()
        #expect(stage.canvas.overlay.imageRect().width > stage.canvas.bounds.width)
    }
}
