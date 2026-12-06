import AppKit
import LeoSyntax

/// Where a highlighter writes its colours. Highlighting is presentation,
/// not content: the editor's sink keeps colours in a span model that the
/// paragraph decorator reads, so the text storage (and with it undo, saving
/// and the shared buffer) never sees a colour.
protocol LeoHighlightSink {
    /// Back to the plain colour across `range`.
    func reset(_ range: NSRange)
    /// Colours `range` as `token`; a later paint over the same text wins.
    func paint(_ range: NSRange, token: LeoSyntaxToken)
    /// The writes for `range` are done; show them.
    func commit(_ range: NSRange)
}

/// Collects a pass (`reset`, then paints, then `commit`) and writes it to the
/// span model in one go, then asks the view to regenerate the paragraphs
/// whose colours changed. A pass that ends during an input-method composition
/// is dropped (regenerating paragraphs under the marked text would disturb it)
/// and `takeSkippedPass` says the highlighter owes one when it ends.
@MainActor
final class LeoDisplayAttributeSink: LeoHighlightSink {
    private let decorator: LeoSyntaxDecorator
    private let refresh: (NSRange) -> Void
    private let isComposing: () -> Bool
    private var skippedPass = false
    /// `range` is what `reset` opened the pass over; paints with a nil token
    /// colour plain.
    private var pass: (range: NSRange?, paints: [(range: NSRange, token: LeoSyntaxToken?)])?

    /// `refresh` regenerates the displayed paragraphs of a range;
    /// `isComposing` says an input method has marked text in the view.
    init(decorator: LeoSyntaxDecorator, isComposing: @escaping () -> Bool = { false }, refresh: @escaping (NSRange) -> Void) {
        self.decorator = decorator
        self.isComposing = isComposing
        self.refresh = refresh
    }

    /// Whether a pass was dropped for a composition since the last call.
    func takeSkippedPass() -> Bool {
        defer { skippedPass = false }
        return skippedPass
    }

    /// The first `reset` of a pass opens it over `range`; one inside an open
    /// pass paints `range` plain (a later paint still wins over it).
    func reset(_ range: NSRange) {
        if pass == nil {
            pass = (range, [])
        } else {
            pass?.paints.append((range, nil))
        }
    }

    func paint(_ range: NSRange, token: LeoSyntaxToken) {
        if pass == nil { pass = (nil, []) }
        pass?.paints.append((range, token))
    }

    func commit(_ range: NSRange) {
        guard let pass else { return }
        self.pass = nil
        guard !isComposing() else {
            skippedPass = true
            return
        }
        let target = pass.range ?? range
        let spans = Self.resolve(pass.paints, in: target)
        if let changed = decorator.replace(in: target, with: spans) { refresh(changed) }
    }

    /// The spans a pass paints inside `target`: where paints overlap the
    /// later one wins; runs of one token merge.
    static func resolve(_ paints: [(range: NSRange, token: LeoSyntaxToken?)], in target: NSRange) -> [LeoColourSpan] {
        guard target.length > 0 else { return [] }
        let tokens = LeoSyntaxToken.allCases
        var canvas = [UInt8](repeating: 0, count: target.length)
        for paint in paints {
            let inside = NSIntersectionRange(paint.range, target)
            guard inside.length > 0 else { continue }
            let code = paint.token.flatMap { tokens.firstIndex(of: $0) }.map { UInt8($0 + 1) } ?? 0
            let from = inside.location - target.location
            for offset in from..<(from + inside.length) { canvas[offset] = code }
        }
        var spans: [LeoColourSpan] = []
        var runStart = 0
        for offset in 1...canvas.count {
            guard offset == canvas.count || canvas[offset] != canvas[runStart] else { continue }
            if canvas[runStart] != 0 {
                spans.append(LeoColourSpan(
                    range: NSRange(location: target.location + runStart, length: offset - runStart),
                    token: tokens[Int(canvas[runStart]) - 1]
                ))
            }
            runStart = offset
        }
        return spans
    }
}
