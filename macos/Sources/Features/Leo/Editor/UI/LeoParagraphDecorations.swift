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

/// The one `NSTextContentStorageDelegate` of a view's content storage,
/// composing paragraph decorators in order. M1 has the buffer's syntax
/// decorator, shared by every view of it; the per-view projection adapter
/// (folds, placeholders) becomes another one in M2.
///
/// A decorator that changes what it would vend calls `refresh` for the range:
/// `NSTextContentStorage` caches the paragraphs it has vended, and only an
/// edited-attributes pass makes it ask again.
@MainActor
final class LeoParagraphDecorations: NSObject, NSTextContentStorageDelegate {
    private(set) var decorators: [any LeoParagraphDecorator] = []
    /// Paragraphs the content storage asked for since the last reset: a probe
    /// that edits regenerate only about a screenful (spike Gotcha 1).
    private(set) var vendedParagraphs = 0

    func add(_ decorator: any LeoParagraphDecorator) {
        decorators.append(decorator)
    }

    func setDecorators(_ decorators: [any LeoParagraphDecorator]) {
        self.decorators = decorators
    }

    func resetVendedParagraphs() {
        vendedParagraphs = 0
    }

    nonisolated func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
        MainActor.assumeIsolated {
            vendedParagraphs += 1
            guard let storage = textContentStorage.textStorage,
                  decorators.contains(where: { $0.decorates(range) }) else { return nil }
            let paragraph = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
            for decorator in decorators { decorator.decorate(paragraph, at: range) }
            return NSTextParagraph(attributedString: paragraph)
        }
    }

    /// Makes the content storage vend the paragraphs of `range` again.
    static func refresh(_ range: NSRange, in contentStorage: NSTextContentStorage) {
        guard let storage = contentStorage.textStorage else { return }
        let clamped = NSIntersectionRange(range, NSRange(location: 0, length: storage.length))
        guard clamped.length > 0 else { return }
        contentStorage.processEditing(for: storage, edited: .editedAttributes, range: clamped, changeInLength: 0, invalidatedRange: clamped)
        // Re-vending alone leaves the laid-out fragments (and what they drew)
        // in place; the layout managers must drop them too.
        guard let start = contentStorage.location(contentStorage.documentRange.location, offsetBy: clamped.location),
              let end = contentStorage.location(start, offsetBy: clamped.length),
              let textRange = NSTextRange(location: start, end: end) else { return }
        for layoutManager in contentStorage.textLayoutManagers { layoutManager.invalidateLayout(for: textRange) }
    }
}
