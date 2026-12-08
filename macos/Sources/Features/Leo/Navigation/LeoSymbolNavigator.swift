import Combine
import Foundation
import LeoKit

/// What Go to Symbol needs from the editor group it runs on (spec 03b): the file's symbols and
/// the three things it does to the editor. The closures hold the tab that was on screen when the
/// panel opened, so a preview and its end always reach the same tab.
struct LeoSymbolSession {
    var fileName: String
    var language: String
    /// The file has a grammar but is past what is parsed for symbols: an empty list says so.
    var isTooLarge = false
    var entries: [LeoJumpBar.OutlineEntry]
    /// Scrolls `line` (1-based) into view and bands it; the caret stays put.
    var preview: @MainActor (_ line: Int) -> Void
    /// Takes the band away; `restoringScroll` goes back to where the first preview began.
    var endPreview: @MainActor (_ restoringScroll: Bool) -> Void
    /// Puts the caret on `line` (1-based). Called only once the preview has ended.
    var jump: @MainActor (_ line: Int) async throws -> Void
}

/// How the navigator gets its session: nil when no file is open to list symbols of.
struct LeoSymbolEnvironment {
    var session: @MainActor () async -> LeoSymbolSession?

    static let none = LeoSymbolEnvironment(session: { nil })
}

/// Go to Symbol's model (spec 03b): the open file's symbols, filtered by the text after `@` and
/// grouped by kind, with a selection that previews its line in the editor. Pure of AppKit; Quick
/// Open's view shows it while the query starts with `@`.
@MainActor final class LeoSymbolNavigator: ObservableObject {
    enum Item: Equatable {
        case header(String)
        case symbol(LeoSymbolFilter.Item)

        var isSelectable: Bool {
            if case .symbol = self { return true }
            return false
        }
    }

    static let tooLargeMessage = "This file is too large to list its symbols"
    static let headerSuffix = " · tree-sitter"

    /// Group headers and symbols, flat; the selection indexes into it and never rests on a header.
    @Published private(set) var items: [Item] = []
    @Published private(set) var selectedIndex = 0
    /// "<file> · tree-sitter", the panel's tag; empty before a file is known.
    @Published private(set) var header = ""
    /// Why the list is empty, when it is.
    @Published private(set) var message: String?
    @Published private(set) var isLoading = false

    private let environment: LeoSymbolEnvironment
    private var session: LeoSymbolSession?
    private var filter = ""
    /// A preview is up on `session`'s tab: ending it is owed.
    private var isPreviewing = false
    private var isActive = false
    /// Bumped by every `begin` and `end`: a session that loads after either is dropped.
    private var generation = 0
    private var loadTask: Task<Void, Never>?

    init(environment: LeoSymbolEnvironment) {
        self.environment = environment
    }

    var isShowing: Bool { isActive }

    var selectedSymbol: LeoSymbolFilter.Item? {
        guard items.indices.contains(selectedIndex), case .symbol(let item) = items[selectedIndex] else { return nil }
        return item
    }

    /// Starts listing the open file's symbols, filtered by `filter`: the navigator is showing from
    /// now on, and the list lands when `settled()` returns.
    func begin(filter: String) {
        generation += 1
        let token = generation
        isActive = true
        self.filter = filter
        isLoading = true
        message = nil
        loadTask = Task { [environment] in
            let loaded = await environment.session()
            guard token == generation else { return }
            isLoading = false
            session = loaded
            guard let loaded else {
                header = ""
                message = "Open a file to go to a symbol in it"
                items = []
                return
            }
            header = loaded.fileName + Self.headerSuffix
            rebuild()
        }
    }

    /// Waits for the symbols `begin` is loading (a no-op once they have).
    func settled() async {
        await loadTask?.value
    }

    func setFilter(_ text: String) {
        guard isActive, text != filter else { return }
        filter = text
        rebuild()
    }

    func moveSelection(by delta: Int) {
        guard isActive, !items.isEmpty else { return }
        let step = delta < 0 ? -1 : 1
        var index = selectedIndex
        for _ in 0..<abs(delta) {
            var next = index + step
            while items.indices.contains(next), !items[next].isSelectable { next += step }
            guard items.indices.contains(next) else { break }
            index = next
        }
        select(index)
    }

    /// A click on a row.
    func select(_ index: Int) {
        guard isActive, items.indices.contains(index), items[index].isSelectable else { return }
        selectedIndex = index
        syncPreview()
    }

    /// ↩: ends the preview, then puts the caret on the selected symbol. Nothing selected, or a
    /// jump that fails, leaves the panel up (the error comes back for it to show).
    func accept() async throws -> Bool {
        await settled()
        guard isActive, let session, let symbol = selectedSymbol else { return false }
        // The jump reveals; a preview still pending would scroll over it.
        endPreview(restoringScroll: false)
        generation += 1
        isActive = false
        do {
            try await session.jump(symbol.entry.line + 1)
        } catch {
            isActive = true
            throw error
        }
        return true
    }

    /// The panel is leaving (Esc, a click away, ⌫ out of `@`): the band goes and the scroll
    /// returns to where it was, unless a jump already took the preview. Safe to call any time.
    func end(restoringScroll: Bool = true) {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        isActive = false
        isLoading = false
        endPreview(restoringScroll: restoringScroll)
        session = nil
        items = []
        selectedIndex = 0
        header = ""
        message = nil
        filter = ""
    }

    // MARK: - Private

    private func rebuild() {
        let sections = LeoSymbolFilter.sections(session?.entries ?? [], query: filter)
        items = sections.flatMap { [Item.header($0.title)] + $0.items.map(Item.symbol) }
        selectedIndex = items.firstIndex(where: \.isSelectable) ?? 0
        message = emptyMessage(hasSections: !sections.isEmpty)
        syncPreview()
    }

    private func emptyMessage(hasSections: Bool) -> String? {
        guard !hasSections, let session else { return nil }
        if session.entries.isEmpty {
            return session.isTooLarge ? Self.tooLargeMessage : "No symbols for \(session.language)"
        }
        return "No matching symbols"
    }

    /// The selected symbol's line is shown; with none selected, the editor goes back.
    private func syncPreview() {
        guard let session else { return }
        if let symbol = selectedSymbol {
            session.preview(symbol.entry.line + 1)
            isPreviewing = true
        } else {
            endPreview(restoringScroll: true)
        }
    }

    private func endPreview(restoringScroll: Bool) {
        guard isPreviewing, let session else { return }
        isPreviewing = false
        session.endPreview(restoringScroll)
    }
}
