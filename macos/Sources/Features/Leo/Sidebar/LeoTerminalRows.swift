import Combine
import Foundation

/// B-057 (D-099, D-111): one plain shell in its window's "Terminals"
/// sidebar section. The row owns its surface -- and, B-333, the layout of
/// shells split beside it -- for its whole life: switching away hides the
/// layout whole, and only closing the row (⌘W, `exit`) ends its surface --
/// unless its pane closes beside a split, shown or hidden, when a plain
/// shell left there carries it on in its sidebar slot (B-082). Split
/// panes are panes of the row's layout, never rows of their own.
struct LeoTerminalRow: Identifiable, Equatable, Sendable {
    /// The shell's surface (the one carrying the row on, after B-082).
    let id: UUID
    /// The terminal's own title (Ghostty's surface title), as it changes.
    let title: String

    /// What a row shows before its terminal has set a title.
    static let untitled = "Terminal"
    /// What Ghostty titles a surface whose terminal set none.
    static let ghosttyFallbackTitle = "👻"

    /// The title as the row shows it: without surrounding space (B-079),
    /// else "Terminal".
    var displayTitle: String { Self.displayTitle(of: title) }

    /// `title` as a row shows it (also what a close confirm names, B-088).
    static func displayTitle(of title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == ghosttyFallbackTitle ? untitled : trimmed
    }
}

/// A window's terminal rows, oldest first. Immutable: each change returns
/// a new list.
struct LeoTerminalList: Equatable, Sendable {
    let rows: [LeoTerminalRow]

    init(rows: [LeoTerminalRow] = []) { self.rows = rows }

    func contains(_ id: UUID) -> Bool { rows.contains { $0.id == id } }

    /// The rows' surfaces, in order: what a retitle leaves alone.
    var ids: [UUID] { rows.map(\.id) }

    /// `row` last; a row already listed stays as it is.
    func adding(_ row: LeoTerminalRow) -> Self {
        contains(row.id) ? self : Self(rows: rows + [row])
    }

    func removing(_ id: UUID) -> Self { Self(rows: rows.filter { $0.id != id }) }

    /// `id`'s row carried on as `row`, in its place (B-082). A row already
    /// listed as `row` stays as it is, and `id`'s goes. Unchanged when `id`
    /// isn't listed.
    func replacing(_ id: UUID, with row: LeoTerminalRow) -> Self {
        guard contains(id) else { return self }
        if row.id != id && contains(row.id) { return removing(id) }
        return Self(rows: rows.map { $0.id == id ? row : $0 })
    }

    func retitling(_ id: UUID, to title: String) -> Self {
        Self(rows: rows.map { $0.id == id ? LeoTerminalRow(id: id, title: title) : $0 })
    }

    /// The row shown once `id` closes, as Finder and Mail pick one after a
    /// delete: the next row, else the previous one. `nil` when `id` is the
    /// only row, or isn't listed.
    func neighbour(of id: UUID) -> UUID? { neighbours(of: id).first }

    /// Every other row, in the order one is picked to show once `id`
    /// closes: the rows after it, nearest first, then those before it,
    /// nearest first -- so a neighbour with nothing to show is passed over
    /// for the next. Empty when `id` isn't listed.
    func neighbours(of id: UUID) -> [UUID] {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return [] }
        return (rows[(index + 1)...] + rows[..<index].reversed()).map(\.id)
    }
}

/// One window's terminal rows and which of them its sidebar selects (per
/// window: a shell lives in the window that made it, while the agent list
/// and its selection are app-wide in `LeoSidebarModel`). Owned by the
/// window's `LeoWindowSession`; the attach host adds, retitles and removes
/// rows as their surfaces come and go.
@MainActor final class LeoWindowTerminals: ObservableObject {
    /// The rows, oldest first. The window's rows change (`objectWillChange`)
    /// only when a row comes, goes or carries on as another shell; a
    /// retitle reaches `titles` alone. So what observes the rows for what
    /// is listed and selected (the sidebar, the content area) doesn't
    /// redraw as a terminal retitles itself, ~10 times a second for a
    /// spinner in its title.
    private(set) var list = LeoTerminalList()
    /// The rows' labels, as their terminals retitle: what the Terminals
    /// section draws.
    let titles = LeoTerminalTitles()
    /// The terminal row this window's sidebar selects; `nil` when an agent
    /// row (or nothing) is selected there.
    @Published private(set) var selection: UUID? { didSet { changed() } }
    /// Whether this window's sidebar selects the pinned Inbox row instead
    /// (the content area shows the inbox). Exclusive with `selection`, and
    /// ended by anything else being selected here: an agent, a terminal, or
    /// an attach landing in this window. The app-wide agent selection is
    /// untouched either way.
    @Published private(set) var isInboxSelected = false
    /// B-332: the rows, a title or the selection changed -- what the
    /// window saves for restoring at launch (wired by `LeoRuntime`).
    var changed: () -> Void = {}
    /// The Inbox was shown here: a step in the window's history.
    var inboxShown: () -> Void = {}
    /// Shows the row in the window's content area (wired by `LeoRuntime`).
    var showRequested: (UUID) -> Void = { _ in }
    /// Closes the shown row: its neighbour shows instead, or the start
    /// screen (wired by `LeoRuntime`). Asked by `TerminalController` once
    /// Ghostty's own close (and its busy-process confirm) has decided.
    var closeRequested: (UUID) -> Void = { _ in }
    /// Whether a shell this window keeps hidden has a running process, so
    /// closing the window asks first (wired by `LeoRuntime`).
    var hasBusyHiddenShell: () -> Bool = { false }
    /// B-177: the row's context menu, wired by `LeoRuntime` as the rest.
    /// Rename… titles the row's shell; an empty name restores its own title.
    var renameRequested: (UUID, String) -> Void = { _, _ in }
    /// Split Right / Split Down: the row shows, then splits beside its shell.
    var splitRequested: (UUID, LeoSplitDirection) -> Void = { _, _ in }
    /// Close, asking first as ⌘W does when a process is running.
    var closeFromMenuRequested: (UUID) -> Void = { _ in }
    /// The terminal's own title under any name given to the row (what
    /// Rename… restores when left blank).
    var liveTitle: (UUID) -> String? = { _ in nil }
    /// B-274: a row went (its shell closed), or carried on as another
    /// shell (B-082); its editor and browser pane go, or go along.
    var rowRemoved: (UUID) -> Void = { _ in }
    var rowReplaced: (_ old: UUID, _ new: UUID) -> Void = { _, _ in }

    var rows: [LeoTerminalRow] { list.rows }

    func contains(_ id: UUID) -> Bool { list.contains(id) }

    func add(_ id: UUID, title: String) {
        update(list.adding(LeoTerminalRow(id: id, title: title)))
    }

    func retitle(_ id: UUID, to title: String) {
        update(list.retitling(id, to: title))
    }

    /// B-082: `id`'s row carries on as `newID`'s shell, in its slot; a
    /// selection on it moves along. Nothing changes when `id` isn't listed.
    func replace(_ id: UUID, with newID: UUID, title: String) {
        guard contains(id) else { return }
        update(list.replacing(id, with: LeoTerminalRow(id: newID, title: title)))
        if selection == id { selection = newID }
        rowReplaced(id, newID)
    }

    /// The row is gone (its shell closed); so is its selection.
    func remove(_ id: UUID) {
        guard contains(id) else { return }
        update(list.removing(id))
        if selection == id { selection = nil }
        rowRemoved(id)
    }

    /// Selects a row this window holds, or none.
    func select(_ id: UUID?) {
        if isInboxSelected { isInboxSelected = false }
        let selected = id.flatMap { contains($0) ? $0 : nil }
        guard selected != selection else { return }
        selection = selected
    }

    /// Selects the pinned Inbox row (deselecting any terminal row).
    func selectInbox() {
        isInboxSelected = true
        if selection != nil { selection = nil }
        inboxShown()
    }

    /// A click on the row, or Return with it selected: select and show it.
    func activate(_ id: UUID) {
        guard contains(id) else { return }
        select(id)
        showRequested(id)
    }

    // MARK: The row's menu (B-177). Each acts only on a row this window
    // lists, and none of them moves the selection by itself.

    func rename(_ id: UUID, to name: String) {
        guard contains(id) else { return }
        renameRequested(id, name)
    }

    func split(_ id: UUID, _ direction: LeoSplitDirection) {
        guard contains(id) else { return }
        splitRequested(id, direction)
    }

    func closeFromMenu(_ id: UUID) {
        guard contains(id) else { return }
        closeFromMenuRequested(id)
    }

    /// Publishes only real changes: a title the terminal sets again
    /// redraws nothing, and a new title only its row's label.
    private func update(_ updated: LeoTerminalList) {
        guard updated != list else { return }
        if updated.ids != list.ids { objectWillChange.send() }
        list = updated
        titles.show(updated.labels)
        changed()
    }
}

/// A window's Terminals rows as they read (`LeoTerminalList.labels`):
/// what the Terminals section draws. The section observes `rows`, which
/// changes only when a terminal comes, goes or moves; each row observes
/// its own `LeoTerminalTitle`. A List reconfigures every visible row
/// whenever what it lists changes, so a retitle stays within its row.
@MainActor final class LeoTerminalTitles: ObservableObject {
    @Published private(set) var rows: [LeoTerminalTitle] = []

    var labels: [LeoTerminalRowLabel] { rows.map(\.label) }

    fileprivate func show(_ labels: [LeoTerminalRowLabel]) {
        if labels.map(\.id) != rows.map(\.id) {
            let shown = Dictionary(rows.map { ($0.id, $0) }) { first, _ in first }
            rows = labels.map { shown[$0.id] ?? LeoTerminalTitle($0) }
        }
        zip(rows, labels).forEach { $0.show($1) }
    }
}

/// One Terminals row's label, observed by that row alone.
@MainActor final class LeoTerminalTitle: ObservableObject, Identifiable {
    let id: UUID
    @Published private(set) var label: LeoTerminalRowLabel

    init(_ label: LeoTerminalRowLabel) {
        id = label.id
        self.label = label
    }

    fileprivate func show(_ label: LeoTerminalRowLabel) {
        guard label != self.label else { return }
        self.label = label
    }
}
