import Foundation
import LeoKit

/// What the setup window says about each harness: names, how to get it, how to sign in.
extension LeoHarness {
    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .opencode: "OpenCode"
        case .pi: "Pi"
        case .antigravity: "Antigravity"
        }
    }

    /// Shown, and copyable, when the CLI isn't installed.
    var installCommand: String {
        switch self {
        case .claude: "curl -fsSL https://claude.ai/install.sh | bash"
        case .codex: "brew install --cask codex"
        case .opencode: "brew install anomalyco/tap/opencode"
        case .pi: "npm i -g @earendil-works/pi-coding-agent"
        case .antigravity: "Install Antigravity from its site"
        }
    }

    var docsURL: URL {
        switch self {
        case .claude: URL(string: "https://code.claude.com/docs")!
        case .codex: URL(string: "https://github.com/openai/codex")!
        case .opencode: URL(string: "https://opencode.ai/docs")!
        case .pi: URL(string: "https://pi.dev/docs/latest/quickstart")!
        case .antigravity: URL(string: "https://antigravity.google/docs/getting-started")!
        }
    }

    /// The CLI's own login command, nil for a harness with none (Antigravity).
    var loginArguments: [String]? {
        switch self {
        case .claude: ["auth", "login"]
        case .codex: ["login"]
        case .opencode: ["auth", "login"]
        case .pi: ["auth", "login"]
        case .antigravity: nil
        }
    }
}

extension LeoHarnessStatus {
    var label: String {
        switch self {
        case .ready: "Ready"
        case .notSignedIn: "Not signed in"
        case .notInstalled: "Not installed"
        case .unknown: "Installed, sign-in not checked"
        }
    }

    var version: String? {
        switch self {
        case .ready(let version), .notSignedIn(let version), .unknown(let version): version
        case .notInstalled: nil
        }
    }
}

extension LeoUseCase {
    var title: String {
        switch self {
        case .coding: "Coding in my repos"
        case .assistant: "Personal assistant"
        case .background: "Scheduled and background jobs"
        }
    }

    var blurb: String {
        switch self {
        case .coding: "Agents that read, edit and test code in your project folders."
        case .assistant: "A general helper you can message from anywhere."
        case .background: "Unattended agents for recurring or long-running work."
        }
    }
}

extension LeoSetupTier {
    var title: String {
        switch self {
        case .economy: "Economy"
        case .balanced: "Balanced"
        case .max: "Max quality"
        }
    }

    var blurb: String {
        switch self {
        case .economy: "Smaller models and lighter effort. Cheapest and fastest."
        case .balanced: "Strong models for planning and review, lighter ones for searching."
        case .max: "The strongest model and highest effort for every role."
        }
    }
}
