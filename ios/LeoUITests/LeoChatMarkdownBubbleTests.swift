import XCTest

/// Captures the Markdown bubbles from `-navFixture -chatMarkdownFixture` for a
/// human to inspect: the agent's and your own all-blocks message, and plain
/// text. Only runs with `TEST_RUNNER_LEO_SCREENSHOTS=<dir>`; set
/// `TEST_RUNNER_LEO_SHOT_TAG` to name the pass (light, dark, xl).
final class LeoChatMarkdownBubbleTests: XCTestCase {
    private var directory: String?
    private var tag: String { ProcessInfo.processInfo.environment["LEO_SHOT_TAG"] ?? "shot" }

    override func setUpWithError() throws {
        continueAfterFailure = false
        directory = ProcessInfo.processInfo.environment["LEO_SCREENSHOTS"]
        try XCTSkipIf(directory == nil, "set TEST_RUNNER_LEO_SCREENSHOTS to capture")
    }

    private func capture(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(tag)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let directory else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let file = URL(fileURLWithPath: directory).appending(path: "\(tag)-\(name).png")
        try? screenshot.pngRepresentation.write(to: file)
    }

    func testCapturesTheMarkdownBubbles() {
        let app = XCUIApplication()
        app.launchArguments = ["-navFixture", "-chatMarkdownFixture", "-noAnimationsForUITests"]
        app.launch()
        let row = app.cells["chat.agent-0"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let thread = app.collectionViews["chat.thread"]
        XCTAssertTrue(thread.waitForExistence(timeout: 10))
        capture("1-bottom")
        // The agent's fixture message is above the plain ones: scroll up a page at a time.
        for page in 2...6 {
            thread.swipeDown()
            capture("\(page)-up")
        }
    }
}
