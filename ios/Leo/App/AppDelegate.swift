import AppIntents
import ComposableArchitecture
import LeoFeatures
import LeoKit
import UIKit
import UserNotifications

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    @Dependency(\.navBreadcrumbs) private var breadcrumbs

    /// The one app store, shared with the scene.
    @MainActor static let store: StoreOf<AppFeature> = {
        LeoLog.subsystem = "studio.blackpaw.leo.ios"
        let deviceName = UIDevice.current.name
        prepareDependencies { $0.deviceName = deviceName }
        #if DEBUG
        NavFixture.syncSticky()
        if MachinesFixture.isRequested { prepareDependencies { MachinesFixture.prepare(&$0) } }
        if NavFixture.isRequested { prepareDependencies { NavFixture.prepare(&$0) } }
        if AppearanceFixture.isRequested { prepareDependencies { AppearanceFixture.prepare(&$0) } }
        if SettingsFixture.isRequested { prepareDependencies { SettingsFixture.prepare(&$0) } }
        if MoveFixture.isRequested { prepareDependencies { MoveFixture.prepare(&$0) } }
        if SectionsFixture.isRequested { prepareDependencies { SectionsFixture.prepare(&$0) } }
        if ProgressFixture.isRequested { prepareDependencies { ProgressFixture.prepare(&$0) } }
        if BrowserFixture.isRequested { prepareDependencies { BrowserFixture.prepare(&$0) } }
        if BriefFixture.isRequested { prepareDependencies { BriefFixture.prepare(&$0) } }
        if ControlFixture.isRequested { prepareDependencies { ControlFixture.prepare(&$0) } }
        let isBrowserFixture = BrowserFixture.isRequested
        #else
        let isBrowserFixture = false
        #endif
        // B-305: agents' browsers on this iPhone, over every paired daemon.
        if !isBrowserFixture {
            prepareDependencies { $0.clientTools = .live(runtime: AgentBrowserApp.runtime(), holdingBackground: AgentBrowserApp.holdingBackground) }
        }
        return Store(initialState: AppFeature.State()) { AppFeature() }
    }()

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        if ProcessInfo.processInfo.arguments.contains("-resetForUITests") { Self.resetForUITests() }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-exportPushKey") { Self.exportPushKey() }
        // XCUITest waits for the app to be free of animations before each step
        // (up to 60 s a time); a live daemon keeps list updates animating.
        if ProcessInfo.processInfo.arguments.contains("-noAnimationsForUITests") { UIView.setAnimationsEnabled(false) }
        #endif
        // Before returning, so a tap that launched the app is delivered.
        UNUserNotificationCenter.current().delegate = self
        Self.registerChatCategories()
        // "Tell an agent" (Siri, Action button, Shortcuts) can launch the app
        // in the background: register before it asks for the client.
        AppDependencyManager.shared.add(dependency: AgentMessagingClient.liveValue)
        LaunchPolicy.send(.task, to: Self.store)
        #if DEBUG
        if NavFixture.isRequested { NavFixture.observeChatNotificationTaps(Self.store); NavFixture.tapChatOnLaunch(Self.store); NavFixture.requestNotificationAuthIfAsked() }
        if MachinesFixture.isRequested { MachinesFixture.openMachines(Self.store) }
        if SettingsFixture.isRequested { SettingsFixture.openMachines(Self.store) }
        // These fixtures are about the Agents list, not the Chats tab the app launches on.
        if AppearanceFixture.isRequested || MoveFixture.isRequested || SectionsFixture.isRequested { Self.store.send(.tabSelected(.agents)) }
        if AppearanceFixture.isRequested { AppearanceFixture.open(Self.store) }
        if SectionsFixture.movesOnLaunch { SectionsFixture.moveAfterLaunch(Self.store) }
        if SectionsFixture.restylesOnLaunch { SectionsFixture.restyleAfterLaunch(Self.store) }
        if ProgressFixture.isRequested { ProgressFixture.open(Self.store) }
        if BrowserFixture.isRequested { BrowserFixture.open(Self.store) }
        if BriefFixture.isRequested { BriefFixture.open(Self.store) }
        if ControlFixture.isRequested { ControlFixture.open(Self.store) }
        // `-startTab agents`: launches on that tab, for screenshots.
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "-startTab"), arguments.indices.contains(flag + 1),
           let tab = AppTab.allCases.first(where: { "\($0)" == arguments[flag + 1] }) {
            Self.store.send(.tabSelected(tab))
        }
        // `-chatsFilter needsYou|done|all|working`: picks that Chats chip, for screenshots.
        if let flag = arguments.firstIndex(of: "-chatsFilter"), arguments.indices.contains(flag + 1) {
            let filters: [String: ChatFilter] = ["all": .all, "needsYou": .needsYou, "working": .working, "done": .done]
            if let filter = filters[arguments[flag + 1]] { Self.store.send(.chats(.filterPicked(filter))) }
        }
        #endif
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    /// The reply and permission categories. `ask` categories are per choice
    /// set; the notification extension adds those as pushes arrive.
    private static func registerChatCategories() {
        UNUserNotificationCenter.current().getNotificationCategories { existing in
            let fixed = LeoChatNotificationActions.staticCategories.map(\.notificationCategory)
            let asks = existing.filter { $0.identifier.hasPrefix(LeoChatNotificationActions.askCategoryPrefix) }
            UNUserNotificationCenter.current().setNotificationCategories(Set(fixed).union(asks))
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Self.store.send(.push(.tokenReceived(deviceToken)))
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        Self.store.send(.push(.remoteNotificationsFailed(error.localizedDescription)))
    }

    /// UI tests start from no paired daemons.
    private static func resetForUITests() {
        @Dependency(\.pairedDaemons) var pairedDaemons
        @Dependency(\.secrets) var secrets
        for daemon in (try? pairedDaemons.load()) ?? [] { try? secrets.delete(daemon.id) }
        try? pairedDaemons.save([])
    }

    #if DEBUG
    /// Debug builds only: writes the push key (base64) to
    /// `Library/Caches/leo-push-key.txt` in the app's data container, so a
    /// simulator test can seal a real push for `xcrun simctl push`.
    private static func exportPushKey() {
        @Dependency(\.pushClient) var pushClient
        guard let key = try? pushClient.key(), let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        try? Data(key.base64.utf8).write(to: caches.appending(path: "leo-push-key.txt"), options: .completeFileProtection)
    }
    #endif
}

extension AppDelegate: @preconcurrency UNUserNotificationCenterDelegate {
    private static var applicationStateName: String {
        switch UIApplication.shared.applicationState {
        case .active: "active"
        case .inactive: "inactive"
        case .background: "background"
        @unknown default: "unknown"
        }
    }

    /// In the foreground the banner still shows (the agent may be on
    /// another daemon than the one on screen), except a chat push for the
    /// thread that is on screen: the message is already there.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        breadcrumbs.record(.push(stage: .willPresent, applicationState: Self.applicationStateName, userInfo: userInfo))
        if LeoPushNotification.isChat(userInfo: userInfo), let target = LeoPushNotification.target(userInfo: userInfo),
           Self.store.state.isChatOnScreen(AgentRef(daemonID: target.daemonID, name: target.agent)) {
            completionHandler([])
            return
        }
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        breadcrumbs.record(.push(stage: .didReceive, applicationState: Self.applicationStateName, userInfo: userInfo))
        if let action = LeoChatNotificationActions.response(
            actionIdentifier: response.actionIdentifier, userText: (response as? UNTextInputNotificationResponse)?.userText, userInfo: userInfo
        ) {
            // Background actions: hold the completion until the daemon has it.
            nonisolated(unsafe) let completion = completionHandler
            Task { @MainActor in
                await Self.store.send(.chatNotificationAction(action)).finish()
                completion()
            }
            return
        }
        defer { completionHandler() }
        // A tap, or a Reply on a prompt (refused above): open the thread.
        guard LeoChatNotificationActions.opensThread(actionIdentifier: response.actionIdentifier, userInfo: userInfo),
              let target = LeoPushNotification.target(userInfo: userInfo) else { return }
        let ref = AgentRef(daemonID: target.daemonID, name: target.agent)
        if LeoPushNotification.isChat(userInfo: userInfo) {
            Self.store.send(.chatNotificationOpened(ref))
            return
        }
        Self.store.send(.notificationOpened(ref))
    }
}
