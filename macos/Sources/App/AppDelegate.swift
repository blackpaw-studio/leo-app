import AppKit
import SwiftUI
import UserNotifications
import OSLog
import Sparkle
import GhosttyKit

class AppDelegate: NSObject,
                    ObservableObject,
                    NSApplicationDelegate,
                    UNUserNotificationCenterDelegate,
                    GhosttyAppDelegate {
    // The application logger. We should probably move this at some point to a dedicated
    // class/struct but for now it lives here! 🤷‍♂️
    static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier!,
        category: String(describing: AppDelegate.self)
    )

    /// Various menu items so that we can programmatically sync the keyboard shortcut with the Ghostty config
    @IBOutlet private var menuAbout: NSMenuItem?
    @IBOutlet private var menuServices: NSMenu?
    @IBOutlet private var menuCheckForUpdates: NSMenuItem?
    @IBOutlet private var menuOpenConfig: NSMenuItem?
    @IBOutlet private var menuLeoSettings: NSMenuItem?
    @IBOutlet private var menuLeoProjectSearch: NSMenuItem?
    @IBOutlet private var menuReloadConfig: NSMenuItem?
    @IBOutlet private var menuSecureInput: NSMenuItem?
    @IBOutlet private var menuQuit: NSMenuItem?

    @IBOutlet private var menuNewWindow: NSMenuItem?
    @IBOutlet private var menuNewTab: NSMenuItem?
    @IBOutlet private var menuSplitRight: NSMenuItem?
    @IBOutlet private var menuSplitLeft: NSMenuItem?
    @IBOutlet private var menuSplitDown: NSMenuItem?
    @IBOutlet private var menuSplitUp: NSMenuItem?
    @IBOutlet private var menuClose: NSMenuItem?
    @IBOutlet private var menuCloseTab: NSMenuItem?
    @IBOutlet private var menuCloseWindow: NSMenuItem?
    @IBOutlet private var menuCloseAllWindows: NSMenuItem?

    @IBOutlet private var menuUndo: NSMenuItem?
    @IBOutlet private var menuRedo: NSMenuItem?
    @IBOutlet private var menuCopy: NSMenuItem?
    @IBOutlet private var menuPaste: NSMenuItem?
    @IBOutlet private var menuPasteSelection: NSMenuItem?
    @IBOutlet private var menuSelectAll: NSMenuItem?
    @IBOutlet private var menuFindParent: NSMenuItem?
    @IBOutlet private var menuFind: NSMenuItem?
    @IBOutlet private var menuSelectionForFind: NSMenuItem?
    @IBOutlet private var menuScrollToSelection: NSMenuItem?
    @IBOutlet private var menuFindNext: NSMenuItem?
    @IBOutlet private var menuFindPrevious: NSMenuItem?
    @IBOutlet private var menuHideFindBar: NSMenuItem?

    @IBOutlet private var menuToggleVisibility: NSMenuItem?
    @IBOutlet private var menuToggleFullScreen: NSMenuItem?
    @IBOutlet private var menuBringAllToFront: NSMenuItem?
    @IBOutlet private var menuZoomSplit: NSMenuItem?
    @IBOutlet private var menuPreviousSplit: NSMenuItem?
    @IBOutlet private var menuNextSplit: NSMenuItem?
    @IBOutlet private var menuSelectSplitAbove: NSMenuItem?
    @IBOutlet private var menuSelectSplitBelow: NSMenuItem?
    @IBOutlet private var menuSelectSplitLeft: NSMenuItem?
    @IBOutlet private var menuSelectSplitRight: NSMenuItem?
    @IBOutlet private var menuSelectNextRow: NSMenuItem?
    @IBOutlet private var menuSelectPreviousRow: NSMenuItem?
    @IBOutlet private var menuSelectRow: NSMenuItem?
    @IBOutlet private var menuLeoBack: NSMenuItem?
    @IBOutlet private var menuLeoForward: NSMenuItem?
    @IBOutlet private var menuReturnToDefaultSize: NSMenuItem?
    @IBOutlet private var menuFloatOnTop: NSMenuItem?
    @IBOutlet private var menuUseAsDefault: NSMenuItem?
    @IBOutlet private var menuSetAsDefaultTerminal: NSMenuItem?

    @IBOutlet private var menuIncreaseFontSize: NSMenuItem?
    @IBOutlet private var menuDecreaseFontSize: NSMenuItem?
    @IBOutlet private var menuResetFontSize: NSMenuItem?
    @IBOutlet private var menuChangeTitle: NSMenuItem?
    @IBOutlet private var menuChangeTabTitle: NSMenuItem?
    @IBOutlet private var menuReadonly: NSMenuItem?
    @IBOutlet private var menuQuickTerminal: NSMenuItem?
    @IBOutlet private var menuTerminalInspector: NSMenuItem?
    @IBOutlet private var menuCommandPalette: NSMenuItem?

    @IBOutlet private var menuEqualizeSplits: NSMenuItem?
    @IBOutlet private var menuMoveSplitDividerUp: NSMenuItem?
    @IBOutlet private var menuMoveSplitDividerDown: NSMenuItem?
    @IBOutlet private var menuMoveSplitDividerLeft: NSMenuItem?
    @IBOutlet private var menuMoveSplitDividerRight: NSMenuItem?

    /// The dock menu
    private var dockMenu: NSMenu = NSMenu()

    // MARK: Leo
    /// Opens the first window once per launch, active or not (B-085); also
    /// holds reopen off until launch has been handled.
    @MainActor private lazy var initialWindowOpener = LeoInitialWindowOpener(
        windowCount: { TerminalController.all.count },
        initialWindow: { [unowned self] in
            LeoServerMode.opensInitialWindow(config: self.derivedConfig.initialWindow, serverOnly: self.leoServerMode.isServerOnly)
        },
        openWindow: { [unowned self] in
            self.undoManager.disableUndoRegistration()
            self.leoOpenLaunchWindow()
            self.undoManager.enableUndoRegistration()
        },
        openOnReopen: { [unowned self] in self.leoOpenStartScreenWindow() }
    )

    /// The launch's own window (B-085): the start screen alone, with no
    /// agent palette. A window shown in the foreground takes key status
    /// from the palette, which then closes; opened in the background (the
    /// launch no longer waits for activation), nothing did, and the
    /// palette stayed up over it.
    @discardableResult
    @MainActor func leoOpenLaunchWindow() -> TerminalController {
        let controller = leoOpenStartScreenWindow()
        leoLaunchPlaceholder.launchDidOpen(controller)
        return controller
    }

    /// A new window showing the start screen alone, with no agent palette
    /// (B-095, B-145): the launch window, Dock reopen, and every New Window
    /// -- File ▸ New Window from any window, ⌘N (`new_window`) and the Dock
    /// menu's. The palette those presented closed again the moment the
    /// window showed and took key status from it.
    @discardableResult
    @MainActor func leoOpenStartScreenWindow() -> TerminalController {
        TerminalController.leoNewPlaceholderWindow(ghostty)
    }

    /// The launch's own window, until it gives way to a requested one or
    /// the user touches Leo (B-085). An XCTest host keeps its own.
    @MainActor private(set) lazy var leoLaunchPlaceholder = LeoLaunchPlaceholder(
        adoptsLaunchWindows: !LeoSingleInstance.isRunningAsTestHost()
    )

    /// This is set in applicationDidFinishLaunching with the system uptime so we can determine the
    /// seconds since the process was launched.
    private var applicationLaunchTime: TimeInterval = 0

    /// AppKit treats positional command-line arguments as documents to open. This
    /// filter consumes the corresponding open-file events for arguments following
    /// `-e`. It is initialized lazily because most launches never open a file.
    private lazy var commandLineOpenFileFilter = CommandLineOpenFileFilter(
        arguments: CommandLine.arguments,
        workingDirectory: FileManager.default.currentDirectoryPath,
        fileExists: { FileManager.default.fileExists(atPath: $0) }
    )

    /// This is the current configuration from the Ghostty configuration that we need.
    private var derivedConfig: DerivedConfig = DerivedConfig()

    /// The ghostty global state. Only one per process.
    let ghostty: Ghostty.App

    // MARK: Leo
    let leoRuntime: LeoRuntime
    /// Retry on a failed "Tell an agent" notification.
    @MainActor private(set) lazy var leoSendFailedRetry = LeoSendFailedRetry(
        sender: leoRuntime.makeAgentMessageSender(), post: LeoSendFailedRetry.postToNotificationCenter)
    /// "Run as server only" (A10): Dock-less, windowless, set before the
    /// config reload below can restore the Dock icon.
    @MainActor private(set) lazy var leoServerMode = LeoServerMode(
        defaults: .ghostty,
        macosHidden: { [unowned self] in self.ghostty.config.macosHidden },
        windowCount: { TerminalController.all.count },
        applyPolicy: { NSApp.setActivationPolicy($0) },
        openWindow: { [unowned self] in self.leoOpenStartScreenWindow() },
        activate: { NSApp.activate(ignoringOtherApps: true) }
    )
    /// The menu bar extra (A11).
    @MainActor private lazy var leoMenuBar = LeoMenuBarCoordinator(
        model: leoRuntime.model,
        serverMode: leoServerMode,
        restarter: LeoDaemonRestarter(
            cli: LeoCLI(executableOverride: UserDefaults.ghostty.string(forKey: "leo.executablePath"), runner: LeoProcessRunner()),
            bundledExecutable: LeoMenuBarCoordinator.bundledExecutable()
        ),
        defaults: .ghostty,
        windowID: { [unowned self] in
            // An agent picked from the menu opens in a window, making one if none is open.
            let controller = TerminalController.preferredParent ?? self.leoOpenStartScreenWindow()
            NSApp.activate(ignoringOtherApps: true)
            return controller.leoSession?.id
        },
        openLeo: { [unowned self] in
            NSApp.activate(ignoringOtherApps: true)
            if let controller = TerminalController.preferredParent {
                controller.window?.makeKeyAndOrderFront(nil)
            } else {
                self.leoOpenStartScreenWindow()
            }
        },
        managed: { [unowned self] in
            let summary = self.leoManaged?.summary
            return (summary?.isManaged ?? false, summary?.isOutsideDaemon ?? false, summary?.version)
        },
        releaseToCLI: { [unowned self] in
            Task { @MainActor in await self.leoManaged?.releaseToCLI() }
        },
        daemonChanged: { [unowned self] in self.leoRuntime.localDaemonChanged() },
        restartFoundNoJob: { [unowned self] in
            Task { @MainActor in await self.leoManaged?.restartFoundNoJob() }
        },
        stopOutsideDaemon: { [unowned self] in
            Task { @MainActor in await self.leoManaged?.perform(.stopOutsideDaemon) }
        }
    )
    /// The app-managed daemon (B5); nil when the bundle names no daemon label.
    @MainActor private lazy var leoManaged: LeoManagedStartup? = makeLeoManaged()
    /// First-run Claude setup (A13), and Agents ▸ Set Up Claude…
    @MainActor private lazy var leoClaudeOnboarding = LeoClaudeOnboardingController(
        locator: LeoClaudeLocator(
            home: NSHomeDirectory(),
            isExecutable: { FileManager.default.isExecutableFile(atPath: $0) },
            // A GUI app's own PATH is short; ask the login shell.
            loginPath: { await LeoLoginPathProbe.live(runner: LeoProcessRunner()).loginPath() }
        ),
        // leo ≥ 0.56.2 reports it on /health; an older daemon leaves it to the locator.
        health: {
            let socket = LeoLocalDaemon.socketOverride()
                ?? LeoInstallPaths.live().stateDirectory.appendingPathComponent("leo.sock").path
            return await LeoDaemonProbe(socketPath: socket, transport: LeoUnixSocketTransport()).claudeHealth()
        },
        store: LeoClaudeOnboardingStore(defaults: .ghostty),
        defersToSetup: { [unowned self] in await self.leoSetup.ownsFirstRun() },
        openWindow: { [unowned self] command in
            let controller = TerminalController.preferredParent ?? self.leoOpenStartScreenWindow()
            return LeoCommandLauncher.openWindow(in: controller, command: command)
        }
    )
    /// First-run setup (Help ▸ Set Up Leo…): harness status, templates, delegation and the first agent.
    @MainActor private lazy var leoSetup = LeoSetupController(
        services: .init(
            localDaemon: { [unowned self] in self.leoRuntime.clients.daemon(for: .local) },
            // Probes need the login-shell PATH: a Finder launch's own is too short to find any CLI.
            detector: LeoHarnessDetector(
                runner: LeoProcessRunner(), resolve: LeoHarnessDetector.liveResolver(directories: LeoHarnessDetector.overrideDirectories()),
                loginPath: { await LeoLoginPathProbe.live(runner: LeoProcessRunner()).loginPath() }),
            makeSurface: { [unowned self] request in LeoSetupSignInRequest.makeSurface(app: self.ghostty.app, request: request) },
            openAgent: { [unowned self] agent in self.leoRuntime.openSpawnedAgent(agent) },
            leoHome: "~/.leo"),
        store: LeoSetupStore(defaults: .ghostty), tips: .shared)
    /// What's New: introduces features once, on the first launch after the update that ships them.
    @MainActor private lazy var leoWhatsNew = LeoWhatsNewController(
        store: LeoWhatsNewStore(defaults: .ghostty),
        current: LeoWhatsNewVersion.current(info: Bundle.main.infoDictionary, environment: ProcessInfo.processInfo.environment),
        cards: LeoWhatsNewRegistry.cards(
            attention: leoRuntime.attentionNotifications, presence: { [unowned self] in self.leoRuntime.presence.status }),
        presenter: LeoWhatsNewSheetPresenter(),
        openSystemSettings: { [unowned self] in self.leoRuntime.notificationsSettings.openSystemSettings() })
    /// Agents ▸ Install ‘leo’ Command… (A14): links `~/.local/bin/leo` at the app's stable helper link.
    @MainActor private lazy var leoCommandInstaller = LeoCommandInstallerController(
        installer: LeoCommandInstaller(paths: .live(), fileSystem: LeoDiskFileSystem())
    )
    /// The /Applications check (A9); a test host is a Debug build, so exempt.
    @MainActor private lazy var leoAppLocation = LeoAppLocationController(instanceClaim: leoInstanceClaim)
    /// Set once badge authorization has allowed the upstream bell badge.
    private var bellDockBadgeAuthorized = false

    /// Creates an empty placeholder window (via the Leo-owned factory, which
    /// mirrors the upstream `newWindow(_:withBaseConfig:withParent:)`'s
    /// fullscreen/opacity/cascade handling for an empty tree -- see its
    /// doc) and routes a `.placeholder` request to the agent picker for it.
    /// Used by the "no existing window to attach a tab/split into" path that
    /// still asks for an agent: Choose Agent… with no window (launch,
    /// reopen, every New Window and `new_window` open the bare start
    /// screen instead: `leoOpenStartScreenWindow`). `baseConfig` is
    /// the inherited `SurfaceConfiguration` (if any) from whatever
    /// triggered this -- see `LeoRuntime.routeNewSurface`.
    @MainActor private func leoRouteNewWindow(baseConfig: Ghostty.SurfaceConfiguration? = nil) {
        let controller = TerminalController.leoNewPlaceholderWindow(ghostty)
        guard let leoSession = controller.leoSession else { return }
        Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo").log("leoRouteNewWindow origin=\(leoSession.id.rawValue.uuidString, privacy: .public)")
        leoRuntime.routeNewSurface(.placeholder, origin: leoSession.id, inheritedConfig: baseConfig)
    }

    /// Routes a `.content` request for `window` (B-055: no tabs; the
    /// palette's choice shows in the window's content area) if it's a
    /// Leo-managed terminal window, falling back to `leoRouteNewWindow()`
    /// (placeholder) if not -- e.g. Choose Agent… with no existing window.
    @MainActor private func leoRouteChooseAgent(from window: NSWindow?, baseConfig: Ghostty.SurfaceConfiguration? = nil) {
        guard let window, let controller = window.windowController as? TerminalController,
              let leoSession = controller.leoSession else {
            leoRouteNewWindow(baseConfig: baseConfig)
            return
        }
        leoRuntime.routeNewSurface(.content, origin: leoSession.id, inheritedConfig: baseConfig)
    }

    /// B-057: ⌘T (Ghostty's `new_tab`) and File ▸ New Terminal make a
    /// terminal row in `window`, shown there; with no Leo window, in a new
    /// one (its start screen filled with the shell).
    @MainActor private func leoNewTerminal(from window: NSWindow?, baseConfig: Ghostty.SurfaceConfiguration? = nil) {
        let controller = (window?.windowController as? TerminalController).flatMap { $0.leoSession == nil ? nil : $0 }
            ?? TerminalController.leoNewPlaceholderWindow(ghostty)
        guard let leoSession = controller.leoSession else { return }
        leoRuntime.newTerminal(origin: leoSession.id, inheritedConfig: baseConfig)
    }

    /// The global undo manager for app-level state such as window restoration.
    lazy var undoManager = ExpiringUndoManager()

    /// The current state of the quick terminal.
    private var quickTerminalControllerState: QuickTerminalState = .uninitialized

    /// Whether the quick terminal has already been initialized.
    var quickControllerInitialized: Bool {
        if case .initialized = quickTerminalControllerState {
            return true
        }
        return false
    }

    /// Our quick terminal. This starts out uninitialized and only initializes if used.
    var quickController: QuickTerminalController {
        switch quickTerminalControllerState {
        case .initialized(let controller):
            return controller

        case .pendingRestore(let state):
            let controller = QuickTerminalController(
                ghostty,
                position: derivedConfig.quickTerminalPosition,
                baseConfig: state.baseConfig,
                restorationState: state
            )
            quickTerminalControllerState = .initialized(controller)
            return controller

        case .uninitialized:
            let controller = QuickTerminalController(
                ghostty,
                position: derivedConfig.quickTerminalPosition,
                restorationState: nil
            )
            quickTerminalControllerState = .initialized(controller)
            return controller
        }
    }

    /// Manages updates
    let updateController = UpdateController()
    var updateViewModel: UpdateViewModel {
        updateController.viewModel
    }

    /// The elapsed time since the process was started
    var timeSinceLaunch: TimeInterval {
        return ProcessInfo.processInfo.systemUptime - applicationLaunchTime
    }

    /// Tracks the windows that we hid for toggleVisibility.
    private(set) var hiddenState: ToggleVisibilityState?

    /// The observer for the app appearance.
    private var appearanceObserver: NSKeyValueObservation?

    /// Signals
    private var signals: [DispatchSourceSignal] = []

    private let appIconUpdater = AppIconUpdater()

    @MainActor private lazy var menuShortcutManager = Ghostty.MenuShortcutManager()

    override init() {
        // MARK: Leo
        let runtime = MainActor.assumeIsolated {
            LeoRuntime(defaults: .ghostty, pluginLinks: LeoPluginInstallLinkRouter.live(for:))
        }
        leoRuntime = runtime
        // Before anything else can run: an App Intent or its picker opened by
        // Spotlight on a cold launch reads this dependency straight away. The
        // sender is lazy (it reads machines per call), so it needs no startup.
        MainActor.assumeIsolated { runtime.registerAgentMessaging() }
#if DEBUG
        ghostty = Ghostty.App(configPath: ProcessInfo.processInfo.environment["GHOSTTY_CONFIG_PATH"])
#else
        ghostty = Ghostty.App()
#endif
        super.init()

        ghostty.delegate = self
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
            let url = URL(string: text)
        else { return }
        MainActor.assumeIsolated { leoRuntime.pluginLinks?.receive(url) }
    }

    // MARK: - NSApplicationDelegate

    func applicationWillFinishLaunching(_ notification: Notification) {
        // MARK: Leo -- no tab bar, before any window or menu exists (D-098).
        LeoWindowTabbing.disableAutomaticTabbing()
        // MARK: Leo -- leo://plugin/install links. An Apple Event handler, not
        // application(_:open:), which would stop AppKit calling openFile:. Installed
        // this early so it also catches the link that launched the app.
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleGetURL(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        #if DEBUG
        if
            let suite = UserDefaults.ghosttySuite,
            let clear = ProcessInfo.processInfo.environment["GHOSTTY_CLEAR_USER_DEFAULTS"],
            (clear as NSString).boolValue {
            UserDefaults.ghostty.removePersistentDomain(forName: suite)
        }
        #endif
        UserDefaults.ghostty.register(defaults: [
            // Disable the automatic full screen menu item because we handle
            // it manually.
            "NSFullScreenMenuItemEverywhere": false,

            // On macOS 26 RC1, the autofill heuristic controller causes unusable levels
            // of slowdowns and CPU usage in the terminal window under certain [unknown]
            // conditions. We don't know exactly why/how. This disables the full heuristic
            // controller.
            //
            // Practically, this means things like SMS autofill don't work, but that is
            // a desirable behavior to NOT have happen for a terminal, so this is a win.
            // Manual autofill via the `Edit => AutoFill` menu item still work as expected.
            "NSAutoFillHeuristicControllerEnabled": false,
        ])
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        LeoLaunchTiming.mark("didFinishLaunching")
        LeoLaunchTiming.markOnFirst(NSWindow.didBecomeKeyNotification, as: "firstWindowKey")
        #endif
        // MARK: Leo
        #if DEBUG
        LeoUpdateFixture.apply(to: updateViewModel)
        #endif
        leoRuntime.model.attentionCountChanged = { [weak self] _ in self?.writeDockBadge() }
        if let leoManaged {
            leoRuntime.managedStartup = {
                await leoManaged.run()
                Task { @MainActor in await leoManaged.runPostLaunchSteps() }
            }
        }
        leoRuntime.start()

        // System settings overrides
        UserDefaults.ghostty.register(defaults: [
            // Disable this so that repeated key events make it through to our terminal views.
            "ApplePressAndHoldEnabled": false,
        ])

        // Store our start time
        applicationLaunchTime = ProcessInfo.processInfo.systemUptime

        // Check if secure input was enabled when we last quit.
        if UserDefaults.ghostty.bool(forKey: "SecureInput") != SecureInput.shared.enabled {
            toggleSecureInput(self)
        }

        // Clear the auto-update answers pre-B-115 builds stored, then load the
        // initial config, then start our update checker. The order matters
        // and is pinned by UpdateLaunchSequenceTests (see UpdateLaunchSequence).
        UpdateLaunchSequence.run(
            resetDefaults: { UpdateDefaultsMigration.run(.standard) },
            applyConfig: { ghosttyConfigDidChange(config: ghostty.config) },
            startUpdater: {
                // An XCTest host never starts it: it must not reach the
                // network or show Sparkle's permission prompt mid-suite.
                guard !LeoSingleInstance.isRunningAsTestHost() else { return }
                updateController.startUpdater()
            })

        // Register our service provider. This must happen after everything is initialized.
        NSApp.servicesProvider = ServiceProvider()

        // This registers the Ghostty => Services menu to exist.
        NSApp.servicesMenu = menuServices

        // Setup a local event monitor for app-level keyboard shortcuts. See
        // localEventHandler for more info why.
        _ = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown],
            handler: localEventHandler)

        // Notifications
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidBecomeKey),
            name: NSWindow.didBecomeKeyNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(quickTerminalDidChangeVisibility),
            name: .quickTerminalDidChangeVisibility,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(ghosttyConfigDidChange(_:)),
            name: .ghosttyConfigDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardSelectionDidChange(_:)),
            name: NSTextInputContext.keyboardSelectionDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(ghosttyBellDidRing(_:)),
            name: .ghosttyBellDidRing,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(terminalWindowHasBell(_:)),
            name: .terminalWindowBellDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(ghosttyNewWindow(_:)),
            name: Ghostty.Notification.ghosttyNewWindow,
            object: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(ghosttyNewTab(_:)),
            name: Ghostty.Notification.ghosttyNewTab,
            object: nil)

        // Configure user notifications
        let actions = [
            UNNotificationAction(identifier: Ghostty.userNotificationActionShow, title: "Show")
        ]

        let center = UNUserNotificationCenter.current()

        center.setNotificationCategories(Set([
            UNNotificationCategory(
                identifier: Ghostty.userNotificationCategory,
                actions: actions,
                intentIdentifiers: [],
                options: [.customDismissAction]
            )
        ] + (LeoSendFailedRetry.category.map { [$0] } ?? [])))
        center.delegate = self

        // Observe our appearance so we can report the correct value to libghostty.
        self.appearanceObserver = NSApplication.shared.observe(
            \.effectiveAppearance,
             options: [.new, .initial]
        ) { _, change in
            guard let appearance = change.newValue else { return }
            guard let app = self.ghostty.app else { return }
            let scheme: ghostty_color_scheme_e
            if appearance.isDark {
                scheme = GHOSTTY_COLOR_SCHEME_DARK
            } else {
                scheme = GHOSTTY_COLOR_SCHEME_LIGHT
            }

            ghostty_app_set_color_scheme(app, scheme)
        }

        // Setup our menu
        setupMenuImages()
        // MARK: Leo -- tab menu items remapped or hidden (D-104).
        LeoWindowTabbing.remapMenu(newTab: menuNewTab, closeTab: menuCloseTab, changeTabTitle: menuChangeTabTitle)

        // Setup signal handlers
        setupSignals()

        switch Ghostty.launchSource {
        case .app:
            // Don't have to do anything.
            break

        case .zig_run, .cli:
            // Part of launch services (clicking an app, using `open`, etc.) activates
            // the application and brings it to the front. When using the CLI we don't
            // get this behavior, so we have to do it manually.

            // This never gets called until we click the dock icon. This forces it
            // activate immediately.
            applicationDidBecomeActive(.init(name: NSApplication.didBecomeActiveNotification))

            // We run in the background, this forces us to the front.
            DispatchQueue.main.async {
                NSApp.setActivationPolicy(.regular)
                NSApp.activate(ignoringOtherApps: true)
                NSApp.unhide(nil)
                NSApp.arrangeInFront(nil)
            }
        }

        // MARK: Leo
        // The first window no longer waits for activation (B-085). One hop,
        // so AppKit's launch open-file events have made their windows first;
        // a script, intent or Service window arriving later replaces it.
        initialWindowOpener.didFinishLaunching()
        leoAppLocation.start(model: leoRuntime.model)
        // A test host must not leave a status item in the real menu bar.
        if !LeoSingleInstance.isRunningAsTestHost() {
            leoMenuBar.syncVisibility()
            leoSetup.onInstallKind = { [unowned self] in self.leoWhatsNew.installDecided($0) }
            (NSApp as? LeoApplication)?.endSheetsForQuit = { [unowned self] in self.leoWhatsNew.endSheetForQuit() }
            leoSetup.start(model: leoRuntime.model)
            leoClaudeOnboarding.start(model: leoRuntime.model)
            addLeoHelpMenuItems()
            leoRuntime.actions.claudeNotFound = { [unowned self] in self.leoClaudeOnboarding.claudeNotFound() }
        }
    }

    @MainActor private func makeLeoManaged() -> LeoManagedStartup? {
        // A test host must never touch the real LaunchAgent or ~/.leo.
        guard !LeoSingleInstance.isRunningAsTestHost(), let dependencies = LeoManagedDependencies.live() else { return nil }
        let model = leoRuntime.model
        let feed = leoRuntime.managedFeed
        let startup = LeoManagedStartup(
            dependencies: dependencies,
            takeoverStore: LeoTakeoverStore(defaults: .ghostty),
            location: { [unowned self] in await self.leoAppLocation.resolvedLocation() },
            presenter: LeoManagedAlerts()
        )
        startup.onChange = { [weak startup] presentation in
            model.managedPresentationChanged(presentation)
            if let startup { feed.update(status: startup.status, presentation: presentation) }
        }
        startup.moveToApplicationsRequested = { model.moveToApplicationsRequested() }
        startup.startCLIDaemonRequested = { model.startDaemonRequested() }
        startup.daemonChanged = { [unowned self] in self.leoRuntime.localDaemonChanged() }
        model.managedBannerActionRequested = { action in Task { @MainActor in await startup.perform(action) } }
        model.daemonStartActionRequested = { action in Task { @MainActor in await startup.perform(action) } }
        feed.performBanner = { action in Task { @MainActor in await startup.perform(action) } }
        feed.performStart = { action in Task { @MainActor in await startup.perform(action) } }
        return startup
    }

    /// Agents ▸ Set Up Claude…: install Claude Code and sign in, in a new window.
    @IBAction func setUpClaude(_ sender: Any?) {
        leoClaudeOnboarding.setUp()
    }

    /// Help ▸ Set Up Leo…: runs first-run setup again; it only adds.
    @IBAction func showLeoSetup(_ sender: Any?) {
        leoSetup.presentManually()
    }

    /// Help ▸ What's New…: every introduced feature, newest first.
    @IBAction func showLeoWhatsNew(_ sender: Any?) {
        leoWhatsNew.showAll()
    }

    /// Help ▸ Reset Tips: the first-use tips show again.
    @IBAction func resetLeoTips(_ sender: Any?) {
        leoSetup.resetTips()
    }

    /// Adds What's New…, Set Up Leo… and Reset Tips under Leo Help, in code so the xib stays untouched.
    @MainActor private func addLeoHelpMenuItems() {
        guard let help = NSApp.helpMenu, !help.items.contains(where: { $0.action == #selector(showLeoSetup(_:)) }) else { return }
        let setUp = NSMenuItem(title: "Set Up Leo…", action: #selector(showLeoSetup(_:)), keyEquivalent: "")
        let whatsNew = NSMenuItem(title: "What's New…", action: #selector(showLeoWhatsNew(_:)), keyEquivalent: "")
        let resetTips = NSMenuItem(title: "Reset Tips", action: #selector(resetLeoTips(_:)), keyEquivalent: "")
        for item in [whatsNew, setUp, resetTips] { item.target = self }
        help.addItem(.separator())
        help.addItem(whatsNew)
        help.addItem(setUp)
        help.addItem(resetTips)
    }

    /// App menu ▸ Settings… (⌘,): the Leo Settings window (B-397). Handled
    /// here, not by a terminal window, so it works with none open.
    @IBAction func showLeoSettings(_ sender: Any?) {
        leoRuntime.presentSettings()
    }

    /// Agents ▸ Machines…: the Leo Settings window. Handled here, not by a
    /// terminal window, so it works with none open.
    @IBAction func showLeoMachinesSettings(_ sender: Any?) {
        leoRuntime.presentMachinesSettings()
    }

    /// Agents ▸ Install ‘leo’ Command…
    @IBAction func installLeoCommand(_ sender: Any?) {
        leoCommandInstaller.install()
    }

    func applicationDidHide(_ notification: Notification) {
        // Keep track of our hidden state to restore properly
        self.hiddenState = .init()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // If we're back manually then clear the hidden state because macOS handles it.
        self.hiddenState = nil

        // First launch stuff
        // MARK: Leo -- activation may come before the launch hop (B-085).
        initialWindowOpener.didBecomeActive()
        leoClaudeOnboarding.applicationDidBecomeActive()
        // Back from Login Items: pick up the user's approval (B5).
        if let leoManaged {
            Task { @MainActor in await leoManaged.applicationDidBecomeActive() }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // MARK: Leo -- server-only mode never quits when the windows go.
        return MainActor.assumeIsolated {
            LeoServerMode.quitsAfterLastWindowClosed(
                config: derivedConfig.shouldQuitAfterLastWindowClosed, serverOnly: leoServerMode.isServerOnly
            )
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // MARK: Leo
        // An approved quit is final: mark the instance lock now, not ~50 ms
        // later in `applicationWillTerminate`, so a copy launched meanwhile
        // waits for this one instead of yielding to it (B-092).
        // A pending move-to-Applications handoff survives only the first attempt (A9).
        leoAppLocation.handoff.terminationAttemptBegan()
        return leoInstanceClaim.markingExiting(ifApproved: ghosttyShouldTerminate(sender))
    }

    @MainActor private func ghosttyShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let windows = NSApplication.shared.windows
        if windows.isEmpty { return .terminateNow }

        // MARK: Leo
        // Unsaved editor edits are asked about before anything else -- even
        // an update that's installing. Logout waits for the answers; any
        // other quit is retried after them.
        let leoIsSystemQuit = LeoQuitReason.isSystemQuit(NSAppleEventManager.shared().currentAppleEvent)
        if let reply = leoRuntime.deferQuitForUnsavedEditors(
            isSystemQuit: leoIsSystemQuit, reply: leoInstanceClaim.markingExiting(before: { NSApp.reply(toApplicationShouldTerminate: $0) })
        ) { return reply }

        // If we've already accepted to install an update, then we don't need to
        // confirm quit. The user is already expecting the update to happen.
        if updateController.shouldTerminateWithoutWarning {
            return .terminateNow
        }

        // If the user is shutting down, restarting, or logging out, we don't confirm quit.
        why: if let event = NSAppleEventManager.shared().currentAppleEvent {
            // If all Ghostty windows are in the background (i.e. you Cmd-Q from the Cmd-Tab
            // view), then this is null. I don't know why (pun intended) but we have to
            // guard against it.
            guard let keyword = AEKeyword("why?") else { break why }

            if let why = event.attributeDescriptor(forKeyword: keyword) {
                switch why.typeCodeValue {
                case kAEShutDown, kAERestart, kAEReallyLogOut:
                    return .terminateNow

                default:
                    break
                }
            }
        }

        // If our app says we don't need to confirm, we can exit now.
        if !ghostty.needsConfirmQuit { return .terminateNow }

        return terminate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // MARK: Leo
        // Already marked where the quit was approved; this covers any
        // approval that didn't pass through there (B-092).
        leoInstanceClaim.markExiting()
        // The quit is certain: launch the copy moved into Applications, if any (A9).
        leoAppLocation.handoff.willTerminate()
        leoRuntime.shutdown()

        // We have no notifications we want to persist after death,
        // so remove them all now. In the future we may want to be
        // more selective and only remove surface-targeted notifications.
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    /// This is called when the application is already open and someone double-clicks the icon
    /// or clicks the dock icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // If we have visible windows then we allow macOS to do its default behavior
        // of focusing one of them.
        //
        // If we have any windows in our terminal manager we don't do anything.
        // This is possible with flag set to false if there a race where the
        // window is still initializing and is not visible but the user clicked
        // the dock icon.
        //
        // MARK: Leo -- and until launch has opened (or declined) its first
        // window, launch owns it (B-085). With no window, reopen opens the
        // start screen alone, as launch does (B-095).
        initialWindowOpener.reopen(hasVisibleWindows: flag)
    }

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        // `-e` makes existing path arguments part of the child command, but
        // AppKit also reports those paths as documents to open. Only consume
        // matching command arguments so unrelated Finder or Dock requests work.
        if commandLineOpenFileFilter.shouldIgnore(filename) {
            Self.logger.debug("ignoring command argument open-file event path=\(filename, privacy: .public)")
            return true
        }

        // Ghostty will validate as well but we can avoid creating an entirely new
        // surface by doing our own validation here. We can also show a useful error
        // this way.

        var isDirectory = ObjCBool(true)
        guard FileManager.default.fileExists(atPath: filename, isDirectory: &isDirectory) else { return false }

        // Set to true if confirmation is required before starting up the
        // new terminal.
        var requiresConfirm: Bool = false

        // Initialize the surface config which will be used to create the tab or window for the opened file.
        var config = Ghostty.SurfaceConfiguration()

        if isDirectory.boolValue {
            // When opening a directory, check the configuration to decide
            // whether to open in a new tab or new window.
            config.workingDirectory = filename
        } else {
            // Unconditionally require confirmation in the file execution case.
            // In the future I have ideas about making this more fine-grained if
            // we can not inherit of unsandboxed state. For now, we need to confirm
            // because there is a sandbox escape possible if a sandboxed application
            // somehow is tricked into `open`-ing a non-sandboxed application.
            requiresConfirm = true

            // When opening a file, we want to execute the file. To do this, we
            // don't override the command directly, because it won't load the
            // profile/rc files for the shell, which is super important on macOS
            // due to things like Homebrew. Instead, we set the command to
            // `<filename>; exit` which is what Terminal and iTerm2 do.
            config.initialInput = "\(Ghostty.Shell.quote(filename)); exit\n"

            // For commands executed directly, we want to ensure we wait after exit
            // because in most cases scripts don't block on exit and we don't want
            // the window to just flash closed once complete.
            config.waitAfterCommand = true

            // Set the parent directory to our working directory so that relative
            // paths in scripts work.
            config.workingDirectory = (filename as NSString).deletingLastPathComponent
        }

        if requiresConfirm {
            // Confirmation required. We use an app-wide NSAlert for now. In the future we
            // may want to show this as a sheet on the focused window (especially if we're
            // opening a tab). I'm not sure.
            let alert = NSAlert()
            alert.messageText = "Allow Leo to execute \"\(filename)\"?"
            alert.addButton(withTitle: "Allow")
            alert.addButton(withTitle: "Cancel")
            alert.alertStyle = .warning
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                break

            default:
                return false
            }
        }

        switch ghostty.config.macosDockDropBehavior {
        case .new_tab:
            _ = TerminalController.newTab(
                ghostty,
                from: TerminalController.preferredParent?.window,
                withBaseConfig: config
            )
        case .new_window: _ = TerminalController.newWindow(ghostty, withBaseConfig: config)
        }

        return true
    }

    /// Setup signal handlers
    private func setupSignals() {
        // Register a signal handler for config reloading. It appears that all
        // of this is required. I've commented each line because its a bit unclear.
        // Warning: signal handlers don't work when run via Xcode. They have to be
        // run on a real app bundle.

        // We need to ignore signals we register with makeSignalSource or they
        // don't seem to handle.
        signal(SIGUSR2, SIG_IGN)

        // Make the signal source and register our event handle. We keep a weak
        // ref to ourself so we don't create a retain cycle.
        let sigusr2 = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: .main)
        sigusr2.setEventHandler { [weak self] in
            guard let self else { return }
            Ghostty.logger.info("reloading configuration in response to SIGUSR2")
            self.ghostty.reloadConfig()
        }

        // The signal source starts unactivated, so we have to resume it once
        // we setup the event handler.
        sigusr2.resume()

        // We need to keep a strong reference to it so it isn't disabled.
        signals.append(sigusr2)
    }

    // MARK: Notifications and Events

    /// This handles events from the NSEvent.addLocalEventMonitor. We use this so we can get
    /// events without any terminal windows open.
    private func localEventHandler(_ event: NSEvent) -> NSEvent? {
        return switch event.type {
        case .keyDown:
            localEventKeyDown(event)

        default:
            event
        }
    }

    private func localEventKeyDown(_ event: NSEvent) -> NSEvent? {
        // If the tab overview is visible and escape is pressed, close it.
        // This can't POSSIBLY be right and is probably a FirstResponder problem
        // that we should handle elsewhere in our program. But this works and it
        // is guarded by the tab overview currently showing.
        if event.keyCode == 0x35, // Escape key
           let window = NSApp.keyWindow,
           let tabGroup = window.tabGroup,
           tabGroup.isOverviewVisible {
            window.toggleTabOverview(nil)
            return nil
        }

        // If we have a main window then we don't process any of the keys
        // because we let it capture and propagate.
        guard NSApp.mainWindow == nil else { return event }

        // If this event as-is would result in a key binding then we send it.
        if let app = ghostty.app, let config = ghostty.config.config {
            var ghosttyEvent = event.ghosttyKeyEvent(GHOSTTY_ACTION_PRESS)
            let match = (event.characters ?? "").withCString { ptr in
                ghosttyEvent.text = ptr
                if !ghostty_config_key_is_binding(config, ghosttyEvent) {
                    return false
                }

                return ghostty_app_key(app, ghosttyEvent)
            }

            // If the key was handled by Ghostty we stop the event chain. If
            // the key wasn't handled then we let it fall through and continue
            // processing. This is important because some bindings may have no
            // affect at this scope.
            if match {
                return nil
            }
        }

        // If this event would be handled by our menu then we do nothing.
        if let mainMenu = NSApp.mainMenu,
           mainMenu.performKeyEquivalent(with: event) {
            return nil
        }

        // If we reach this point then we try to process the key event
        // through the Ghostty key mechanism.

        // Ghostty must be loaded
        guard let ghostty = self.ghostty.app else { return event }

        // Build our event input and call ghostty
        if ghostty_app_key(ghostty, event.ghosttyKeyEvent(GHOSTTY_ACTION_PRESS)) {
            // The key was used so we want to stop it from going to our Mac app
            Ghostty.logger.debug("local key event handled event=\(event, privacy: .public)")
            return nil
        }

        return event
    }

    @objc private func windowDidBecomeKey(_ notification: Notification) {
        syncFloatOnTopMenu(notification.object as? NSWindow)
    }

    @objc private func quickTerminalDidChangeVisibility(_ notification: Notification) {
        guard let quickController = notification.object as? QuickTerminalController else { return }
        self.menuQuickTerminal?.state = if quickController.visible { .on } else { .off }
    }

    @objc private func ghosttyConfigDidChange(_ notification: Notification) {
        // We only care if the configuration is a global configuration, not a surface one.
        guard notification.object == nil else { return }

        // Get our managed configuration object out
        guard let config = notification.userInfo?[
            Notification.Name.GhosttyConfigChangeKey
        ] as? Ghostty.Config else { return }

        ghosttyConfigDidChange(config: config)
    }

    @MainActor @objc private func keyboardSelectionDidChange(_ notification: Notification) {
        syncMenuShortcuts(ghostty.config)
        TerminalController.all.forEach { $0.relabelTabs() }
    }

    @objc private func ghosttyBellDidRing(_ notification: Notification) {
        if ghostty.config.bellFeatures.contains(.system) {
            NSSound.beep()
        }

        if ghostty.config.bellFeatures.contains(.audio) {
            if let configPath = ghostty.config.bellAudioPath,
               let sound = NSSound(contentsOfFile: configPath.path, byReference: false) {
                sound.volume = ghostty.config.bellAudioVolume
                sound.play()
            }
        }

        if ghostty.config.bellFeatures.contains(.attention) {
            // Bounce the dock icon if we're not focused.
            NSApp.requestUserAttention(.informationalRequest)
        }
    }

    @objc private func terminalWindowHasBell(_ notification: Notification) {
        guard notification.object is BaseTerminalController else { return }
        syncDockBadge()
    }

    private func requestBadgeAuthorizationAndSet(_ center: UNUserNotificationCenter) {
        center.requestAuthorization(options: [.badge]) { granted, error in
            if let error = error {
                Self.logger.warning("Error requesting badge authorization: \(error, privacy: .public)")
                return
            }

            // Permission granted, set the badge
            if granted {
                DispatchQueue.main.async {
                    self.setDockBadge()
                }
            }
        }
    }

    private func syncDockBadge() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized:
                // If we're authorized and allow badges, then set the badge.
                if settings.badgeSetting == .enabled {
                    DispatchQueue.main.async {
                        self.setDockBadge()
                    }
                } else if settings.badgeSetting == .notSupported {
                    // If badge setting is not supported, we may be in a sandbox that doesn't allow it.
                    // We can still attempt to set the badge and hope for the best, but we should also
                    // request authorization just in case it is a permissions issue.
                    self.requestBadgeAuthorizationAndSet(center)
                }

            case .notDetermined:
                // Not determined yet, request authorization for badge
                self.requestBadgeAuthorizationAndSet(center)

            case .denied, .provisional, .ephemeral:
                // In these known non-authorized states, do not attempt to set the badge.
                break

            @unknown default:
                // Handle future unknown states by doing nothing.
                break
            }
        }
    }

    @MainActor @objc private func ghosttyNewWindow(_ notification: Notification) {
        // MARK: Leo -- the start screen alone, no palette (B-145); what it
        // inherited (a changed font size) waits for the first surface chosen.
        let controller = leoOpenStartScreenWindow()
        guard let leoSession = controller.leoSession else { return }
        let config = notification.userInfo?[Ghostty.Notification.NewSurfaceConfigKey] as? Ghostty.SurfaceConfiguration
        leoRuntime.holdStartScreenConfig(config, for: leoSession.id)
    }

    @MainActor @objc private func ghosttyNewTab(_ notification: Notification) {
        guard let surfaceView = notification.object as? Ghostty.SurfaceView else { return }
        guard let window = surfaceView.window else { return }

        // We only want to listen to new tabs if the focused parent is
        // a regular terminal controller.
        guard window.windowController is TerminalController else { return }

        // MARK: Leo -- a terminal row, not a tab (B-057).
        let configAny = notification.userInfo?[Ghostty.Notification.NewSurfaceConfigKey]
        leoNewTerminal(from: window, baseConfig: configAny as? Ghostty.SurfaceConfiguration)
    }

    private func setDockBadge() {
        // MARK: Leo
        // Only reached once badge authorization allows the bell badge.
        bellDockBadgeAuthorized = true
        writeDockBadge()
    }

    // MARK: Leo
    /// The one Dock badge writer: Leo's attention count, summed across
    /// every machine (inventory row 6), takes precedence over the bell count (see `LeoDockBadge`). The
    /// attention path writes directly -- `NSDockTile` needs no notification
    /// authorization, so an agent needing input never triggers a prompt.
    private func writeDockBadge() {
        let bellCount = NSApp.windows
            .compactMap { $0.windowController as? BaseTerminalController }
            .reduce(0) { $0 + ($1.bell ? 1 : 0) }
        let label = LeoDockBadge.label(
            attentionCount: MainActor.assumeIsolated { leoRuntime.model.attentionCount },
            bellCount: bellCount,
            bellBadgeEnabled: bellDockBadgeAuthorized && ghostty.config.bellFeatures.contains(.attention)
        )
        NSApp.dockTile.badgeLabel = label
        NSApp.dockTile.display()
    }

    private func ghosttyConfigDidChange(config: Ghostty.Config) {
        // Update the config we need to store
        self.derivedConfig = DerivedConfig(config)

        // Depending on the "window-save-state" setting we have to set the NSQuitAlwaysKeepsWindows
        // configuration. This is the only way to carefully control whether macOS invokes the
        // state restoration system.
        switch config.windowSaveState {
        case "never": UserDefaults.ghostty.setValue(false, forKey: "NSQuitAlwaysKeepsWindows")
        case "always": UserDefaults.ghostty.setValue(true, forKey: "NSQuitAlwaysKeepsWindows")
        case "default": fallthrough
        default: UserDefaults.ghostty.removeObject(forKey: "NSQuitAlwaysKeepsWindows")
        }

        // Sync our auto-update settings from the "auto-update" config (B-115).
        // Unset leaves Sparkle's own settings alone, so it asks the user once
        // ("check automatically?"). Debug builds never download automatically,
        // whatever the config or an earlier answer says.
        //
        // Note: when testing `auto-update = download` in a release build, you
        // may need to `Clean Build Folder` if a background install has begun.
        let updater = updateController.updater
        let settings = UpdatePolicy.settings(for: config.autoUpdate, installsAllowed: UpdatePolicy.installsAllowed)
        if let checks = settings.checks {
            updater.automaticallyChecksForUpdates = checks
        }
        if let downloads = settings.downloads {
            updater.automaticallyDownloadsUpdates = downloads
        }

        // Config could change keybindings, so update everything that depends on that
        DispatchQueue.main.async {
            self.syncMenuShortcuts(config)
        }
        TerminalController.all.forEach { $0.relabelTabs() }

        // Update our badge since config can change what we show.
        syncDockBadge()

        // Config could change window appearance. We wrap this in an async queue because when
        // this is called as part of application launch it can deadlock with an internal
        // AppKit mutex on the appearance.
        DispatchQueue.main.async { self.syncAppearance(config: config) }

        // Decide whether to hide/unhide app from dock and app switcher
        // MARK: Leo -- server-only mode keeps it hidden whatever the config says.
        NSApp.setActivationPolicy(MainActor.assumeIsolated {
            LeoServerMode.activationPolicy(macosHidden: config.macosHidden, serverOnly: leoServerMode.isServerOnly)
        })

        // If we have configuration errors, we need to show them.
        let c = ConfigurationErrorsController.sharedInstance
        c.errors = config.errors
        if c.errors.count > 0 {
            if c.window == nil || !c.window!.isVisible {
                c.showWindow(self)
            }
        }

        // We need to handle our global event tap depending on if there are global
        // events that we care about in Ghostty.
        if ghostty_app_has_global_keybinds(ghostty.app!) {
            if timeSinceLaunch > 5 {
                // If the process has been running for awhile we enable right away
                // because no windows are likely to pop up.
                GlobalEventTap.shared.enable()
            } else {
                // If the process just started, we wait a couple seconds to allow
                // the initial windows and so on to load so our permissions dialog
                // doesn't get buried.
                DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(2)) {
                    GlobalEventTap.shared.enable()
                }
            }
        } else {
            GlobalEventTap.shared.disable()
        }

        updateAppIcon(from: config)
    }

    /// Sync the appearance of our app with the theme specified in the config.
    private func syncAppearance(config: Ghostty.Config) {
        NSApplication.shared.appearance = .init(ghosttyConfig: config)
    }

    private func updateAppIcon(from config: Ghostty.Config) {
        Task.detached {
            // Leo: one icon; macos-icon* ignored
            await self.appIconUpdater.update(icon: nil)
        }
    }

    // MARK: - Restorable State

    /// We support NSSecureCoding for restorable state. Required as of macOS Sonoma (14) but a good idea anyways.
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    func application(_ app: NSApplication, willEncodeRestorableState coder: NSCoder) {
        guard ghostty.config.windowSaveState != "never" else { return }

        // Encode our quick terminal state if we have it.
        switch quickTerminalControllerState {
        case .initialized(let controller) where controller.restorable:
            let data = QuickTerminalRestorableState(from: controller)
            data.encode(with: coder)

        case .pendingRestore(let state):
            state.encode(with: coder)

        default:
            break
        }
    }

    func application(_ app: NSApplication, didDecodeRestorableState coder: NSCoder) {
        Self.logger.debug("application will restore window state")

        // Decode our quick terminal state.
        if ghostty.config.windowSaveState != "never",
            let state = QuickTerminalRestorableState(coder: coder) {
            quickTerminalControllerState = .pendingRestore(state)
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive: UNNotificationResponse,
        withCompletionHandler: () -> Void
    ) {
        // MARK: Leo
        let userInfo = didReceive.notification.request.content.userInfo
        let isLeoAttention = didReceive.actionIdentifier == UNNotificationDefaultActionIdentifier
            ? MainActor.assumeIsolated {
                leoRuntime.openAttentionNotification(userInfo: userInfo) || leoRuntime.openChatNotification(userInfo: userInfo)
            }
            : LeoAttentionNotification.agent(fromUserInfo: userInfo) != nil || LeoChatNotification.agent(fromUserInfo: userInfo) != nil
        let isLeoRetry = MainActor.assumeIsolated {
            leoSendFailedRetry.handle(actionIdentifier: didReceive.actionIdentifier, userInfo: userInfo)
        }
        if !isLeoAttention && !isLeoRetry { ghostty.handleUserNotification(response: didReceive) }
        withCompletionHandler()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent: UNNotification,
        withCompletionHandler: (UNNotificationPresentationOptions) -> Void
    ) {
        // MARK: Leo -- attention and chat banners are routed when they are
        // posted: a toast covers Leo in front, so a banner delivered to the
        // foreground app shows only when no Leo window is there for the toast.
        // Handoff and task-finish banners have no toast: they always show.
        let request = willPresent.request
        let shouldPresent: Bool
        switch LeoNotificationKind(identifier: request.identifier, userInfo: request.content.userInfo) {
        case .routed: shouldPresent = MainActor.assumeIsolated { leoRuntime.shouldPresentLeoBanner() }
        case .unrouted: shouldPresent = true
        case .other: shouldPresent = ghostty.shouldPresentNotification(notification: willPresent)
        }
        let options: UNNotificationPresentationOptions = shouldPresent ? [.banner, .sound] : []
        withCompletionHandler(options)
    }

    // MARK: - GhosttyAppDelegate

    func findSurface(forUUID uuid: UUID) -> Ghostty.SurfaceView? {
        for c in TerminalController.all {
            for view in c.surfaceTree where view.id == uuid {
                return view
            }
        }

        return nil
    }

    // MARK: - Global State

    func setSecureInput(_ mode: Ghostty.SetSecureInput) {
        let input = SecureInput.shared
        switch mode {
        case .on:
            input.global = true

        case .off:
            input.global = false

        case .toggle:
            input.global.toggle()
        }
        self.menuSecureInput?.state = if input.global { .on } else { .off }
        UserDefaults.ghostty.set(input.global, forKey: "SecureInput")
    }

    // MARK: - IB Actions

    @IBAction func openConfig(_ sender: Any?) {
        ghostty.openConfig()
    }

    @IBAction func reloadConfig(_ sender: Any?) {
        ghostty.reloadConfig()
    }

    @IBAction func checkForUpdates(_ sender: Any?) {
        updateController.checkForUpdates()
        // UpdateSimulator.happyPath.simulate(with: updateViewModel)
    }

    /// File ▸ New Window with no terminal window to ask, and the Dock menu's
    /// New Window (right-click the Dock icon): the start screen alone, as
    /// launch opens it (B-095, B-145). With a terminal window key the
    /// responder chain reaches `TerminalController.newWindow` first.
    @IBAction func newWindow(_ sender: Any?) {
        // MARK: Leo
        leoOpenStartScreenWindow()
    }

    @IBAction func newTab(_ sender: Any?) {
        // MARK: Leo -- New Terminal (B-057).
        leoNewTerminal(from: TerminalController.preferredParent?.window)
    }

    /// File ▸ Choose Agent… with no terminal window to ask, and the Dock
    /// menu's (B-057).
    @IBAction func chooseLeoAgent(_ sender: Any?) {
        leoRouteChooseAgent(from: TerminalController.preferredParent?.window)
    }

    @IBAction func closeAllWindows(_ sender: Any?) {
        TerminalController.closeAllWindows()
        AboutController.shared.hide()
    }

    @IBAction func showAbout(_ sender: Any?) {
        AboutController.shared.show()
    }

    @IBAction func showHelp(_ sender: Any) {
        guard let url = URL(string: "https://ghostty.org/docs") else { return }
        NSWorkspace.shared.open(url)
    }

    @IBAction func toggleSecureInput(_ sender: Any) {
        setSecureInput(.toggle)
    }

    @IBAction func toggleQuickTerminal(_ sender: Any) {
        quickController.toggle()
    }

    /// Toggles visibility of all Ghosty Terminal windows. When hidden, activates Ghostty as the frontmost application
    @IBAction func toggleVisibility(_ sender: Any) {
        // If we have focus, then we hide all windows.
        if NSApp.isActive {
            // Toggle visibility doesn't do anything if the focused window is native
            // fullscreen. This is only relevant if Ghostty is active.
            guard let keyWindow = NSApp.keyWindow,
                  !keyWindow.styleMask.contains(.fullScreen) else { return }

            NSApp.hide(nil)
            return
        }

        // If we're not active, we want to become active
        NSApp.activate(ignoringOtherApps: true)

        // Bring all windows to the front. Note: we don't use NSApp.unhide because
        // that will unhide ALL hidden windows. We want to only bring forward the
        // ones that we hid.
        hiddenState?.restore()
        hiddenState = nil
    }

    @IBAction func bringAllToFront(_ sender: Any) {
        if !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }

        NSApplication.shared.arrangeInFront(sender)
    }

    @IBAction func undo(_ sender: Any?) {
        undoManager.undo()
    }

    @IBAction func redo(_ sender: Any?) {
        undoManager.redo()
    }

    private struct DerivedConfig {
        let initialWindow: Bool
        let shouldQuitAfterLastWindowClosed: Bool
        let quickTerminalPosition: QuickTerminalPosition

        init() {
            self.initialWindow = true
            self.shouldQuitAfterLastWindowClosed = false
            self.quickTerminalPosition = .top
        }

        init(_ config: Ghostty.Config) {
            self.initialWindow = config.initialWindow
            self.shouldQuitAfterLastWindowClosed = config.shouldQuitAfterLastWindowClosed
            self.quickTerminalPosition = config.quickTerminalPosition
        }
    }

    struct ToggleVisibilityState {
        let hiddenWindows: [Weak<NSWindow>]
        let keyWindow: Weak<NSWindow>?

        fileprivate init() {
            // We need to know the key window so that we can bring focus back to the
            // right window if it was hidden.
            self.keyWindow = if let keyWindow = NSApp.keyWindow {
                .init(keyWindow)
            } else {
                nil
            }

            // We need to keep track of the windows that were visible because we only
            // want to bring back these windows if we remove the toggle.
            //
            // We also ignore fullscreen windows because they don't hide anyways.
            var visibleWindows = [Weak<NSWindow>]()
            NSApp.windows.filter {
                $0.isVisible &&
                !$0.styleMask.contains(.fullScreen)
            }.forEach { window in
                // We only keep track of selectedWindow if it's in a tabGroup,
                // so we can keep its selection state when restoring
                let windowToHide = window.tabGroup?.selectedWindow ?? window
                if !visibleWindows.contains(where: { $0.value === windowToHide }) {
                    visibleWindows.append(Weak(windowToHide))
                }
            }
            self.hiddenWindows = visibleWindows
        }

        func restore() {
            hiddenWindows.forEach { $0.value?.orderFrontRegardless() }
            keyWindow?.value?.makeKey()
        }
    }
}

// MARK: Menu

extension AppDelegate {
    /// This is called for the dock right-click menu.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        return dockMenu
    }

    private func reloadDockMenu() {
        let newWindow = NSMenuItem(title: "New Window", action: #selector(newWindow), keyEquivalent: "")
        // MARK: Leo -- a terminal row, not a tab, and the palette (B-057).
        let newTab = NSMenuItem(title: LeoWindowTabbing.newTerminalTitle, action: #selector(newTab), keyEquivalent: "")
        let chooseAgent = NSMenuItem(title: LeoWindowTabbing.chooseAgentTitle, action: #selector(chooseLeoAgent), keyEquivalent: "")

        dockMenu.removeAllItems()
        dockMenu.addItem(newWindow)
        dockMenu.addItem(newTab)
        dockMenu.addItem(chooseAgent)
    }

    /// Setup all the images for our menu items.
    private func setupMenuImages() {
        // Note: This COULD Be done all in the xib file, but I find it easier to
        // modify this stuff as code.
        self.menuAbout?.setImageIfDesired(systemSymbolName: "info.circle")
        self.menuCheckForUpdates?.setImageIfDesired(systemSymbolName: "square.and.arrow.down")
        LeoSettingsMenuIcons.apply(settings: self.menuLeoSettings, openConfig: self.menuOpenConfig)
        self.menuReloadConfig?.setImageIfDesired(systemSymbolName: "arrow.trianglehead.2.clockwise.rotate.90")
        self.menuSecureInput?.setImageIfDesired(systemSymbolName: "lock.display")
        self.menuNewWindow?.setImageIfDesired(systemSymbolName: "macwindow.badge.plus")
        self.menuNewTab?.setImageIfDesired(systemSymbolName: "macwindow")
        self.menuSplitRight?.setImageIfDesired(systemSymbolName: "rectangle.righthalf.inset.filled")
        self.menuSplitLeft?.setImageIfDesired(systemSymbolName: "rectangle.leadinghalf.inset.filled")
        self.menuSplitUp?.setImageIfDesired(systemSymbolName: "rectangle.tophalf.inset.filled")
        self.menuSplitDown?.setImageIfDesired(systemSymbolName: "rectangle.bottomhalf.inset.filled")
        self.menuClose?.setImageIfDesired(systemSymbolName: "xmark")
        self.menuPasteSelection?.setImageIfDesired(systemSymbolName: "doc.on.clipboard.fill")
        self.menuIncreaseFontSize?.setImageIfDesired(systemSymbolName: "textformat.size.larger")
        self.menuResetFontSize?.setImageIfDesired(systemSymbolName: "textformat.size")
        self.menuDecreaseFontSize?.setImageIfDesired(systemSymbolName: "textformat.size.smaller")
        self.menuCommandPalette?.setImageIfDesired(systemSymbolName: "filemenu.and.selection")
        self.menuQuickTerminal?.setImageIfDesired(systemSymbolName: "apple.terminal")
        self.menuChangeTabTitle?.setImageIfDesired(systemSymbolName: "pencil.line")
        self.menuTerminalInspector?.setImageIfDesired(systemSymbolName: "scope")
        self.menuReadonly?.setImageIfDesired(systemSymbolName: "eye.fill")
        self.menuSetAsDefaultTerminal?.setImageIfDesired(systemSymbolName: "star.fill")
        self.menuToggleFullScreen?.setImageIfDesired(systemSymbolName: "square.arrowtriangle.4.outward")
        self.menuToggleVisibility?.setImageIfDesired(systemSymbolName: "eye")
        self.menuZoomSplit?.setImageIfDesired(systemSymbolName: "arrow.up.left.and.arrow.down.right")
        self.menuPreviousSplit?.setImageIfDesired(systemSymbolName: "chevron.backward.2")
        self.menuNextSplit?.setImageIfDesired(systemSymbolName: "chevron.forward.2")
        self.menuEqualizeSplits?.setImageIfDesired(systemSymbolName: "inset.filled.topleft.topright.bottomleft.bottomright.rectangle")
        self.menuSelectSplitLeft?.setImageIfDesired(systemSymbolName: "arrow.left")
        self.menuSelectSplitRight?.setImageIfDesired(systemSymbolName: "arrow.right")
        self.menuSelectSplitAbove?.setImageIfDesired(systemSymbolName: "arrow.up")
        self.menuSelectSplitBelow?.setImageIfDesired(systemSymbolName: "arrow.down")
        self.menuMoveSplitDividerUp?.setImageIfDesired(systemSymbolName: "arrow.up.to.line")
        self.menuMoveSplitDividerDown?.setImageIfDesired(systemSymbolName: "arrow.down.to.line")
        self.menuMoveSplitDividerLeft?.setImageIfDesired(systemSymbolName: "arrow.left.to.line")
        self.menuMoveSplitDividerRight?.setImageIfDesired(systemSymbolName: "arrow.right.to.line")
        self.menuFloatOnTop?.setImageIfDesired(systemSymbolName: "square.filled.on.square")
        self.menuFindParent?.setImageIfDesired(systemSymbolName: "text.page.badge.magnifyingglass")
    }

    /// Sync all of our menu item keyboard shortcuts with the Ghostty configuration.
    @MainActor private func syncMenuShortcuts(_ config: Ghostty.Config) {
        guard ghostty.readiness == .ready else { return }

        menuShortcutManager.reset()

        syncMenuShortcut(config, action: "check_for_updates", menuItem: self.menuCheckForUpdates)
        // Leo (B-397): not synced to open_config; Settings… owns ⌘, (see LeoSettingsMenuShortcut).
        LeoSettingsMenuShortcut.sync(settings: self.menuLeoSettings, manager: menuShortcutManager)
        syncMenuShortcut(config, action: "reload_config", menuItem: self.menuReloadConfig)
        syncMenuShortcut(config, action: "quit", menuItem: self.menuQuit)

        syncMenuShortcut(config, action: "new_window", menuItem: self.menuNewWindow)
        syncMenuShortcut(config, action: "new_tab", menuItem: self.menuNewTab)
        syncMenuShortcut(config, action: "close_surface", menuItem: self.menuClose)
        syncMenuShortcut(config, action: "close_tab", menuItem: self.menuCloseTab)
        syncMenuShortcut(config, action: "close_window", menuItem: self.menuCloseWindow)
        syncMenuShortcut(config, action: "close_all_windows", menuItem: self.menuCloseAllWindows)
        syncMenuShortcut(config, action: "new_split:right", menuItem: self.menuSplitRight)
        syncMenuShortcut(config, action: "new_split:left", menuItem: self.menuSplitLeft)
        syncMenuShortcut(config, action: "new_split:down", menuItem: self.menuSplitDown)
        syncMenuShortcut(config, action: "new_split:up", menuItem: self.menuSplitUp)

        syncMenuShortcut(config, action: "undo", menuItem: self.menuUndo)
        syncMenuShortcut(config, action: "redo", menuItem: self.menuRedo)
        syncMenuShortcut(config, action: "copy_to_clipboard", menuItem: self.menuCopy)
        syncMenuShortcut(config, action: "paste_from_clipboard", menuItem: self.menuPaste)
        syncMenuShortcut(config, action: "paste_from_selection", menuItem: self.menuPasteSelection)
        syncMenuShortcut(config, action: "select_all", menuItem: self.menuSelectAll)
        syncMenuShortcut(config, action: "start_search", menuItem: self.menuFind)
        // Leo: not synced to end_search; Search in Workspace… owns ⇧⌘F (see LeoSearchMenuShortcut).
        LeoSearchMenuShortcut.sync(search: self.menuLeoProjectSearch, hideFindBar: self.menuHideFindBar, manager: menuShortcutManager)
        syncMenuShortcut(config, action: "search_selection", menuItem: self.menuSelectionForFind)
        syncMenuShortcut(config, action: "scroll_to_selection", menuItem: self.menuScrollToSelection)
        syncMenuShortcut(config, action: "navigate_search:next", menuItem: self.menuFindNext)
        syncMenuShortcut(config, action: "navigate_search:previous", menuItem: self.menuFindPrevious)

        syncMenuShortcut(config, action: "toggle_split_zoom", menuItem: self.menuZoomSplit)
        syncMenuShortcut(config, action: "goto_split:previous", menuItem: self.menuPreviousSplit)
        syncMenuShortcut(config, action: "goto_split:next", menuItem: self.menuNextSplit)
        syncMenuShortcut(config, action: "goto_split:up", menuItem: self.menuSelectSplitAbove)
        syncMenuShortcut(config, action: "goto_split:down", menuItem: self.menuSelectSplitBelow)
        syncMenuShortcut(config, action: "goto_split:left", menuItem: self.menuSelectSplitLeft)
        syncMenuShortcut(config, action: "goto_split:right", menuItem: self.menuSelectSplitRight)
        syncMenuShortcut(config, action: "resize_split:up,10", menuItem: self.menuMoveSplitDividerUp)
        syncMenuShortcut(config, action: "resize_split:down,10", menuItem: self.menuMoveSplitDividerDown)
        syncMenuShortcut(config, action: "resize_split:right,10", menuItem: self.menuMoveSplitDividerRight)
        syncMenuShortcut(config, action: "resize_split:left,10", menuItem: self.menuMoveSplitDividerLeft)
        syncMenuShortcut(config, action: "equalize_splits", menuItem: self.menuEqualizeSplits)
        syncMenuShortcut(config, action: "reset_window_size", menuItem: self.menuReturnToDefaultSize)

        syncMenuShortcut(config, action: "increase_font_size:1", menuItem: self.menuIncreaseFontSize)
        syncMenuShortcut(config, action: "decrease_font_size:1", menuItem: self.menuDecreaseFontSize)
        syncMenuShortcut(config, action: "reset_font_size", menuItem: self.menuResetFontSize)
        syncMenuShortcut(config, action: "prompt_surface_title", menuItem: self.menuChangeTitle)
        syncMenuShortcut(config, action: "prompt_tab_title", menuItem: self.menuChangeTabTitle)
        syncMenuShortcut(config, action: "toggle_quick_terminal", menuItem: self.menuQuickTerminal)
        syncMenuShortcut(config, action: "toggle_visibility", menuItem: self.menuToggleVisibility)
        syncMenuShortcut(config, action: "toggle_window_float_on_top", menuItem: self.menuFloatOnTop)
        syncMenuShortcut(config, action: "inspector:toggle", menuItem: self.menuTerminalInspector)
        syncMenuShortcut(config, action: "toggle_command_palette", menuItem: self.menuCommandPalette)

        syncMenuShortcut(config, action: "toggle_secure_input", menuItem: self.menuSecureInput)

        // Leo: the old tab shortcuts go to sidebar rows (B-059).
        LeoRowMenuShortcuts.sync(
            config, selectRow: self.menuSelectRow, next: self.menuSelectNextRow, previous: self.menuSelectPreviousRow,
            manager: menuShortcutManager
        )
        LeoHistoryMenu.sync(back: self.menuLeoBack, forward: self.menuLeoForward, manager: menuShortcutManager)

        // This menu item is NOT synced with the configuration because it disables macOS
        // global fullscreen keyboard shortcut. The shortcut in the Ghostty config will continue
        // to work but it won't be reflected in the menu item.
        //
        // syncMenuShortcut(config, action: "toggle_fullscreen", menuItem: self.menuToggleFullScreen)

        // Dock menu
        reloadDockMenu()

        // The start screen's shortcut tooltips follow the items (B-080).
        leoRuntime.shortcutHints.sync(menu: NSApp.mainMenu)
    }

    @MainActor private func syncMenuShortcut(_ config: Ghostty.Config, action: String, menuItem: NSMenuItem?) {
        menuShortcutManager.syncMenuShortcut(config, action: action, menuItem: menuItem)
    }

    @MainActor func performGhosttyBindingMenuKeyEquivalent(with event: NSEvent) -> Bool {
        menuShortcutManager.performGhosttyBindingMenuKeyEquivalent(with: event)
    }

    /// Leo: a key that is one of Leo's fixed menu shortcuts (⌘, ⇧⌘F ⌃Tab…), performed through the menu.
    @MainActor func performLeoFixedMenuShortcut(with event: NSEvent) -> Bool {
        menuShortcutManager.performFixedShortcutMenuKeyEquivalent(with: event)
    }

    /// Leo: a key that stays the menu's even while its item is dimmed (Back / Forward).
    @MainActor func isLeoReservedShortcut(_ event: NSEvent) -> Bool {
        menuShortcutManager.isReservedShortcut(event)
    }
}

// MARK: Floating Windows

extension AppDelegate {
    func syncFloatOnTopMenu(_ window: NSWindow?) {
        guard let window = (window ?? NSApp.keyWindow) as? TerminalWindow else {
            // If some other window became key we always turn this off
            self.menuFloatOnTop?.state = .off
            return
        }

        self.menuFloatOnTop?.state = window.level == .floating ? .on : .off
    }

    @IBAction func floatOnTop(_ menuItem: NSMenuItem) {
        menuItem.state = menuItem.state == .on ? .off : .on
        guard let window = NSApp.keyWindow else { return }
        window.level = menuItem.state == .on ? .floating : .normal
    }

    @IBAction func useAsDefault(_ sender: NSMenuItem) {
        let ud = UserDefaults.ghostty
        let key = TerminalWindow.defaultLevelKey
        if menuFloatOnTop?.state == .on {
            ud.set(NSWindow.Level.floating, forKey: key)
        } else {
            ud.removeObject(forKey: key)
        }
    }

    @IBAction func setAsDefaultTerminal(_ sender: NSMenuItem) {
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: .unixExecutable) { error in
            guard let error else { return }
            Task { @MainActor in
                let alert = NSAlert()
                alert.messageText = "Failed to Set Default Terminal"
                alert.informativeText = """
                Leo could not be set as the default terminal application.

                Error: \(error.localizedDescription)
                """
                alert.alertStyle = .warning
                alert.runModal()
            }
        }
    }
}

// MARK: NSMenuItemValidation

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(setAsDefaultTerminal(_:)):
            return NSWorkspace.shared.defaultTerminal != Bundle.main.bundleURL

        case #selector(floatOnTop(_:)),
            #selector(useAsDefault(_:)):
            // Float on top items only active if the key window is a primary
            // terminal window (not quick terminal).
            return NSApp.keyWindow is TerminalWindow

        case #selector(undo(_:)):
            if undoManager.canUndo {
                item.title = "Undo \(undoManager.undoActionName)"
            } else {
                item.title = "Undo"
            }
            return undoManager.canUndo

        case #selector(redo(_:)):
            if undoManager.canRedo {
                item.title = "Redo \(undoManager.redoActionName)"
            } else {
                item.title = "Redo"
            }
            return undoManager.canRedo

        default:
            return true
        }
    }
}

// MARK: - Termination Flow

extension AppDelegate {
    func terminate() -> NSApplication.TerminateReply {
        let controllersNeedConfirmation = NSApplication.shared.windows
            .compactMap { $0.windowController as? BaseTerminalController }
            .filter { !$0.windowCanBeClosedWithoutConfirmation() }

        guard !controllersNeedConfirmation.isEmpty else {
            return .terminateNow
        }

        if controllersNeedConfirmation.count == 1 {
            Task {
                let response = await controllersNeedConfirmation[0].confirmCloseAsync(
                    messageText: "Quit Leo?",
                    informativeText: "The terminal still has a running process. If you quit, the process will be killed.",
                    confirmButtonTitle: "Terminate",
                )

                if [.OK, .alertFirstButtonReturn].contains(response) {
                    // Leo: editor edits made while this was up are asked about.
                    // A yes marks the instance lock (B-092).
                    await NSApp.reply(toApplicationShouldTerminate: leoInstanceClaim.markingExiting(ifApproved: leoRuntime.resolveUnsavedEdits()))
                } else {
                    await NSApp.reply(toApplicationShouldTerminate: false)
                }
            }

            return .terminateLater
        } else {
            let alert = NSAlert.reviewWindowsAlert(
                messageText: "You have \(controllersNeedConfirmation.count) windows with running processes. Do you want to review these windows before quitting?"
            )

            switch alert.runModal() {
            case .alertFirstButtonReturn:
                reviewWindows(controllersNeedConfirmation)
                return .terminateLater
            case .alertSecondButtonReturn:
                return .terminateNow
            default:
                return .terminateCancel
            }
        }
    }

    private func reviewWindows(_ controllers: [BaseTerminalController]) {
        Task {
            for controller in controllers {
                let response = await controller.confirmCloseAsync(
                    messageText: "Quit Leo?",
                    informativeText: "The terminal still has a running process. If you quit, the process will be killed.",
                    confirmButtonTitle: "Terminate",
                )

                if [.OK, .alertFirstButtonReturn].contains(response) {
                    // Leo: its editor's edits made during the review are asked about.
                    guard await leoRuntime.resolveUnsavedEdits(in: controller.window.map { [$0] } ?? []) else {
                        await NSApp.reply(toApplicationShouldTerminate: false)
                        return
                    }

                    // Close this window and until next review is cancelled
                    await controller.window?.close()
                    continue
                } else {
                    await NSApp.reply(toApplicationShouldTerminate: false)
                    // Cancel the review
                    return
                }
            }
            // Leo: and any other window's. A yes marks the instance lock (B-092).
            await NSApp.reply(toApplicationShouldTerminate: leoInstanceClaim.markingExiting(ifApproved: leoRuntime.resolveUnsavedEdits()))
        }
    }
}

/// Represents the state of the quick terminal controller.
private enum QuickTerminalState {
    /// Controller has not been initialized and has no pending restoration state.
    case uninitialized
    /// Restoration state is pending; controller will use this when first accessed.
    case pendingRestore(QuickTerminalRestorableState)
    /// Controller has been initialized.
    case initialized(QuickTerminalController)
}
