#if DEBUG
import AppKit
import Foundation
import LeoKit
import OSLog

/// DEBUG builds only: `LEO_CHANGES_FIXTURE` opens a local repository as a fake agent's workspace
/// with the Changes review in a chosen state, so GUI captures of the navigator, the pinned tab and
/// the Compare menu needn't click through.
///
///     <absolute repo>?scope=all|uncommitted|commit:<sha>&mode=changes|files&tab=1&select=<path>&menu=compare|commit|discard&comments=1&offline=<minutes>&loading=<seconds>&turns=1
///
/// `menu=discard` puts up the selected row's Discard sheet; its buttons only close it.
/// `comments=1` clears the fake agent's review and fills it for the capture: two pending comments, and a
/// comment box open with words in it. Nothing is sent.
///
/// `offline=4` drops the machine and ages the cache four minutes (08b); `loading=2` loads one diff every
/// two seconds, and the view comes up while it does (08c).
///
/// `turns=1` gives the fake agent recorded turns (one running, one undone) for the Compare menu's Turns
/// section; there is no daemon behind them.
///
/// Everything after the path is optional; `mode` defaults to `changes`.
struct LeoChangesFixtureSpec: Equatable {
    enum Menu: String, Equatable { case compare, commit, discard }

    static let environmentKey = "LEO_CHANGES_FIXTURE"
    /// The fake agent's name: its row is the only one in the sidebar.
    static let agentName = "changes-fixture"

    var repo: String
    var scope: LeoDiffScope = .allChanges
    var mode: LeoNavigatorMode = .changes
    var opensTab = false
    var selectedPath: String?
    var menu: Menu?
    var showsComments = false
    /// `offline=<minutes>`: the machine reads as unreachable and the cache as that old.
    var offlineCacheMinutes: Double?
    /// `loading=<seconds>`: each file's diff arrives that much later than the last.
    var loadingDelaySeconds: Double?
    var showsTurns = false

    /// Nil for a missing, relative or empty path; an unknown option is ignored, not fatal.
    init?(_ value: String?) {
        guard let value, !value.isEmpty else { return nil }
        let parts = value.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let repo = String(parts[0])
        guard repo.hasPrefix("/") else { return nil }
        self.repo = repo
        let options = parts.count > 1 ? parts[1].split(separator: "&") : []
        for option in options {
            let pair = option.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { continue }
            apply(key: String(pair[0]), value: String(pair[1]))
        }
    }

    private mutating func apply(key: String, value: String) {
        switch key {
        case "scope": scope = Self.scope(value) ?? scope
        case "mode": mode = value == "files" ? .files : .changes
        case "tab": opensTab = value == "1"
        case "select": selectedPath = value.isEmpty ? nil : value
        case "menu": menu = Menu(rawValue: value)
        case "comments": showsComments = value == "1"
        case "offline": offlineCacheMinutes = Double(value)
        case "loading": loadingDelaySeconds = Double(value)
        case "turns": showsTurns = value == "1"
        default: break
        }
    }

    private static func scope(_ value: String) -> LeoDiffScope? {
        switch value {
        case "all": return .allChanges
        case "uncommitted": return .uncommitted
        default:
            guard value.hasPrefix("commit:"), value.count > "commit:".count else { return nil }
            return .commit(String(value.dropFirst("commit:".count)))
        }
    }

    static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Self? {
        Self(environment[environmentKey])
    }
}

/// Hands the spec to the first window that comes up.
@MainActor final class LeoChangesFixture {
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")
    private var pending: LeoChangesFixtureSpec?

    init(spec: LeoChangesFixtureSpec? = .fromEnvironment()) { pending = spec }

    func windowCameUp(_ apply: (LeoChangesFixtureSpec) -> Void) {
        guard let spec = pending else { return }
        pending = nil
        apply(spec)
    }

    /// Shows a fake local agent whose workspace is the spec's repo and puts its review in the spec's state.
    func install(_ spec: LeoChangesFixtureSpec, into model: LeoSidebarModel, session: LeoWindowSession) async {
        let row = LeoAgentRow(
            host: .local, name: LeoChangesFixtureSpec.agentName, template: nil, status: .running, activity: .idle, actionDetail: nil,
            workspace: spec.repo, startedAt: "s")
        model.receive(LeoSidebarSnapshot(rows: [row], connectivity: .connected, generation: .max), for: .local)
        model.userSelected(row.id)
        let pane = session.panes.pane(for: .agent(host: .local, name: row.name, dispatchID: nil))
        session.panes.activate(.agent(host: .local, name: row.name, dispatchID: nil))
        await pane.browser.open(LeoEditorAgentContext(host: .local, name: row.name, workspace: spec.repo))
        guard let changes = pane.changes else {
            Self.logger.error("LEO_CHANGES_FIXTURE: the row has no Changes model")
            return
        }
        if let seconds = spec.loadingDelaySeconds {
            changes.debugBatchDelay = .milliseconds(Int(seconds * 1_000))
            Task { await changes.open() }
            // The list is in and the diffs are still arriving.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        } else {
            await changes.open()
        }
        if spec.scope != .allChanges { await changes.setScope(spec.scope) }
        changes.selectedPath = spec.selectedPath
        if let minutes = spec.offlineCacheMinutes { changes.debugSimulateOffline(cacheAgeMinutes: minutes) }
        if spec.showsComments { Self.seedComments(in: changes, preferring: spec.selectedPath) }
        pane.setNavigatorMode(spec.mode)
        if spec.opensTab { pane.showChanges() }
        // Let the navigator lay out before a menu pops up under its card.
        try? await Task.sleep(nanoseconds: 600_000_000)
        // Last: opening reads the agent's real turn list (it has none), which would replace the sample.
        if spec.showsTurns {
            await changes.settle()
            changes.turnList = Self.sampleTurns(now: Date())
        }
        if let menu = spec.menu { pane.presentFixtureMenu(menu) }
    }
}

extension LeoChangesFixture {
    static func sampleTurns(now: Date) -> LeoTurnList {
        func turn(_ seq: Int, _ preview: String, minutesAgo: Double, undone: Bool = false, running: Bool = false) -> LeoTurnSnapshot {
            LeoTurnSnapshot(
                seq: seq, promptPreview: preview, startedAt: now.addingTimeInterval(-minutesAgo * 60), undone: undone,
                baselineCommit: "HEAD", endCommit: running ? nil : "HEAD")
        }
        return LeoTurnList(supported: true, turns: [
            turn(4, "Now add a test for the empty case", minutesAgo: 1, running: true),
            turn(3, "Rename closedTabs to recentlyClosed everywhere and update the docs to match", minutesAgo: 9, undone: true),
            turn(2, "Reopen the last closed tab with \u{2318}\u{21E7}T", minutesAgo: 26),
            turn(1, "Why does the tab bar flicker when I close a tab?", minutesAgo: 130),
        ])
    }

    static let sampleBoxText = "Name this recentlyClosed? On its own `closed` reads like a Bool."
    static let sampleCardText = "If the file was deleted after it was closed, this reopens a tab on a missing file. Skip entries whose file is gone and try the next one."

    /// An empty review, then two pending comments (the first changed line of the first hunk of the
    /// shown file, and the first of another file's) and a box below the first hunk's last changed line.
    static func seedComments(in changes: LeoChangesModel, preferring path: String?) {
        changes.discardDrafts()
        let candidates = changes.files.filter { $0.state == .loaded && $0.diff.hunks.contains { hunk in hunk.lines.contains { $0.kind == .added } } }
        guard let shown = candidates.first(where: { $0.path == path }) ?? candidates.first else { return }
        changes.selectedPath = shown.path
        func added(_ hunk: LeoHunk, last: Bool) -> Int? {
            let numbers = hunk.lines.filter { $0.kind == .added }.compactMap(\.newNumber)
            return last ? numbers.last : numbers.first
        }
        let hunks = shown.diff.hunks
        // Both in the first hunk, one above the other, so one capture holds the card and the box.
        let boxLine = hunks.first.flatMap { added($0, last: true) }
        let cardLine = hunks.first.flatMap { added($0, last: false) }.flatMap { $0 == boxLine ? nil : $0 }
        if let cardLine { changes.addComment(path: shown.path, side: .new, line: cardLine, body: sampleCardText) }
        if let other = candidates.first(where: { $0.path != shown.path }), let line = other.diff.hunks.first.flatMap({ added($0, last: false) }) {
            changes.addComment(path: other.path, side: .new, line: line, body: "Same question as in the other file.")
        }
        if let boxLine, let box = changes.openComposer(path: shown.path, side: .new, line: boxLine) {
            changes.setComposerText(box.id, sampleBoxText)
        }
    }
}

extension LeoRowPane {
    /// Pops the Compare menu (or its Commit submenu on its own) over the shown navigator, for the capture.
    func presentFixtureMenu(_ menu: LeoChangesFixtureSpec.Menu) { presentFixtureMenuHandler?(menu) }
}

extension LeoChangesNavigatorViewController {
    /// Pops the menu now. The popup tracks until dismissed, so the capture runs while it is up. The
    /// Commit submenu opens from a hover a script can't make, so it is popped as a root menu.
    func presentFixtureMenu(_ kind: LeoChangesFixtureSpec.Menu) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if kind == .discard { return presentFixtureDiscard() }
            let choices = await model.scopeChoices()
            let root = makeScopeMenu(commits: choices.commits, branches: choices.branches)
            let shown: NSMenu
            switch kind {
            case .compare, .discard:
                shown = root
            case .commit:
                guard let item = root.items.first(where: { $0.title.hasPrefix("Commit") && $0.submenu != nil }), let submenu = item.submenu else { return }
                item.submenu = nil
                shown = submenu
            }
            fixtureMenuAnchor.map { shown.popUp(positioning: nil, at: NSPoint(x: 0, y: $0.bounds.height + 4), in: $0) }
        }
    }

    /// The selected row's Discard question as the real sheet. Nothing is wired to its answer: a
    /// capture never discards.
    private func presentFixtureDiscard() {
        guard let path = model.selectedPath, let prompt = model.git.discardPrompt(for: path), let window = view.window else { return }
        LeoChangesGitSheets.discardAlert(prompt).beginSheetModal(for: window) { _ in }
    }
}
#endif
