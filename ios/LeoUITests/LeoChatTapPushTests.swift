import XCTest

/// A real chat push, tapped on its banner: the tap goes through
/// `UNUserNotificationCenter didReceive`, then scene activation, not a
/// synthetic action. A UI test can't send the push, so a harness runs
/// `xcrun simctl push` (see `ios/scripts/chat-tap-push.sh`) around it:
///
///   TEST_RUNNER_LEO_TAP_PUSH_DIR=<dir>  the test writes `push-ready` there and
///     waits for the banner the harness pushes.
///   TEST_RUNNER_LEO_TAP_PUSH_LAUNCH     `warm` (default): the app is open on the
///     inbox and backgrounded; `chat`: a chat is open first; `cold`: terminated.
///   TEST_RUNNER_LEO_TAP_PUSH_LOAD_DELAY seconds the fixture's daemons load late.
///   TEST_RUNNER_LEO_TAP_PUSH_EVENTS     set: agent-1 chat, seen and sequence-gap events stream in.
final class LeoChatTapPushTests: XCTestCase {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }
    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }
    private let body = "Fixture chat ping"

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "iPhone only")
        try XCTSkipUnless(environment["LEO_TAP_PUSH_DIR"] != nil, "Set TEST_RUNNER_LEO_TAP_PUSH_DIR (see ios/scripts/chat-tap-push.sh)")
    }

    override func tearDown() {
        // The cold launch runs the fixture without arguments: undo that.
        guard environment["LEO_TAP_PUSH_DIR"] != nil, UIDevice.current.userInterfaceIdiom == .phone else { return super.tearDown() }
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-navFixtureClearSticky"]
        app.launch()
        app.terminate()
        super.tearDown()
    }

    func testTappingAChatPushBannerOpensItsThread() throws {
        let directory = try XCTUnwrap(environment["LEO_TAP_PUSH_DIR"])
        let launch = environment["LEO_TAP_PUSH_LAUNCH"] ?? "warm"
        let app = XCUIApplication()
        var arguments = ["-navFixture", "-navFixtureSticky", "-requestNotificationAuth"]
        if let delay = environment["LEO_TAP_PUSH_LOAD_DELAY"] { arguments += ["-navFixtureLoadDelay", delay] }
        if environment["LEO_TAP_PUSH_EVENTS"] != nil { arguments.append("-navFixtureEvents") }
        app.launchArguments = arguments
        app.launch()
        let allow = springboard.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(app.cells["chat.agent-0"].waitForExistence(timeout: 20))
        if launch == "chat" {
            app.cells["chat.agent-0"].tap()
            XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5))
        }
        if launch == "cold" {
            app.terminate()
        } else {
            XCUIDevice.shared.press(.home)
            _ = app.wait(for: .runningBackgroundSuspended, timeout: 15)
        }

        try Data().write(to: URL(fileURLWithPath: directory).appendingPathComponent("push-ready"))
        let banner = springboard.buttons.matching(NSPredicate(format: "label CONTAINS %@", body)).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 60), "no banner reading \(body)")
        banner.tap()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20), "Leo didn't open")
        XCTAssertTrue(app.navigationBars["agent-1"].waitForExistence(timeout: 20), "agent-1 thread title")
        XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5), "thread")
        XCTAssertFalse(app.staticTexts["No Chat Selected"].exists, "placeholder")
        // Let a late reconnect or event land: the thread must stay.
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCTAssertTrue(app.collectionViews["chat.thread"].exists, "thread after settling")
        XCTAssertFalse(app.staticTexts["No Chat Selected"].exists, "placeholder after settling")
        attach(app, "after-tap")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Chats"].waitForExistence(timeout: 5), "Back lands on the inbox")
        XCTAssertTrue(app.cells["chat.agent-1"].exists)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
