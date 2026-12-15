import Foundation

/// When the chat shows the live terminal strip over its top edge.
enum LeoLiveTerminalMode: String, CaseIterable, Identifiable {
    /// Only while the chat is on screen and the agent's terminal is not.
    case whenHidden
    /// Whenever the chat is on screen, including side by side with the terminal.
    case always
    case off

    var id: String { rawValue }

    /// The picker's label for the choice.
    var settingsTitle: String {
        switch self {
        case .whenHidden: "When the terminal is hidden"
        case .always: "Always"
        case .off: "Off"
        }
    }
}

/// The app-wide "Live terminal in chat" choice (Settings ▸ General ▸ Chat).
/// One instance is shared by every window's chat and by Settings, so a change
/// there reaches open windows at once. It publishes its own writes: there is
/// no defaults observer, so nothing here can be called back from inside
/// another defaults write.
@MainActor final class LeoLiveTerminalInChatSetting: ObservableObject {
    static let defaultsKey = "leo.chat.liveTerminalMode"

    @Published var mode: LeoLiveTerminalMode {
        didSet {
            guard mode != oldValue else { return }
            defaults.set(mode.rawValue, forKey: Self.defaultsKey)
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        mode = (defaults.object(forKey: Self.defaultsKey) as? String).flatMap(LeoLiveTerminalMode.init) ?? .whenHidden
    }
}
