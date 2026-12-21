import UIKit
import XCTest

/// Back from a chat or an agent returns one level at a time on iPhone, with
/// the list intact; each tab keeps its own selection. Runs against the
/// scripted `-navFixture` (no daemon needed).
final class LeoNavStackTests: XCTestCase {
    private let agents = ["agent-0", "agent-1", "agent-2"]

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-navFixture"]
        app.launch()
        XCTAssertTrue(app.cells["chat.agent-0"].waitForExistence(timeout: 10))
        return app
    }

    private func openTab(_ app: XCUIApplication, _ name: String) {
        app.tabBars.buttons[name].tap()
    }

    private func assertAtAgentsList(_ app: XCUIApplication, _ step: String, file: StaticString = #filePath, line: UInt = #line) {
        attach(app, step)
        XCTAssertTrue(app.navigationBars["Agents"].waitForExistence(timeout: 5), "\(step): Agents bar", file: file, line: line)
        for agent in agents {
            XCTAssertTrue(app.cells["agent.\(agent)"].exists, "\(step): row \(agent)", file: file, line: line)
        }
    }

    private func assertAtInbox(_ app: XCUIApplication, _ step: String, file: StaticString = #filePath, line: UInt = #line) {
        attach(app, step)
        XCTAssertTrue(app.navigationBars["Chats"].waitForExistence(timeout: 5), "\(step): Chats bar", file: file, line: line)
        for agent in agents {
            XCTAssertTrue(app.cells["chat.\(agent)"].exists, "\(step): row \(agent)", file: file, line: line)
        }
    }

    private func back(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    func testLaunchesIntoTheInbox() throws {
        let app = launch()
        assertAtInbox(app, "launch")
        XCTAssertTrue(app.tabBars.buttons["Chats"].isSelected)
    }

    func testBackFromAChatOpenedFromTheInboxReturnsToTheInbox() throws {
        let app = launch()
        app.cells["chat.agent-1"].tap()
        XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5))
        back(app)
        assertAtInbox(app, "back-to-inbox")
    }

    func testBackFromAChatStartedFromTheNewChatPickerReturnsToTheInbox() throws {
        let app = launch()
        app.buttons["New Chat"].tap()
        let pick = app.cells["newChat.agent-2"]
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        pick.tap()
        XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5))
        back(app)
        assertAtInbox(app, "back-to-inbox-after-new-chat")
    }

    func testBackFromDetailReturnsToTheAgentsList() throws {
        let app = launch()
        openTab(app, "Agents")
        app.cells["agent.agent-0"].tap()
        XCTAssertTrue(app.cells["agent.chat"].waitForExistence(timeout: 5))
        back(app)
        assertAtAgentsList(app, "back-from-detail")
    }

    func testReopeningTheSameAgentAfterBackShowsItAgain() throws {
        let app = launch()
        openTab(app, "Agents")
        app.cells["agent.agent-0"].tap()
        XCTAssertTrue(app.cells["agent.chat"].waitForExistence(timeout: 5))
        back(app)
        assertAtAgentsList(app, "reopen-first-back")
        app.cells["agent.agent-0"].tap()
        XCTAssertTrue(app.cells["agent.chat"].waitForExistence(timeout: 5))
        back(app)
        assertAtAgentsList(app, "reopen-second-back")
    }

    /// The detail's Chat button opens the thread on the Chats tab; the detail
    /// stays where it was on the Agents tab.
    func testChatFromDetailSwitchesToTheChatsTabAndLeavesTheDetail() throws {
        let app = launch()
        openTab(app, "Agents")
        app.cells["agent.agent-0"].tap()
        XCTAssertTrue(app.cells["agent.chat"].waitForExistence(timeout: 5))
        app.cells["agent.chat"].tap()
        XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Chats"].isSelected, "Chats tab selected")
        back(app)
        assertAtInbox(app, "back-from-chat-to-inbox")
        openTab(app, "Agents")
        XCTAssertTrue(app.cells["agent.chat"].waitForExistence(timeout: 5), "the Agents tab still shows the detail")
        XCTAssertFalse(app.collectionViews["chat.thread"].exists)
    }

    /// Regular width: the inbox stays beside the thread, and the agents list
    /// beside the detail, while the selection moves.
    func testSplitViewKeepsTheListBesideTheSelection() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "regular width only")
        let app = launch()
        app.cells["chat.agent-0"].tap()
        XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5))
        for agent in agents {
            XCTAssertTrue(app.cells["chat.\(agent)"].exists, "ipad chat: row \(agent)")
        }
        attach(app, "ipad-chat")
        app.cells["chat.agent-1"].tap()
        XCTAssertTrue(app.collectionViews["chat.thread"].exists)
        attach(app, "ipad-second-chat")

        openTab(app, "Agents")
        app.cells["agent.agent-0"].tap()
        XCTAssertTrue(app.cells["agent.chat"].waitForExistence(timeout: 5))
        for agent in agents {
            XCTAssertTrue(app.cells["agent.\(agent)"].exists, "ipad detail: row \(agent)")
        }
        attach(app, "ipad-detail")
        app.cells["agent.agent-1"].tap()
        XCTAssertTrue(app.cells["agent.chat"].waitForExistence(timeout: 5))
        attach(app, "ipad-second-agent")
    }

    /// A Pro Max-class iPhone is regular width in landscape: the split view
    /// expands (pulling the secondary off the stack) and collapses again.
    /// Neither may read as the user popping back.
    func testRotatingAcrossTheSizeClassKeepsTheOpenChat() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        let app = launch()
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        app.cells["chat.agent-0"].tap()
        XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5))

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5), "landscape: chat stays")
        attach(app, "rotate-landscape")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5), "portrait again: chat stays")
        attach(app, "rotate-portrait")
        XCTAssertFalse(app.staticTexts["No Chat Selected"].exists, "placeholder")
        back(app)
        assertAtInbox(app, "back-after-rotation")
    }

    /// A chat opened at regular width (landscape Pro Max) moves onto the
    /// iPhone stack when the split view collapses on rotation. Back from
    /// there is the user going back, and the same chat must open again.
    func testBackAfterCollapsingFromRegularWidthThenReopeningShowsTheChat() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        let app = launch()
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        let row = app.cells["chat.agent-0"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        try XCTSkipUnless(row.isHittable && !app.collectionViews["chat.thread"].exists, "needs regular-width landscape")
        row.tap()
        assertThreadShown(app, "landscape open")
        XCUIDevice.shared.orientation = .portrait
        assertThreadShown(app, "collapsed")
        back(app)
        assertAtInbox(app, "back-after-collapse")
        app.cells["chat.agent-0"].tap()
        assertThreadShown(app, "reopen after back")
    }

    /// Acts out a tap on `agent`'s chat push (the app observes this in debug fixtures).
    private func tapNotification(for agent: String) {
        let name = "studio.blackpaw.leo.test.chatNotificationTap.\(agent)" as CFString
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name), nil, nil, true)
    }

    private func assertThreadShown(_ app: XCUIApplication, _ step: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5), "\(step): thread", file: file, line: line)
        XCTAssertFalse(app.staticTexts["No Chat Selected"].exists, "\(step): placeholder", file: file, line: line)
    }

    /// A tap on another chat's push while a chat is open swaps to that chat;
    /// the swap is not the user popping back.
    func testNotificationTapSwapsTheOpenChat() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        let app = launch()
        app.cells["chat.agent-0"].tap()
        XCTAssertTrue(app.collectionViews["chat.thread"].waitForExistence(timeout: 5))
        tapNotification(for: "agent-1")
        XCTAssertTrue(app.navigationBars["agent-1"].waitForExistence(timeout: 5), "agent-1 thread title")
        assertThreadShown(app, "swap")
        attach(app, "notification-swap")
        back(app)
        assertAtInbox(app, "back-after-swap")
    }

    /// The tap that launched the app opens its chat, not the placeholder.
    func testNotificationTapThatLaunchesTheApp() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        let app = XCUIApplication()
        app.launchArguments = ["-navFixture", "-tapChatOnLaunch", "agent-1"]
        app.launch()
        XCTAssertTrue(app.navigationBars["agent-1"].waitForExistence(timeout: 10), "agent-1 thread title")
        assertThreadShown(app, "cold-launch")
        back(app)
        assertAtInbox(app, "back-after-cold-launch-tap")
    }

    func testNotificationTapFromTheChatsList() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        let app = launch()
        tapNotification(for: "agent-1")
        XCTAssertTrue(app.navigationBars["agent-1"].waitForExistence(timeout: 5), "agent-1 thread title")
        assertThreadShown(app, "from-list")
        back(app)
        assertAtInbox(app, "back-after-list-tap")
    }

    func testNotificationTapFromTheAgentsTab() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        let app = launch()
        openTab(app, "Agents")
        tapNotification(for: "agent-1")
        XCTAssertTrue(app.navigationBars["agent-1"].waitForExistence(timeout: 5), "agent-1 thread title")
        assertThreadShown(app, "from-agents")
        XCTAssertTrue(app.tabBars.buttons["Chats"].isSelected)
        back(app)
        assertAtInbox(app, "back-after-agents-tap")
    }

    func testNotificationTapFromAnOpenAgentDetail() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        let app = launch()
        openTab(app, "Agents")
        app.cells["agent.agent-0"].tap()
        XCTAssertTrue(app.cells["agent.chat"].waitForExistence(timeout: 5))
        tapNotification(for: "agent-1")
        XCTAssertTrue(app.navigationBars["agent-1"].waitForExistence(timeout: 5), "agent-1 thread title")
        assertThreadShown(app, "from-detail")
        back(app)
        assertAtInbox(app, "back-after-detail-tap")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
