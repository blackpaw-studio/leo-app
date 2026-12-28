import XCTest

/// Marking up a chat image with real touches, against
/// `-chatImagesFixture -annotateFixture`: agent-0's last message is a phone
/// screenshot, and a send succeeds (or fails with `-annotateSendFails`).
final class LeoChatAnnotateTests: XCTestCase {
    private static let imageAspect: CGFloat = 402.0 / 874.0

    override func setUp() { continueAfterFailure = false }

    private func openEditor(_ extra: [String] = ["-noAnimationsForUITests"]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-navFixture", "-chatImagesFixture", "-annotateFixture"] + extra
        app.launch()
        let row = app.cells["chat.agent-0"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        let image = element(app, "chat.image.pic-solo")
        XCTAssertTrue(image.waitForExistence(timeout: 20))
        image.tap()
        tap(app, "chat.imageViewer.annotate")
        XCTAssertTrue(element(app, "chat.annotate.canvas").waitForExistence(timeout: 10))
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ app: XCUIApplication, _ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(app, id)
        XCTAssertTrue(target.waitForExistence(timeout: 10), "\(id) exists", file: file, line: line)
        target.tap()
    }

    private func waitUntil(_ element: XCUIElement, _ format: String, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 15), .completed, message, file: file, line: line)
    }

    private func snapshot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let dir = ProcessInfo.processInfo.environment["LEO_SCREENSHOTS"] else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appending(path: "\(name).png"))
    }

    /// A point of the picture, which is fitted in the middle of the canvas.
    private func point(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        let canvas = element(app, "chat.annotate.canvas")
        let frame = canvas.frame
        let height = min(frame.height, frame.width / Self.imageAspect)
        let size = CGSize(width: height * Self.imageAspect, height: height)
        let offset = CGVector(dx: (frame.width - size.width) / 2 + x * size.width, dy: (frame.height - size.height) / 2 + y * size.height)
        return canvas.coordinate(withNormalizedOffset: .zero).withOffset(offset)
    }

    private func drag(_ app: XCUIApplication, _ tool: String, _ from: (CGFloat, CGFloat), _ to: (CGFloat, CGFloat)) {
        tap(app, "chat.annotate.tool.\(tool)")
        point(app, from.0, from.1).press(forDuration: 0.05, thenDragTo: point(app, to.0, to.1))
    }

    func testMarksUpAnImageAndAddsItToTheMessage() {
        let app = openEditor()
        XCTAssertFalse(element(app, "chat.annotate.send").isEnabled)
        XCTAssertFalse(element(app, "chat.annotate.add").isEnabled)
        snapshot("1-no-marks")

        drag(app, "box", (0.03, 0.88), (0.97, 0.97))
        drag(app, "arrow", (0.35, 0.78), (0.5, 0.87))
        tap(app, "chat.annotate.palette")
        tap(app, "chat.annotate.color.blue")
        drag(app, "pen", (0.78, 0.4), (0.97, 0.39))
        tap(app, "chat.annotate.palette")
        tap(app, "chat.annotate.color.red")

        tap(app, "chat.annotate.tool.text")
        point(app, 0.12, 0.72).tap()
        XCTAssertTrue(element(app, "chat.annotate.text").waitForExistence(timeout: 10))
        app.typeText("Too low")
        XCTAssertTrue(element(app, "chat.annotate.color.green").isHittable, "colors are offered while typing")
        snapshot("2-text-entry")
        element(app, "chat.annotate.canvas").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        waitUntil(element(app, "chat.annotate.canvas"), "label CONTAINS '4'", "all four marks are on the image")
        waitUntil(app.keyboards.firstMatch, "exists == false", "the keyboard leaves with the text")
        snapshot("3-four-marks")

        tap(app, "chat.annotate.tool.select")
        point(app, 0.2, 0.74).tap()
        XCTAssertTrue(app.buttons["chat.annotate.editMark"].waitForExistence(timeout: 5), "text offers Edit")
        snapshot("4-selected-text")
        app.buttons["chat.annotate.editMark"].tap()
        XCTAssertEqual(element(app, "chat.annotate.text").value as? String, "Too low", "Edit reopens the text")
        element(app, "chat.annotate.canvas").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        waitUntil(app.keyboards.firstMatch, "exists == false", "the keyboard leaves with the text")
        waitUntil(element(app, "chat.annotate.canvas"), "label CONTAINS '4'", "editing the text added no mark")

        tap(app, "chat.annotate.caption")
        app.typeText("Move the button up")
        snapshot("5-caption-entry")
        // The caption row hides Add to Message on a phone; let go of the keyboard first.
        if !element(app, "chat.annotate.add").isHittable {
            element(app, "chat.annotate.canvas").coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).tap()
        }
        tap(app, "chat.annotate.add")

        let edit = element(app, "chat.composer.annotated.edit")
        XCTAssertTrue(edit.waitForExistence(timeout: 15), "the marked-up image is attached")
        XCTAssertFalse(element(app, "chat.imageViewer.close").exists, "the viewer closed too")
        XCTAssertEqual(element(app, "chat.composer.text").value as? String, "Move the button up")
        waitUntil(app.keyboards.firstMatch, "exists == true", "the composer has the keyboard")
        snapshot("6-composer-chip")

        edit.tap()
        waitUntil(element(app, "chat.annotate.add"), "label == 'Update'", "a reopened image offers Update")
        XCTAssertFalse(element(app, "chat.annotate.send").exists)
        waitUntil(element(app, "chat.annotate.canvas"), "label CONTAINS '4'", "its marks came back")
        snapshot("7-update")
        tap(app, "chat.annotate.clear")
        drag(app, "box", (0.1, 0.1), (0.6, 0.3))
        tap(app, "chat.annotate.add")
        XCTAssertTrue(edit.waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons.matching(identifier: "chat.composer.annotated.edit").count, 1, "it replaced the attachment")
    }

    func testAFailedSendKeepsTheMarks() {
        let app = openEditor(["-annotateSendFails"])
        drag(app, "box", (0.03, 0.88), (0.97, 0.97))
        tap(app, "chat.annotate.caption")
        app.typeText("Move the button up\n")
        waitUntil(element(app, "chat.annotate.send"), "label == 'Try Again' AND enabled == true", "a failed send can be retried")
        XCTAssertTrue(element(app, "chat.annotate.error").exists)
        XCTAssertEqual(element(app, "chat.annotate.caption").value as? String, "Move the button up")
        XCTAssertTrue(element(app, "chat.annotate.canvas").label.contains("1"), "the mark is still there")
        snapshot("8-send-failed")

        tap(app, "chat.annotate.close")
        XCTAssertTrue(app.alerts.buttons["Discard"].waitForExistence(timeout: 5), "unsaved marks ask first")
        snapshot("9-discard")
        app.alerts.buttons["Discard"].tap()
        XCTAssertTrue(element(app, "chat.imageViewer.annotate").waitForExistence(timeout: 10), "back in the viewer")
        waitUntil(element(app, "chat.annotate.canvas"), "exists == false", "the editor closed")
    }

    /// How much of `view`'s width the picture takes, from the page's white
    /// against the black around it.
    private func imageWidth(in view: XCUIElement) throws -> CGFloat {
        let shot = try XCTUnwrap(view.screenshot().image.cgImage)
        let columns = 200
        let band = CGRect(x: 0, y: CGFloat(shot.height) * 0.45, width: CGFloat(shot.width), height: CGFloat(shot.height) * 0.1)
        var pixels = [UInt8](repeating: 0, count: columns)
        let context = try XCTUnwrap(CGContext(
            data: &pixels, width: columns, height: 1, bitsPerComponent: 8, bytesPerRow: columns,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.interpolationQuality = .high
        context.draw(try XCTUnwrap(shot.cropping(to: band)), in: CGRect(x: 0, y: 0, width: columns, height: 1))
        let lit = pixels.indices.filter { pixels[$0] > 100 }
        return CGFloat(try XCTUnwrap(lit.last) - XCTUnwrap(lit.first) + 1) / CGFloat(columns)
    }

    func testPinchingZoomsTheImageAndDrawsNothing() throws {
        let app = openEditor()
        let canvas = element(app, "chat.annotate.canvas")
        let fitted = try imageWidth(in: canvas)
        canvas.pinch(withScale: 3, velocity: 3)
        // A synthetic pinch lands well short of the scale it was asked for.
        XCTAssertGreaterThan(try imageWidth(in: canvas), fitted * 1.15, "the image grew")
        XCTAssertTrue(canvas.label.contains("0"), "the pinch drew nothing")
        XCTAssertFalse(element(app, "chat.annotate.undo").isEnabled)

        tap(app, "chat.annotate.tool.box")
        let (from, to) = (CGVector(dx: 0.2, dy: 0.3), CGVector(dx: 0.8, dy: 0.6))
        canvas.coordinate(withNormalizedOffset: from).press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: to))
        waitUntil(canvas, "label CONTAINS '1'", "one finger still draws")
        snapshot("11-zoomed")
    }

    func testClosingDuringAStuckSendGoesBackToEditing() {
        let app = openEditor(["-annotateSendHangs"])
        drag(app, "box", (0.03, 0.88), (0.97, 0.97))
        tap(app, "chat.annotate.caption")
        app.typeText("Move the button up\n")
        waitUntil(element(app, "chat.annotate.send"), "enabled == false", "it is sending")
        waitUntil(app.keyboards.firstMatch, "exists == false", "the keyboard leaves with the send")
        XCTAssertTrue(element(app, "chat.annotate.close").isEnabled)
        let sendingFrame = element(app, "chat.annotate.canvas").frame
        snapshot("12-sending")

        tap(app, "chat.annotate.close")
        waitUntil(element(app, "chat.annotate.send"), "label == 'Send' AND enabled == true", "it can be sent again")
        // The title's line height can round the bar a pixel taller than the
        // spinner does; nobody sees less than a point.
        let unseen: CGFloat = 1
        let editingFrame = element(app, "chat.annotate.canvas").frame
        XCTAssertEqual(editingFrame.height, sendingFrame.height, accuracy: unseen, "sending doesn't move the image")
        XCTAssertFalse(element(app, "chat.annotate.error").exists)
        XCTAssertEqual(element(app, "chat.annotate.caption").value as? String, "Move the button up")
        XCTAssertTrue(element(app, "chat.annotate.canvas").label.contains("1"), "the mark is still there")

        tap(app, "chat.annotate.close")
        XCTAssertTrue(app.alerts.buttons["Discard"].waitForExistence(timeout: 5), "leaving asks as usual")
    }

    func testSendingGoesBackToTheThread() {
        let app = openEditor()
        drag(app, "box", (0.03, 0.88), (0.97, 0.97))
        tap(app, "chat.annotate.send")
        let sent = app.textViews.matching(NSPredicate(format: "label == 'Marked up basket.png'")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 20), "the message is in the thread")
        snapshot("10-sent")
        waitUntil(element(app, "chat.imageViewer.close"), "exists == false", "the viewer closed too")
        XCTAssertFalse(element(app, "chat.composer.annotated.edit").exists)
    }
}
