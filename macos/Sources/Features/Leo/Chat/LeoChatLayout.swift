import CoreGraphics
import LeoKit

/// What an agent's Terminal | Chat switch asks for.
enum LeoAgentViewChoice: Equatable, Sendable {
    case terminal
    case chat
}

/// How the content area right of the sidebar is shared between the
/// terminal column and the chat pane. Chat always narrows the terminal (which
/// reflows) when both fit at their minimum widths; only too narrow for both
/// does chat replace the terminal, which stays laid out at full width
/// underneath, so its surface and tmux size never change while it's hidden.
enum LeoChatLayout: Equatable {
    case terminal
    case chatReplacingTerminal
    case sideBySide

    static let terminalMinimumWidth: CGFloat = 480
    static let chatMinimumWidth: CGFloat = 320
    static let chatMaximumWidth: CGFloat = 560
    /// Side by side, the chat's share of the content area before clamping.
    static let chatWidthFraction: CGFloat = 0.38
    static let dividerWidth: CGFloat = 1
    /// The narrowest content area that shows chat beside the terminal: just
    /// room for both panes at their minimums (B-505: a rounder 1000 made chat
    /// cover the terminal in windows with room for both).
    static let sideBySideMinimumWidth: CGFloat = terminalMinimumWidth + dividerWidth + chatMinimumWidth

    init(contentWidth: CGFloat, choice: LeoAgentViewChoice) {
        switch choice {
        case .terminal: self = .terminal
        case .chat:
            // A NaN width compares false, so it falls back to replacing.
            self = contentWidth >= Self.sideBySideMinimumWidth ? .sideBySide : .chatReplacingTerminal
        }
    }

    var showsChat: Bool { self != .terminal }
    var isTerminalVisible: Bool { self != .chatReplacingTerminal }

    /// The switch's lit segments: both when side by side.
    var activeSegments: Set<LeoAgentViewChoice> {
        switch self {
        case .terminal: [.terminal]
        case .chatReplacingTerminal: [.chat]
        case .sideBySide: [.terminal, .chat]
        }
    }

    /// What the switch shows after `clicked` is clicked in this layout: Chat
    /// is a toggle, so clicking it while chat is on screen closes it. The
    /// Terminal segment always shows the terminal alone.
    func choice(afterClicking clicked: LeoAgentViewChoice) -> LeoAgentViewChoice {
        clicked == .chat && showsChat ? .terminal : clicked
    }

    /// The chat's width in `contentWidth`. Side by side, a `preferred` (dragged)
    /// width replaces the default share; it is clamped here, for display only,
    /// so the caller's stored value survives a narrow window.
    func chatWidth(in contentWidth: CGFloat, preferred: CGFloat? = nil) -> CGFloat {
        switch self {
        case .terminal: return 0
        case .chatReplacingTerminal: return contentWidth
        case .sideBySide:
            let terminalLimit = contentWidth - Self.terminalMinimumWidth - Self.dividerWidth
            if let preferred { return max(Self.chatMinimumWidth, min(preferred, terminalLimit)) }
            let ceiling = min(Self.chatMaximumWidth, terminalLimit)
            return max(Self.chatMinimumWidth, min(ceiling, (contentWidth * Self.chatWidthFraction).rounded()))
        }
    }

    func terminalWidth(in contentWidth: CGFloat, preferred: CGFloat? = nil) -> CGFloat {
        switch self {
        case .terminal, .chatReplacingTerminal: contentWidth
        case .sideBySide: contentWidth - Self.dividerWidth - chatWidth(in: contentWidth, preferred: preferred)
        }
    }
}

/// Where a request to focus an agent's terminal should actually land.
enum LeoFocusTarget: Equatable {
    case terminal
    case chatComposer

    /// A terminal covered by chat must not take the keyboard: keystrokes
    /// would go to an agent nobody can see, so the composer takes it.
    init(for layout: LeoChatLayout) {
        self = layout.isTerminalVisible ? .terminal : .chatComposer
    }
}

/// Each agent's switch position, remembered for the app session.
struct LeoAgentViewChoices: Equatable {
    private var choices: [LeoAgentID: LeoAgentViewChoice] = [:]

    subscript(agent: LeoAgentID) -> LeoAgentViewChoice { choices[agent] ?? .terminal }

    func setting(_ choice: LeoAgentViewChoice, for agent: LeoAgentID) -> Self {
        var copy = self
        copy.choices[agent] = choice
        return copy
    }
}
