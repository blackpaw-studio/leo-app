import AppKit

/// The one `NSTextStorageObserving` a buffer's text storage has (the slot is
/// single and weak; the buffer owns this strongly). It forwards every edit to
/// each view's content storage, so any number of views share one storage
/// (shared-buffer spike, design (b)).
///
/// `willForward` runs first, so the buffer's line index and colour spans
/// already match the new text when a view's paragraph delegate reads them
/// during the forwarded edit (spike Gotcha 5); `didForward` runs once every
/// view has the edit.
final class LeoStorageFanOut: NSObject, NSTextStorageObserving {
    typealias Edit = (mask: NSTextStorageEditActions, range: NSRange, delta: Int)

    weak var textStorage: NSTextStorage?
    var willForward: ((Edit) -> Void)?
    var didForward: ((Edit) -> Void)?
    private var targets: [WeakContentStorage] = []

    private struct WeakContentStorage {
        weak var value: NSTextContentStorage?
    }

    var contentStorages: [NSTextContentStorage] { targets.compactMap(\.value) }

    func add(_ contentStorage: NSTextContentStorage) {
        targets.removeAll { $0.value == nil || $0.value === contentStorage }
        targets.append(WeakContentStorage(value: contentStorage))
    }

    func remove(_ contentStorage: NSTextContentStorage) {
        targets.removeAll { $0.value == nil || $0.value === contentStorage }
    }

    func processEditing(
        for textStorage: NSTextStorage, edited editMask: NSTextStorageEditActions, range newCharRange: NSRange,
        changeInLength delta: Int, invalidatedRange invalidatedCharRange: NSRange
    ) {
        let edit = (editMask, newCharRange, delta)
        willForward?(edit)
        for contentStorage in contentStorages {
            contentStorage.processEditing(
                for: textStorage, edited: editMask, range: newCharRange, changeInLength: delta, invalidatedRange: invalidatedCharRange
            )
        }
        didForward?(edit)
    }

    /// AppKit doesn't call this (each text view wraps its own typing in its
    /// own content storage's transaction). The buffer does, around every
    /// edit it makes to the storage directly: it nests every view's
    /// transaction, without which a view adjusts its selection for the edit
    /// a second time, a run-loop turn later.
    func performEditingTransaction(for textStorage: NSTextStorage, using transaction: () -> Void) {
        withoutActuallyEscaping(transaction) { transaction in
            let nested = contentStorages.reduce(transaction) { inner, contentStorage in
                { contentStorage.performEditingTransaction(inner) }
            }
            nested()
        }
    }

    /// macOS 26.2's `-[NSTextStorage beginEditing]` and `endEditing` send
    /// these to the storage's observer unchecked (a content storage, the
    /// usual observer, answers them). Unanswered, every direct edit of the
    /// storage threw. Each view's content storage gets them as it would as
    /// the observer (CI run 47657498349).
    @objc func beginEditingTransaction() { forward(Self.beginSelector) }
    @objc func endEditingTransaction() { forward(Self.endSelector) }

    private static let beginSelector = NSSelectorFromString("beginEditingTransaction")
    private static let endSelector = NSSelectorFromString("endEditingTransaction")

    private func forward(_ selector: Selector) {
        for contentStorage in contentStorages where contentStorage.responds(to: selector) {
            _ = contentStorage.perform(selector)
        }
    }
}
