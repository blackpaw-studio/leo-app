import AppKit
import Combine
import LeoKit

/// One file's inline diff (05b): the removed and added lines in one read-only
/// view, among the unchanged ones, with a gutter of two number columns (old,
/// new). It shows what the side-by-side view works out, with the same hunk
/// headers and "Show N unchanged lines" rows, and is hosted in its body: the
/// file header, loading and refreshing stay with `LeoDiffViewController`,
/// which calls `show(_:)` after every layout.
@MainActor
final class LeoInlineDiffViewController: NSViewController {
    /// What the inline diff is drawn from: the side-by-side view's hunks and options.
    struct Input {
        var path: String
        var hunks: [LeoHunk]
        var oldText: String
        var newText: String
        var options: LeoSideBySideLayout.Options
        /// The parsed versions, for naming each hunk's declaration.
        var oldBuffer: LeoEditorBuffer
        var newBuffer: LeoEditorBuffer
    }

    /// What the inline diff asks of its host.
    struct Host {
        var expandRegion: (Int) -> Void
        var makeOrigins: ([LeoHunk]) -> LeoDiffOrigins?
        /// The views of the comments below lines, made over the inline layer's own header layer.
        var makeCommentOverlays: ((NSView) -> LeoCommentOverlays?)?
        /// A click on a line number: a comment box on that line of that version.
        var openComment: (LeoReviewComment.Side, Int) -> Void = { _, _ in }
    }

    /// A header this far below the top of the view still counts as at it.
    static let currentHunkSlack: CGFloat = 8

    private let host: Host
    private let headerHeight: CGFloat
    private(set) var document: LeoInlineDiffDocument?
    private(set) var side: LeoDiffSide?
    let oldNumbers = LeoInlineNumberLane(column: .old)
    let newNumbers = LeoInlineNumberLane(column: .new)
    private let headerLayer = LeoDiffHeaderLayer()
    private var headerLayerBottom: NSLayoutConstraint?
    private var headerViews: [LeoDiffHunkHeaderView] = []
    private var regionRows: [(region: LeoInlineDiffDocument.Region, view: LeoDiffRegionRowView)] = []
    private var origins: LeoDiffOrigins?
    private lazy var commentOverlays = host.makeCommentOverlays?(headerLayer)
    private var commentItems = LeoCommentItems()
    private var symbolsTask: Task<Void, Never>?
    private var hunks: [LeoHunk] = []
    private var longestLine = 0
    private let syntax = LeoInlineSyntaxDecorator()
    private var highlightSubscriptions: Set<AnyCancellable> = []
    private var scrollObservation: NSObjectProtocol?
    /// The versions' buffers, asked to colour what this view shows.
    private var sources: (old: LeoEditorBuffer, new: LeoEditorBuffer)?

    init(host: Host, headerHeight: CGFloat) {
        self.host = host
        self.headerHeight = headerHeight
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        headerLayer.clipsToBounds = true
        view = LeoInlineBodyView()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        sizeSide()
        positionHeaders()
    }

    /// Settles what is in flight (blame, symbols), for tests to wait on.
    func settle() async {
        await origins?.settle()
        await symbolsTask?.value
    }

    // MARK: - Showing

    func show(_ input: Input) {
        _ = view
        let document = LeoInlineDiffDocument(hunks: input.hunks, oldText: input.oldText, newText: input.newText, options: input.options)
        let linesChanged = document.lines != self.document?.lines
        let textChanged = side == nil || document.text != self.document?.text
        self.document = document
        // The view is kept across edits (its scroll, selection and accessibility focus stay); only its text moves.
        if side == nil {
            install(document, input: input)
        } else if textChanged, let side {
            side.buffer.setText(document.text)
        }
        guard let side else { return }
        // Re-anchoring on the top line scrolls to its start: the horizontal offset is put back after.
        let clip = side.scrollView.contentView
        let scrollX = clip.bounds.minX
        defer { restoreScroll(x: scrollX) }
        syncSyntax(document, input: input, linesChanged: linesChanged || textChanged)
        configureNumbers(document)
        let tokens = Self.tokens(for: document)
        side.show(document.projection, styles: document.styles, tokens: tokens)
        longestLine = LeoDiffTokens.longestLine(document.text)
        if hunks != input.hunks || headerViews.count != input.hunks.count { rebuildHeaders(input) }
        rebuildRegionRows(document.regions.filter(\.isCollapsed))
        sizeSide()
        positionHeaders()
    }

    private func restoreScroll(x: CGFloat) {
        guard let side else { return }
        let clip = side.scrollView.contentView
        guard clip.bounds.minX != x else { return }
        side.scroll(to: NSPoint(x: x, y: clip.bounds.minY))
    }

    /// Lets go of the shown file (the host shows something else).
    func clear() {
        tearDown()
        // Hidden, the view draws no boxes (and can't take the caret): they are made again on return.
        commentItems = LeoCommentItems()
        commentOverlays?.update(commentItems)
        document = nil
        hunks = []
    }

    private func install(_ document: LeoInlineDiffDocument, input: Input) {
        tearDown()
        // Plain text: the colours are the versions' own (`syntax`), never a parse of this text.
        let buffer = LeoEditorBuffer(text: document.text)
        syntax.lineIndex = { [weak buffer] in buffer?.lineIndex ?? LeoLineIndex("") }
        let side = LeoDiffSide(side: .new, buffer: buffer, isEditable: false, numberLanes: [oldNumbers, newNumbers], syntaxDecorator: syntax)
        side.textView.setAccessibilityLabel("Inline diff")
        side.stack.exposesPills = false
        side.stack.onRevealHidden = { [weak self] request in self?.reveal(request.hidden) }
        side.stack.onOverlaysLaidOut = { [weak self] in
            self?.positionHeaders()
            self?.requestHighlights()
        }
        self.side = side
        side.container.onGutterClick = { [weak self] point in self?.gutterClicked(at: point) }
        let clip = side.scrollView.contentView
        clip.postsBoundsChangedNotifications = true
        scrollObservation = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.requestHighlights() } }
        for container in [side.container, headerLayer] {
            container.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(container)
        }
        let bottom = headerLayer.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        headerLayerBottom = bottom
        NSLayoutConstraint.activate([
            side.container.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            side.container.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            side.container.topAnchor.constraint(equalTo: view.topAnchor),
            side.container.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            headerLayer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerLayer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            headerLayer.topAnchor.constraint(equalTo: view.topAnchor),
            bottom,
        ])
        view.layoutSubtreeIfNeeded()
    }

    private func tearDown() {
        symbolsTask?.cancel()
        symbolsTask = nil
        highlightSubscriptions = []
        scrollObservation.map(NotificationCenter.default.removeObserver)
        scrollObservation = nil
        sources?.old.highlighting.request([])
        sources?.new.highlighting.request([])
        sources = nil
        origins?.cancel()
        origins = nil
        headerViews.forEach { $0.removeFromSuperview() }
        headerViews = []
        regionRows.forEach { $0.view.removeFromSuperview() }
        regionRows = []
        side?.close()
        side = nil
        headerLayer.removeFromSuperview()
    }

    /// Colours from the two versions; a pass of theirs repaints the lines it covers.
    private func syncSyntax(_ document: LeoInlineDiffDocument, input: Input, linesChanged: Bool) {
        syntax.set(lines: document.lines, old: input.oldBuffer, new: input.newBuffer)
        sources = (input.oldBuffer, input.newBuffer)
        guard let side else { return }
        if linesChanged { side.stack.refresh(NSRange(location: 0, length: side.buffer.textStorage.length)) }
        highlightSubscriptions = []
        requestHighlights()
        for (version, buffer) in [(LeoSideBySideLayout.Side.old, input.oldBuffer), (.new, input.newBuffer)] {
            buffer.highlightChanges.sink { [weak self] range in self?.sourceHighlightsChanged(range, in: buffer, version: version) }
                .store(in: &highlightSubscriptions)
        }
    }

    /// The versions' lines in view, as the source ranges each buffer is asked to colour: this
    /// view's own lines aren't parsed, and the side-by-side views that would have asked may
    /// never be laid out.
    private func requestHighlights() {
        guard let side, let sources, let visible = side.viewportLines else { return }
        let lines = syntax.lines
        let shown = visible.clamped(to: 0...max(lines.count - 1, 0)).filter { lines.indices.contains($0) }
        func range(_ numbers: [Int], in buffer: LeoEditorBuffer) -> [NSRange] {
            guard let low = numbers.min(), let high = numbers.max(),
                  let start = buffer.lineIndex.range(ofLine: low - 1), let end = buffer.lineIndex.range(ofLine: high - 1) else { return [] }
            return [NSRange(location: start.lowerBound, length: end.upperBound - start.lowerBound)]
        }
        sources.old.highlighting.request(range(shown.compactMap { lines[$0].kind == .removed ? lines[$0].oldNumber : nil }, in: sources.old))
        sources.new.highlighting.request(range(shown.compactMap { lines[$0].kind == .removed ? nil : lines[$0].newNumber }, in: sources.new))
    }

    private func sourceHighlightsChanged(_ range: NSRange, in buffer: LeoEditorBuffer, version: LeoSideBySideLayout.Side) {
        guard let side else { return }
        let index = buffer.lineIndex
        let first = index.line(at: range.location)
        let last = index.line(at: max(range.upperBound - 1, range.location))
        let shown = syntax.inlineLines(ofSourceLines: first...max(first, last), in: version)
        guard let low = shown.min(), let high = shown.max(),
              let start = side.buffer.lineIndex.range(ofLine: low), let end = side.buffer.lineIndex.range(ofLine: high) else { return }
        side.stack.refresh(NSRange(location: start.lowerBound, length: end.upperBound - start.lowerBound))
    }

    /// The colour a character of the displayed text is drawn in (nil: the plain colour).
    func foregroundColor(ofLine line: Int, column: Int) -> NSColor? {
        syntax.color(ofLine: line, column: column)
    }

    private func configureNumbers(_ document: LeoInlineDiffDocument) {
        let lines = document.lines
        oldNumbers.number = { lines.indices.contains($0) ? lines[$0].oldNumber : nil }
        newNumbers.number = { lines.indices.contains($0) ? lines[$0].newNumber : nil }
        oldNumbers.maximum = lines.compactMap(\.oldNumber).max() ?? 1
        newNumbers.maximum = lines.compactMap(\.newNumber).max() ?? 1
        side?.displayNumber = { lines.indices.contains($0) ? (lines[$0].newNumber ?? lines[$0].oldNumber ?? $0 + 1) : $0 + 1 }
        side?.fillForLine = { lines.indices.contains($0) && lines[$0].kind == .removed ? LeoDiffColors.tokenFill(.old) : LeoDiffColors.tokenFill(.new) }
        // The columns' widths follow the numbers: the gutter takes the new width.
        side?.gutter.contentChanged()
    }

    /// Intra-line changes of each removed line and the added line it became.
    private static func tokens(for document: LeoInlineDiffDocument) -> [Int: LeoDiffLineTokens] {
        guard !document.pairs.isEmpty else { return [:] }
        let lines = document.text.components(separatedBy: "\n")
        var result: [Int: LeoDiffLineTokens] = [:]
        for pair in document.pairs where lines.indices.contains(pair.removed) && lines.indices.contains(pair.added) {
            let (old, new) = (withoutCR(lines[pair.removed]), withoutCR(lines[pair.added]))
            let ranges = LeoLineDiff.tokenChanges(from: old, to: new, maxChangedShare: LeoDiffTokens.maxChangedShare)
            if !ranges.old.isEmpty { result[pair.removed] = LeoDiffLineTokens(text: old, ranges: ranges.old) }
            if !ranges.new.isEmpty { result[pair.added] = LeoDiffLineTokens(text: new, ranges: ranges.new) }
        }
        return result
    }

    private static func withoutCR(_ line: String) -> String {
        line.utf16.last == 0x0D ? String(line.utf16.dropLast()) ?? line : line
    }

    // MARK: - Headers and rows

    private func rebuildHeaders(_ input: Input) {
        headerViews.forEach { $0.removeFromSuperview() }
        hunks = input.hunks
        installOrigins()
        headerViews = hunks.map { hunk in
            let header = LeoDiffHunkHeaderView(hunk: hunk)
            header.scrollTarget = side?.scrollView
            header.isHidden = true
            headerLayer.addSubview(header)
            return header
        }
        symbolsTask?.cancel()
        let hunks = hunks
        symbolsTask = Task { [weak self] in
            let symbols = await LeoDiffSymbols.symbolsSettled(for: hunks, old: input.oldBuffer, new: input.newBuffer)
            guard !Task.isCancelled, let symbols, let self, self.hunks == hunks else { return }
            for (header, symbol) in zip(headerViews, symbols) {
                if let symbol { header.setSymbol(symbol) } else { header.useGitSymbol() }
            }
        }
    }

    private func installOrigins() {
        origins?.cancel()
        let origins = host.makeOrigins(hunks)
        origins?.onChange = { [weak self] hunk in
            guard let self, headerViews.indices.contains(hunk) else { return }
            headerViews[hunk].setOrigin(self.origins?.chips[hunk])
        }
        self.origins = origins
    }

    /// HEAD or the index changed: the chips are worked out again, the diff is not.
    func refreshOrigins() {
        guard !headerViews.isEmpty else { return }
        installOrigins()
        headerViews.forEach { $0.setOrigin(nil) }
        positionHeaders()
    }

    private func rebuildRegionRows(_ regions: [LeoInlineDiffDocument.Region]) {
        guard regions != regionRows.map(\.region) else { return }
        regionRows.forEach { $0.view.removeFromSuperview() }
        regionRows = regions.map { region in
            let row = LeoDiffRegionRowView(regionID: region.id, label: region.placeholder)
            row.onExpand = { [host] in host.expandRegion(region.id) }
            row.scrollTarget = side?.scrollView
            row.isHidden = true
            headerLayer.addSubview(row)
            return (region, row)
        }
    }

    /// The user reached a placeholder row: its run opens.
    private func reveal(_ hidden: LeoTextProjection.HiddenRange) {
        guard let region = document?.regions.first(where: { $0.lines == hidden.lines }) else { return }
        host.expandRegion(region.id)
    }

    /// Frames each hunk header over its gap, and each Show row over its placeholder.
    private func positionHeaders() {
        guard let side else { return }
        positionComments(side)
        let width = headerLayer.bounds.width
        for (region, row) in regionRows {
            guard let placeholder = side.rowFrame(ofLine: region.lines.lowerBound, in: headerLayer) else {
                row.isHidden = true
                continue
            }
            let frame = NSRect(x: 0, y: placeholder.minY, width: width, height: placeholder.height)
            if row.frame != frame { row.frame = frame }
            row.isHidden = false
        }
        guard !headerViews.isEmpty else { return }
        let frames = side.gapFrames(in: headerLayer)
        let bounds = headerLayer.bounds
        for (index, header) in headerViews.enumerated() {
            guard let gap = frames[LeoSideBySideLayout.headerGapID(index)] else {
                header.isHidden = true
                continue
            }
            let frame = NSRect(x: 0, y: gap.minY, width: width, height: gap.height)
            if header.frame != frame { header.frame = frame }
            header.isHidden = false
            if frame.intersects(bounds) { origins?.headerBecameVisible(index) }
        }
    }

    // MARK: - Comments

    /// The cards and boxes below their lines (the outdated ones are listed above the diff, not here).
    func setComments(_ items: LeoCommentItems, focusing: UUID? = nil) {
        commentItems = items
        commentOverlays?.update(items, focusing: focusing)
        if let side { positionComments(side) }
    }

    private func positionComments(_ side: LeoDiffSide) {
        guard !commentItems.placed.isEmpty else { return }
        let gaps = side.gapFrames(in: headerLayer)
        let container = side.commentContainer(in: headerLayer)
        commentOverlays?.position { id in
            gaps[LeoSideBySideLayout.commentGapID(id.uuidString)].flatMap { LeoCommentOverlays.boxFrame(gap: $0, container: container) }
        }
    }

    /// A click on a line number: the line's version and number, as the diff numbers them.
    private func gutterClicked(at point: NSPoint) {
        guard let side, let document, let line = side.line(atContainerPoint: point), document.lines.indices.contains(line) else { return }
        let shown = document.lines[line]
        if shown.kind == .removed, let number = shown.oldNumber { return host.openComment(.old, number) }
        if let number = shown.newNumber { host.openComment(.new, number) }
    }

    func commentView(for id: UUID) -> NSView? { commentOverlays?.view(for: id) }

    /// The comment box that has the caret, if one does.
    var focusedCommentBoxID: UUID? { commentOverlays?.focusedBoxID }

    private func sizeSide() {
        guard let document, let side else { return }
        let hiddenRows = document.projection.hiddenRanges.reduce(0) { $0 + $1.lines.count - 1 }
        let rows = document.lines.count - hiddenRows
        let gaps = document.projection.gaps.reduce(0) { $0 + $1.height }
        let inset = side.textView.baseTextContainerInset.height
        let height = CGFloat(rows + 2) * side.lineHeight + gaps + 2 * inset
        let viewport = side.scrollView.contentSize
        let width = side.contentWidth(forLongestLine: longestLine)
        side.size(document: NSSize(width: max(width, viewport.width), height: max(height, viewport.height)))
        let scroller = side.horizontalScrollerHeight
        if let headerLayerBottom, headerLayerBottom.constant != -scroller { headerLayerBottom.constant = -scroller }
    }

    // MARK: - Hunk navigation

    private var visibleTop: CGFloat? { side?.scrollView.contentView.bounds.minY }

    /// The hunk whose header is at or above the top of the view (the first, before any).
    var currentHunk: Int? {
        guard let side, !hunks.isEmpty else { return nil }
        // Measured, not estimated: the header's real place below the top of the view.
        return (0..<hunks.count).last { index in
            guard let line = document?.hunkLines[safe: index], let offset = side.offsetFromTop(ofLine: line) else { return false }
            return offset - headerHeight <= Self.currentHunkSlack
        } ?? 0
    }

    func showNextHunk() {
        guard let top = visibleTop else { return }
        if let next = (0..<hunks.count).first(where: { estimatedHeaderTop($0) > top + 1 }) { showHunk(next) }
    }

    func showPreviousHunk() {
        guard let top = visibleTop else { return }
        if let previous = (0..<hunks.count).last(where: { estimatedHeaderTop($0) < top - 1 }) { showHunk(previous) }
    }

    /// Scrolls hunk `index`'s header to the top: its first line is laid out
    /// and scrolled to, a few rounds, as TextKit corrects the heights it
    /// estimated above it.
    func showHunk(_ index: Int) {
        guard let side, let line = document?.hunkLines[safe: index] else { return }
        let clip = side.scrollView.contentView
        for _ in 0..<LeoEditorViewStack.maxAnchorRounds {
            guard let textTop = side.textTop(ofLine: line) else { return }
            let origin = NSPoint(x: clip.bounds.minX, y: textTop - headerHeight)
            let target = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin
            if abs(clip.bounds.minY - target.y) <= LeoEditorViewStack.anchorTolerance { break }
            side.scroll(to: target)
        }
        positionHeaders()
    }

    private func estimatedHeaderTop(_ index: Int) -> CGFloat {
        guard let side, let document, let line = document.hunkLines[safe: index] else { return .greatestFiniteMagnitude }
        let projection = document.projection
        let gaps = projection.gaps(in: 0..<(line + 1)).reduce(0) { $0 + $1.height }
        return side.textView.baseTextContainerInset.height + CGFloat(projection.displayRow(forLine: line)) * side.lineHeight + gaps - headerHeight
    }

    func hunkHeaderView(at index: Int) -> LeoDiffHunkHeaderView? {
        headerViews[safe: index]
    }
}

/// The inline body: hosts the view and the header layer.
final class LeoInlineBodyView: NSView {}
