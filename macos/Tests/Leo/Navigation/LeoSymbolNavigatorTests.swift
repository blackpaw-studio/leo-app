import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Go to Symbol's model (spec 03b) against a recording session: what the list shows for a file,
/// and what each key does to the editor.
@MainActor
struct LeoSymbolNavigatorTests {
    private static let entries: [LeoJumpBar.OutlineEntry] = [
        .init(name: "Tabs", kind: "class", line: 2, signature: "final class Tabs {"),
        .init(name: "closed", kind: "property", line: 8, container: "Tabs", signature: "var closed = 1"),
        .init(name: "close", kind: "method", line: 32, container: "Tabs", signature: "func close(_ id: ID) {"),
        .init(name: "reopen", kind: "method", line: 42, container: "Tabs", signature: "func reopen() -> Bool {"),
    ]

    /// What the editor was asked, in order.
    @MainActor private final class Recorder {
        var calls: [String] = []
        var jumpError: (any Error)?
    }

    private func session(
        _ recorder: Recorder, entries: [LeoJumpBar.OutlineEntry] = LeoSymbolNavigatorTests.entries, language: String = "Swift"
    ) -> LeoSymbolSession {
        LeoSymbolSession(
            fileName: "Tabs.swift", language: language, entries: entries,
            preview: { recorder.calls.append("preview \($0)") },
            endPreview: { recorder.calls.append("end restoring=\($0)") },
            jump: { line in
                recorder.calls.append("jump \(line)")
                if let error = recorder.jumpError { throw error }
            })
    }

    private func navigator(
        _ recorder: Recorder, entries: [LeoJumpBar.OutlineEntry] = LeoSymbolNavigatorTests.entries, language: String = "Swift",
        isTooLarge: Bool = false
    ) -> LeoSymbolNavigator {
        var loaded = session(recorder, entries: entries, language: language)
        loaded.isTooLarge = isTooLarge
        return LeoSymbolNavigator(environment: LeoSymbolEnvironment(session: { loaded }))
    }

    private func started(_ navigator: LeoSymbolNavigator, filter: String = "") async -> LeoSymbolNavigator {
        navigator.begin(filter: filter)
        await navigator.settled()
        return navigator
    }

    private func headers(_ navigator: LeoSymbolNavigator) -> [String] {
        navigator.items.compactMap { if case .header(let title) = $0 { title } else { nil } }
    }

    private func symbolNames(_ navigator: LeoSymbolNavigator) -> [String] {
        navigator.items.compactMap { if case .symbol(let item) = $0 { item.entry.name } else { nil } }
    }

    @Test func groupsByKindWithBadges() async {
        let list = await started(navigator(Recorder()))

        #expect(headers(list) == ["Types", "Methods", "Properties"])
        #expect(symbolNames(list) == ["Tabs", "close", "reopen", "closed"])
        #expect(list.header == "Tabs.swift · tree-sitter")
        let badges = list.items.compactMap { item -> String? in
            guard case .symbol(let symbol) = item else { return nil }
            return LeoSymbolKind.from(captureKind: symbol.entry.kind).badge
        }
        #expect(badges == ["C", "M", "M", "V"])
    }

    @Test func rowViewShowsTheBadgeAndTheDeclarationFromItsName() throws {
        let item = try #require(LeoSymbolFilter.sections(Self.entries, query: "close").first { $0.title == "Methods" }?.items.first)
        let row = LeoSymbolRowView(layout: .twoLine)

        row.show(item)

        #expect(row.shownBadge == "M")
        #expect(row.shownTitle == "close(_ id: ID)")
    }

    @Test func theFirstSymbolIsSelectedAndPreviewedAtOnce() async {
        let recorder = Recorder()
        let list = await started(navigator(recorder))

        #expect(list.selectedSymbol?.entry.name == "Tabs")
        #expect(recorder.calls == ["preview 3"], "symbol lines are 0-based, the editor's are 1-based")
    }

    @Test func arrowsPreviewEachSymbolSkippingHeaders() async {
        let recorder = Recorder()
        let list = await started(navigator(recorder))

        list.moveSelection(by: 1)
        list.moveSelection(by: 1)
        list.moveSelection(by: -1)

        #expect(recorder.calls == ["preview 3", "preview 33", "preview 43", "preview 33"])
        #expect(list.selectedSymbol?.entry.name == "close")
    }

    @Test func theSelectionStopsAtTheEnds() async {
        let recorder = Recorder()
        let list = await started(navigator(recorder))

        list.moveSelection(by: -1)
        list.moveSelection(by: 10)

        #expect(list.selectedSymbol?.entry.name == "closed")
    }

    @Test func escapeRestoresTheScrollOnTheTabThatWasPreviewed() async {
        let recorder = Recorder()
        let list = await started(navigator(recorder))
        list.moveSelection(by: 1)

        list.end(restoringScroll: true)

        #expect(recorder.calls.last == "end restoring=true")
        #expect(list.items.isEmpty)
        #expect(!list.isShowing)
    }

    @Test func endingWithNothingPreviewedSendsNothing() async {
        let recorder = Recorder()
        let list = await started(navigator(recorder, entries: []))

        list.end(restoringScroll: true)

        #expect(recorder.calls.isEmpty)
    }

    @Test func returnEndsThePreviewBeforeItJumps() async throws {
        let recorder = Recorder()
        let list = await started(navigator(recorder))
        list.moveSelection(by: 1)

        let jumped = try await list.accept()

        #expect(jumped)
        #expect(Array(recorder.calls.suffix(2)) == ["end restoring=false", "jump 33"])
    }

    @Test func nothingMovesTheEditorAfterAJump() async throws {
        let recorder = Recorder()
        let list = await started(navigator(recorder))
        _ = try await list.accept()
        let before = recorder.calls

        list.moveSelection(by: 1)
        list.setFilter("clo")
        list.end(restoringScroll: true)

        #expect(recorder.calls == before, "the jump took the preview; a later key or dismissal adds nothing")
    }

    @Test func aFailedJumpLeavesTheListUpForAnotherTry() async {
        struct Gone: Error {}
        let recorder = Recorder()
        recorder.jumpError = Gone()
        let list = await started(navigator(recorder))

        await #expect(throws: Gone.self) { try await list.accept() }
        list.moveSelection(by: 1)

        #expect(list.isShowing)
        #expect(recorder.calls.last == "preview 33")
    }

    @Test func typingFiltersAndPreviewsTheBestMatch() async {
        let recorder = Recorder()
        let list = await started(navigator(recorder))

        list.setFilter("reo")

        #expect(symbolNames(list) == ["reopen"])
        #expect(recorder.calls.last == "preview 43")
    }

    @Test func aFilterWithNoMatchBringsTheEditorBack() async {
        let recorder = Recorder()
        let list = await started(navigator(recorder))

        list.setFilter("zzz")

        #expect(list.items.isEmpty)
        #expect(list.message == "No matching symbols")
        #expect(recorder.calls.last == "end restoring=true")
    }

    @Test func noOutlineShowsMessage() async {
        let list = await started(navigator(Recorder(), entries: [], language: "JSON"))

        #expect(list.message == "No symbols for JSON")
        #expect(list.items.isEmpty)
    }

    @Test func aTooLargeFileSaysSoInsteadOfNoSymbols() async {
        let list = await started(navigator(Recorder(), entries: [], language: "Swift", isTooLarge: true))

        #expect(list.message == LeoSymbolNavigator.tooLargeMessage)
        #expect(!list.message!.contains("No symbols"))
    }

    @Test func noOpenFileShowsMessage() async {
        let list = LeoSymbolNavigator(environment: .none)

        list.begin(filter: "")
        await list.settled()

        #expect(list.message == "Open a file to go to a symbol in it")
    }

    @Test func aSessionThatLoadsAfterTheEndIsDropped() async {
        let recorder = Recorder()
        let loaded = session(recorder)
        var release: CheckedContinuation<Void, Never>?
        let list = LeoSymbolNavigator(environment: LeoSymbolEnvironment(session: {
            await withCheckedContinuation { release = $0 }
            return loaded
        }))
        list.begin(filter: "")
        await leoWaitUntil { release != nil }

        list.end(restoringScroll: true)
        release?.resume()
        await list.settled()

        #expect(list.items.isEmpty)
        #expect(recorder.calls.isEmpty, "a late session never previews")
    }
}

/// Quick Open's `@` mode around the navigator.
@MainActor
struct LeoQuickOpenSymbolModeTests {
    private final class Log { var calls: [String] = []; var finished = 0 }

    private func controller(_ log: Log) -> LeoQuickOpenController {
        let loaded = LeoSymbolSession(
            fileName: "a.py", language: "Python",
            entries: [.init(name: "run", kind: "function", line: 4), .init(name: "stop", kind: "function", line: 9)],
            preview: { log.calls.append("preview \($0)") }, endPreview: { log.calls.append("end \($0)") },
            jump: { log.calls.append("jump \($0)") })
        let cache = LeoQuickOpenFileCache(load: {
            LeoLoadedFileList(list: LeoFileList(paths: ["a.py", "b.py"], isTruncated: false), origin: .git)
        })
        let environment = LeoQuickOpenEnvironment(
            host: .local, root: "/w", workspaceName: "w", machineName: "Mac", recents: { [] }, openFiles: { [] },
            currentFile: { nil }, badges: { [:] }, isHostOffline: { false }, open: { _, _, _ in }, reveal: { _ in },
            symbols: LeoSymbolEnvironment(session: { loaded }))
        let controller = LeoQuickOpenController(environment: environment, cache: cache)
        controller.onFinish = { log.finished += 1 }
        return controller
    }

    @Test func anAtListsSymbolsAndBackspacingItReturnsToFilesRestoringTheScroll() async {
        let log = Log()
        let quickOpen = controller(log)
        await quickOpen.present()

        quickOpen.setQuery("@")
        await quickOpen.settled()
        #expect(quickOpen.isSymbolMode)
        #expect(quickOpen.symbols.selectedSymbol?.entry.name == "run")

        quickOpen.setQuery("")
        await quickOpen.settled()

        #expect(!quickOpen.isSymbolMode)
        #expect(log.calls.last == "end true")
        #expect(quickOpen.rows.map(\.path) == ["a.py", "b.py"])
    }

    @Test func aQueryRetypedBeforeTheSymbolsLoadedNeverShowsThem() async {
        let log = Log()
        let quickOpen = controller(log)

        quickOpen.setQuery("@")
        quickOpen.setQuery("")
        await quickOpen.settled()

        #expect(!quickOpen.symbols.isShowing)
        #expect(log.calls.isEmpty)
    }

    @Test func returnJumpsAndFinishesThePanel() async {
        let log = Log()
        let quickOpen = controller(log)
        quickOpen.setQuery("@st")
        await quickOpen.settled()

        await quickOpen.accept(.editor)

        #expect(log.calls.suffix(2) == ["end false", "jump 10"])
        #expect(log.finished == 1)
    }

    @Test func optionAndCommandReturnDoNothingInSymbolMode() async {
        let log = Log()
        let quickOpen = controller(log)
        quickOpen.setQuery("@")
        await quickOpen.settled()

        await quickOpen.accept(.side)
        await quickOpen.accept(.reveal)

        #expect(!log.calls.contains { $0.hasPrefix("jump") })
        #expect(log.finished == 0)
    }

    @Test func cancellingRestoresTheScroll() async {
        let log = Log()
        let quickOpen = controller(log)
        quickOpen.setQuery("@")
        await quickOpen.settled()

        quickOpen.cancelSymbols()

        #expect(log.calls.last == "end true")
    }
}
