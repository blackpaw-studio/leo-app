import AppKit
import LeoSyntax
import os

/// Picks and drives the highlighter for one buffer, for every view of it:
/// - tree-sitter (Neon's incremental parse) when a grammar is bundled and the
///   text is at most `treeSitterLimit`;
/// - the regex highlighter when it is at most `LeoEditorTextView.highlightLimit`
///   (and always as the fallback if tree-sitter fails: one log line per load);
/// - nothing (plain text) beyond that.
///
/// Colours go to the buffer's span model through its sink, and every view
/// displays them: the text storage never carries one, so highlighting is never
/// an edit. Each view's viewport (padded) is kept coloured.
@MainActor
final class LeoEditorHighlighting {
    enum Engine: Equatable {
        case treeSitter, regex, plain
    }

    /// Builds the tree-sitter parse for a document; nil when it can't (a
    /// missing or broken grammar). A seam for tests.
    typealias DocumentFactory = (
        _ language: LeoSyntaxLanguage, _ fileExtension: String?,
        _ content: @escaping @MainActor () -> String, _ length: @escaping @MainActor () -> Int,
        _ onInvalidate: @escaping @MainActor (IndexSet) -> Void
    ) -> LeoTreeSitterDocument?

    /// Beyond this, no tree-sitter parse (the regex highlighter, or nothing).
    static let treeSitterLimit = 5_000_000
    /// How much text beyond the viewport is kept coloured, so a scroll
    /// doesn't show stale colour for a frame.
    static let viewportPadding = 20_000
    /// How long one highlight query may take before tree-sitter is given up on.
    static let defaultQueryBudget = Duration.seconds(5)

    static let defaultFactory: DocumentFactory = { language, fileExtension, content, length, onInvalidate in
        LeoTreeSitterDocument(language: language, fileExtension: fileExtension, content: content, length: length, onInvalidate: onInvalidate)
    }

    private static let logger = Logger(subsystem: "studio.blackpaw.leo", category: "editor-highlighting")

    var makeDocument: DocumentFactory = LeoEditorHighlighting.defaultFactory
    var log: (String) -> Void = { LeoEditorHighlighting.logger.error("\($0, privacy: .public)") }
    var queryBudget = LeoEditorHighlighting.defaultQueryBudget
    /// The clock the budget runs on, and how a pending query is awaited:
    /// seams for tests (a clock that has run out, a query that never answers).
    var sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var readyHighlights: @MainActor (LeoTreeSitterDocument, NSRange) throws -> [LeoTreeSitterDocument.Highlight]? = { document, range in
        try document.highlightsIfReady(in: range)
    }
    /// Whether a language's grammar is compiled already, and how to compile
    /// it: off the main thread (the first load of a grammar takes about a second).
    var isGrammarReady: (LeoSyntaxLanguage, String?) -> Bool = { LeoTreeSitterLanguages.isLoaded($0, fileExtension: $1) }
    var loadGrammar: @MainActor (LeoSyntaxLanguage, String?) async -> Void = { language, fileExtension in
        await Task.detached(priority: .userInitiated) {
            LeoTreeSitterLanguages.warm(language, fileExtension: fileExtension)
        }.value
    }
    var waitForHighlights: @MainActor (LeoTreeSitterDocument, NSRange) async throws -> [LeoTreeSitterDocument.Highlight] = { document, range in
        try await document.highlights(in: range)
    }

    private(set) var engine = Engine.plain
    private weak var buffer: LeoEditorBuffer?
    private var document: LeoTreeSitterDocument?
    /// Bumps on every edit and load: a highlight fetched before it is stale.
    private var generation = 0
    /// Where edits landed since the last regex pass.
    private var pendingRegexRange: NSRange?
    /// The windows the last pass painted, one per run of overlapping viewports.
    private(set) var paintedRanges: [NSRange] = []
    /// The language of the last `reload`.
    private var loadedLanguage: LeoEditorLanguage?
    private var paintTask: Task<Void, Never>?
    /// Compiling the grammar of the language being loaded.
    private var grammarTask: Task<Void, Never>?
    private var needsAnotherPaint = false
    private(set) var loggedFallback = false

    init(buffer: LeoEditorBuffer) {
        self.buffer = buffer
    }

    /// Everything the last pass painted, as one range (nil before any).
    var paintedRange: NSRange? {
        guard let first = paintedRanges.first, let last = paintedRanges.last else { return nil }
        return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
    }

    // MARK: - Symbols (jump bar, outline)

    /// Posted (object: the buffer) once a tree-sitter document is open for it.
    static let documentOpened = Notification.Name("LeoEditorHighlightingDocumentOpened")

    /// Parsing for symbols reads the whole text, so past this a file lists none.
    static let symbolsLimit = 1_000_000

    /// The file's declarations (parsed off the main actor, once per revision); empty when
    /// tree-sitter isn't colouring it or it is big, nil when an edit overtook the parse.
    /// Runs when the text has been snapshotted for a parse, before it lands: lets a test edit mid-parse.
    var onOutlineSnapshot: (@MainActor () -> Void)?

    /// The file has a grammar but is past `symbolsLimit`: it lists no symbols, and that is why.
    var isTooLargeForSymbols: Bool {
        guard (buffer?.textStorage.length ?? 0) > Self.symbolsLimit, let language = loadedLanguage else { return false }
        return LeoSyntaxLanguage(rawValue: language.rawValue) != nil
    }

    func outline() async -> LeoTreeSitterDocument.Outline? {
        // The grammar may still be compiling (the first load of one takes about a second): the
        // document that parses comes when it is done, so wait for it rather than answer "none".
        while let compiling = grammarTask { await compiling.value }
        guard engine == .treeSitter, (buffer?.textStorage.length ?? 0) <= Self.symbolsLimit, let document else { return .empty }
        document.didSnapshot = onOutlineSnapshot
        return await document.outline()
    }

    /// The fold ranges of the whole text (parsed off the main actor, cached
    /// per revision); nil when tree-sitter isn't parsing it.
    func foldResult() async -> LeoTreeSitterDocument.FoldResult? {
        // As for the outline: a grammar still compiling brings the document that parses.
        while let compiling = grammarTask { await compiling.value }
        guard engine == .treeSitter, let document else { return nil }
        return await document.foldResult(in: nil)
    }

    // MARK: - Events from the buffer and its views

    /// A whole new text is in the view (opened, reloaded, or reverted).
    func reload(language: LeoEditorLanguage, fileExtension: String?) {
        guard let buffer else { return }
        grammarTask?.cancel()
        grammarTask = nil
        let previousLanguage = loadedLanguage
        loadedLanguage = language
        generation += 1
        pendingRegexRange = nil
        paintedRanges = []
        document = nil
        loggedFallback = false
        let length = buffer.textStorage.length
        engine = .plain
        if language != .plainText {
            if length <= Self.treeSitterLimit, let syntax = LeoSyntaxLanguage(rawValue: language.rawValue) {
                if isGrammarReady(syntax, fileExtension) {
                    openDocument(syntax, language: language, fileExtension: fileExtension, buffer: buffer)
                } else {
                    // Regex colours it meanwhile; this reloads once the grammar is ready.
                    awaitGrammar(syntax, language: language, fileExtension: fileExtension)
                }
            }
            if engine != .treeSitter { engine = length <= LeoEditorTextView.highlightLimit ? .regex : .plain }
        }
        switch engine {
        case .treeSitter:
            // The parse starts from the text as one big insertion.
            document?.didChange(in: NSRange(location: 0, length: 0), delta: length)
            // The colours stay until the first paint replaces them (no flash of
            // plain text); another language's would be wrong, so those go.
            if previousLanguage != language { clearAll() }
            scheduleRepaint()
        case .regex:
            paintRegex(range: nil)
        case .plain:
            clearAll()
        }
    }

    private func openDocument(_ syntax: LeoSyntaxLanguage, language: LeoEditorLanguage, fileExtension: String?, buffer: LeoEditorBuffer) {
        let content: @MainActor () -> String = { [weak buffer] in buffer?.text ?? "" }
        let documentLength: @MainActor () -> Int = { [weak buffer] in buffer?.textStorage.length ?? 0 }
        document = makeDocument(syntax, fileExtension, content, documentLength) { [weak self] set in self?.invalidated(set) }
        if document != nil {
            engine = .treeSitter
            // The jump bar and outline can list symbols now.
            DispatchQueue.main.async { NotificationCenter.default.post(name: Self.documentOpened, object: buffer) }
        } else {
            logFallbackOnce(because: "no usable grammar for \(language.displayName)")
        }
    }

    /// Compiles `syntax`'s grammar off the main thread, then loads again.
    private func awaitGrammar(_ syntax: LeoSyntaxLanguage, language: LeoEditorLanguage, fileExtension: String?) {
        // A newer load cancels this one; an edit meanwhile doesn't matter,
        // `reload` starts the parse from the text as it is then.
        grammarTask = Task { @MainActor [weak self] in
            guard let load = self?.loadGrammar else { return }
            await load(syntax, fileExtension)
            guard let self, !Task.isCancelled else { return }
            grammarTask = nil
            reload(language: language, fileExtension: fileExtension)
        }
    }

    /// The text storage edited characters.
    func textEdited(_ edit: LeoTextEditObserver.Edit) {
        generation += 1
        pendingRegexRange = pendingRegexRange.map { NSUnionRange($0, edit.range) } ?? edit.range
        document?.didChange(in: NSRange(location: edit.range.location, length: edit.range.length - edit.delta), delta: edit.delta)
    }

    /// Re-highlights after a user edit has landed.
    func highlightEdits() {
        guard let buffer, let edited = pendingRegexRange else { return }
        pendingRegexRange = nil
        switch engine {
        case .plain: break
        case .treeSitter: scheduleRepaint()
        case .regex:
            let length = buffer.textStorage.length
            guard length <= LeoEditorTextView.fullHighlightLimit else {
                let clamped = NSIntersectionRange(edited, NSRange(location: 0, length: length))
                return paintRegex(range: buffer.textStorage.mutableString.paragraphRange(for: clamped))
            }
            paintRegex(range: nil)
        }
    }

    /// Colours everything again from scratch (a composition held a pass back).
    func repaintAll() {
        switch engine {
        case .plain: break
        case .treeSitter:
            paintedRanges = []
            scheduleRepaint()
        case .regex: paintRegex(range: nil)
        }
    }

    /// A viewport moved or resized: colour what is newly in view.
    func viewportMayHaveChanged() {
        guard engine == .treeSitter, let buffer else { return }
        let uncovered = buffer.viewportCharacterRanges.contains { visible in
            !paintedRanges.contains { NSIntersectionRange($0, visible) == visible }
        }
        if uncovered { scheduleRepaint() }
    }

    /// Ranges a view of another text needs coloured (the inline diff shows this
    /// text's lines inside its own), kept coloured like a viewport until replaced.
    private(set) var requestedRanges: [NSRange] = []

    /// Asks for `ranges` to be coloured, besides the views' viewports; an empty
    /// list withdraws the request. Colour that lands is announced as any other.
    func request(_ ranges: [NSRange]) {
        guard let buffer else { return }
        let whole = NSRange(location: 0, length: buffer.textStorage.length)
        let clamped = ranges.map { NSIntersectionRange($0, whole) }.filter { $0.length > 0 }
        guard clamped != requestedRanges else { return }
        requestedRanges = clamped
        // Before a document is open, the first pass takes the request along; regex colours it all.
        guard engine == .treeSitter else { return }
        let uncovered = clamped.contains { wanted in !paintedRanges.contains { NSIntersectionRange($0, wanted) == wanted } }
        if uncovered { scheduleRepaint() }
    }

    /// Waits for the colouring in flight to land (tests).
    func settled() async {
        while let task = grammarTask ?? paintTask { await task.value }
    }

    // MARK: - Fallback

    private func logFallbackOnce(because reason: String) {
        guard !loggedFallback else { return }
        loggedFallback = true
        log("tree-sitter highlighting failed (\(reason)); using the regex highlighter")
    }

    /// Gives up on tree-sitter for this document (a failed or too slow
    /// query): the regex highlighter takes over, one log line per load.
    func fallBackToRegex(because reason: String) {
        guard engine == .treeSitter, let buffer else { return }
        logFallbackOnce(because: reason)
        document = nil
        engine = buffer.textStorage.length <= LeoEditorTextView.highlightLimit ? .regex : .plain
        if engine == .regex { paintRegex(range: nil) } else { clearAll() }
    }

    // MARK: - Painting

    private func clearAll() {
        guard let buffer else { return }
        let sink = buffer.highlightSink
        let whole = NSRange(location: 0, length: buffer.textStorage.length)
        sink.reset(whole)
        sink.commit(whole)
    }

    private func paintRegex(range: NSRange?) {
        guard let buffer else { return }
        let whole = NSRange(location: 0, length: buffer.textStorage.length)
        LeoSyntaxHighlighter.apply(to: buffer.highlightSink, text: buffer.text, language: buffer.language, in: range ?? whole)
    }

    private func invalidated(_ set: IndexSet) {
        guard engine == .treeSitter, paddedVisibleRanges().contains(where: { set.intersects(integersIn: Range($0)!) }) else { return }
        scheduleRepaint()
    }

    private func scheduleRepaint() {
        guard paintTask == nil else {
            needsAnotherPaint = true
            return
        }
        paintTask = Task { @MainActor [weak self] in
            // One turn of the run loop, so an edit's own events coalesce.
            await Task.yield()
            while let self {
                needsAnotherPaint = false
                await paint()
                if !needsAnotherPaint { break }
            }
            self?.paintTask = nil
        }
    }

    /// Each view's viewport, padded and clamped, overlapping ones merged
    /// (sorted). Before any view has laid out, the start of the text.
    private func paddedVisibleRanges() -> [NSRange] {
        guard let buffer else { return [] }
        let length = buffer.textStorage.length
        let viewports = buffer.viewportCharacterRanges
        let visible = (viewports.isEmpty ? [NSRange(location: 0, length: min(length, Self.viewportPadding))] : viewports) + requestedRanges
        let padded = visible.map { range -> NSRange in
            let lower = max(0, range.location - Self.viewportPadding)
            let upper = min(length, NSMaxRange(range) + Self.viewportPadding)
            return NSRange(location: lower, length: max(0, upper - lower))
        }.filter { $0.length > 0 }.sorted { $0.location < $1.location }
        return padded.reduce(into: []) { merged, range in
            if let last = merged.last, range.location <= NSMaxRange(last) {
                merged[merged.count - 1] = NSUnionRange(last, range)
            } else {
                merged.append(range)
            }
        }
    }

    private func paint() async {
        guard let buffer, let document else { return }
        let windows = paddedVisibleRanges()
        guard !windows.isEmpty else { return }
        let startedAt = generation
        let length = buffer.textStorage.length
        // Lines over the long-line limit stay plain, as for the regex
        // highlighter: the query is only asked about the runs between them.
        var collected: [(window: NSRange, highlights: [(segment: NSRange, highlights: [LeoTreeSitterDocument.Highlight])])] = []
        do {
            for window in windows {
                let segments = LeoSyntaxHighlighter.highlightableRanges(
                    in: buffer.textStorage.mutableString, range: NSIntersectionRange(window, NSRange(location: 0, length: length))
                )
                var found: [(segment: NSRange, highlights: [LeoTreeSitterDocument.Highlight])] = []
                for segment in segments {
                    found.append((segment, try await fetch(from: document, in: segment)))
                }
                collected.append((window, found))
            }
        } catch {
            return fallBackToRegex(because: String(describing: error))
        }
        // An edit landed meanwhile: its own repaint is queued.
        guard startedAt == generation, self.document === document else {
            needsAnotherPaint = true
            return
        }
        let sink = buffer.highlightSink
        for (window, found) in collected {
            sink.reset(window)
            for (segment, highlights) in found {
                for highlight in highlights {
                    let clamped = NSIntersectionRange(highlight.range, segment)
                    guard clamped.length > 0 else { continue }
                    if let token = highlight.token { sink.paint(clamped, token: token) } else { sink.reset(clamped) }
                }
            }
            sink.commit(window)
        }
        // Colour is kept for the painted windows only, so scrolling through a
        // big file doesn't pile spans up (every edit walks them all). What was
        // pruned is off screen; scrolling back repaints it.
        buffer.syntaxDecorator.prune(keeping: windows)
        paintedRanges = windows
    }

    /// The highlights, from the parse if it is current, else once it is;
    /// a query slower than `queryBudget` counts as a failure.
    ///
    /// The query and the clock race as separate tasks and the first to finish
    /// resumes the caller: Neon's query does not check for cancellation, so
    /// awaiting it inside a task group would wait out a hung query.
    private func fetch(from document: LeoTreeSitterDocument, in range: NSRange) async throws -> [LeoTreeSitterDocument.Highlight] {
        if let ready = try readyHighlights(document, range) { return ready }
        let budget = queryBudget
        let wait = waitForHighlights
        let sleep = sleep
        return try await withCheckedThrowingContinuation { continuation in
            let race = LeoQueryRace(continuation)
            let query = Task { @MainActor in
                do { race.finish(.success(try await wait(document, range))) } catch { race.finish(.failure(error)) }
            }
            let timer = Task { @MainActor in
                try? await sleep(budget)
                guard !Task.isCancelled else { return }
                race.finish(.failure(LeoHighlightingError.timedOut))
            }
            race.onFinish = {
                query.cancel()
                timer.cancel()
            }
        }
    }
}

/// Resumes a continuation once, with whichever of two racing tasks finishes first.
@MainActor
private final class LeoQueryRace {
    private var continuation: CheckedContinuation<[LeoTreeSitterDocument.Highlight], Error>?
    var onFinish: (() -> Void)?

    init(_ continuation: CheckedContinuation<[LeoTreeSitterDocument.Highlight], Error>) {
        self.continuation = continuation
    }

    func finish(_ result: Result<[LeoTreeSitterDocument.Highlight], Error>) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
        onFinish?()
    }
}

enum LeoHighlightingError: Error {
    case timedOut, noResult
}
