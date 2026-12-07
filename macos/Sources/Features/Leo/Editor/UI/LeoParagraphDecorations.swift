import AppKit

/// Changes how a paragraph is displayed without touching the text storage:
/// the paragraph the content storage vends is a copy, decorated.
@MainActor
protocol LeoParagraphDecorator: AnyObject {
    /// Whether any decoration applies to the paragraph at `range`.
    func decorates(_ range: NSRange) -> Bool
    /// Decorates `paragraph`, the text of the document at `range` (offsets
    /// in it are relative to `range.location`). It must keep the length.
    func decorate(_ paragraph: NSMutableAttributedString, at range: NSRange)
}

/// Decides which text elements a view enumerates at all: one it skips is
/// never laid out, navigated into or counted as an accessibility line.
@MainActor
protocol LeoTextElementFilter: AnyObject {
    func shouldEnumerate(_ element: NSTextElement) -> Bool
}

/// The one `NSTextContentStorageDelegate` of a view's content storage,
/// composing paragraph decorators in order: first the buffer's, shared by
/// every view of it (syntax colour), then the view's own (the projection's
/// gaps). The view's own element filter (the projection's hidden lines)
/// answers `shouldEnumerate`.
///
/// A decorator that changes what it would vend calls `refresh` for the range:
/// `NSTextContentStorage` caches the paragraphs it has vended, and only an
/// edited-attributes pass makes it ask again.
@MainActor
final class LeoParagraphDecorations: NSObject, NSTextContentStorageDelegate {
    /// The buffer's decorators; replaced as the view moves between buffers.
    private(set) var bufferDecorators: [any LeoParagraphDecorator] = []
    /// This view's own decorators; they stay as the view changes buffers.
    private(set) var viewDecorators: [any LeoParagraphDecorator] = []
    /// This view's element filter (held strongly by the view's stack).
    weak var elementFilter: LeoTextElementFilter?
    /// Paragraphs the content storage asked for since the last reset: a probe
    /// that edits regenerate only about a screenful (spike Gotcha 1).
    private(set) var vendedParagraphs = 0

    var decorators: [any LeoParagraphDecorator] { bufferDecorators + viewDecorators }

    func setBufferDecorators(_ decorators: [any LeoParagraphDecorator]) {
        bufferDecorators = decorators
    }

    func setViewDecorators(_ decorators: [any LeoParagraphDecorator]) {
        viewDecorators = decorators
    }

    func resetVendedParagraphs() {
        vendedParagraphs = 0
    }

    nonisolated func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
        MainActor.assumeIsolated {
            vendedParagraphs += 1
            let decorators = decorators
            guard let storage = textContentStorage.textStorage,
                  decorators.contains(where: { $0.decorates(range) }) else { return nil }
            let paragraph = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
            for decorator in decorators { decorator.decorate(paragraph, at: range) }
            return NSTextParagraph(attributedString: paragraph)
        }
    }

    nonisolated func textContentManager(
        _ textContentManager: NSTextContentManager, shouldEnumerate textElement: NSTextElement,
        options: NSTextContentManager.EnumerationOptions = []
    ) -> Bool {
        MainActor.assumeIsolated { elementFilter?.shouldEnumerate(textElement) ?? true }
    }

    /// Makes the content storage vend the paragraphs of `range` again.
    ///
    /// Inside an editing transaction: only there does TextKit 2 bring the
    /// layout managers in step with the paragraphs it replaced. Outside one,
    /// macOS 26.2 keeps a fragment whose paragraph is gone (its range reads
    /// as empty), and laying out the viewport over it spins forever in
    /// `-[NSTextLayoutManager _estimatedTextLocationForVerticalOffset:…]`
    /// (CI run 47720667428).
    static func refresh(_ range: NSRange, in contentStorage: NSTextContentStorage) {
        guard let storage = contentStorage.textStorage else { return }
        let clamped = NSIntersectionRange(range, NSRange(location: 0, length: storage.length))
        guard clamped.length > 0 else { return }
        contentStorage.performEditingTransaction {
            contentStorage.processEditing(for: storage, edited: .editedAttributes, range: clamped, changeInLength: 0, invalidatedRange: clamped)
        }
        // Re-vending alone leaves the laid-out fragments (and what they drew)
        // in place; the layout managers must drop them too.
        guard let start = contentStorage.location(contentStorage.documentRange.location, offsetBy: clamped.location),
              let end = contentStorage.location(start, offsetBy: clamped.length),
              let textRange = NSTextRange(location: start, end: end) else { return }
        for layoutManager in contentStorage.textLayoutManagers { layoutManager.invalidateLayout(for: textRange) }
    }
}
