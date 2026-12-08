import AppKit
import LeoKit

/// The carets AppKit doesn't draw (multi-cursor spike: AppKit holds and
/// draws one). With every caret empty AppKit draws the primary and this
/// draws the rest; with any selection AppKit draws no caret, so this draws
/// every empty one. Pooled `NSTextInsertionIndicator`s in the text view,
/// for carets in the viewport only: asking TextKit for an off-screen caret
/// lays the text out there. Refreshed after every layout pass of the view
/// (an edit, a scroll, a resize) and every caret change; shown only while
/// the view has the keyboard in the key window (spike gotcha 5).
@MainActor
final class LeoCaretOverlay {
    struct Shown {
        let location: Int
        /// An `NSTextInsertionIndicator` (macOS 14 and later), else a plain bar.
        let view: NSView
    }

    private weak var textView: LeoEditorTextView?
    private var pool: [NSView] = []
    /// The carets drawn now, in the order drawn.
    private(set) var shown: [Shown] = []
    /// The app's key window, as its notifications last said.
    private weak var keyWindow: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var stopObservingLayout: (() -> Void)?

    init(textView: LeoEditorTextView) {
        self.textView = textView
        keyWindow = NSApp.keyWindow
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: nil) { [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { self?.keyWindowDidChange(to: window, resigned: nil) }
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: nil) { [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { self?.keyWindowDidChange(to: nil, resigned: window) }
            },
        ]
        stopObservingLayout = textView.viewStack?.observeLayout { [weak self] in self?.refresh() }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        stopObservingLayout?()
    }

    /// Draws the carets in view where TextKit puts them. Mid-edit (another
    /// view's edit moving the carets) it waits for the view's next layout:
    /// asking TextKit for positions inside an edit is what hangs 26.2.
    func refresh() {
        guard let textView else { return }
        guard textView.buffer.textStorage.editedMask.isEmpty else {
            textView.needsLayout = true
            return
        }
        let locations = Self.undrawnCarets(of: textView.multiCursor?.selection, in: textView.viewportCharacterRange)
        let placed = locations.compactMap { location in caretRect(at: location, in: textView).map { (location, $0) } }
        while pool.count < placed.count {
            let view = Self.makeCaretView()
            view.isHidden = true
            textView.addSubview(view)
            pool.append(view)
        }
        let isShowing = isShowing(hasFocus: nil)
        shown = zip(placed, pool).map { caret, view in
            view.frame = caret.1
            Self.style(view, color: textView.insertionPointColor, isShowing: isShowing)
            return Shown(location: caret.0, view: view)
        }
        pool.dropFirst(placed.count).forEach { $0.isHidden = true }
    }

    /// The view gained or lost the keyboard: the carets blink or hide.
    /// `hasFocus` overrides the window's first responder while it changes.
    func focusDidChange(hasFocus: Bool? = nil) {
        guard let textView else { return }
        let isShowing = isShowing(hasFocus: hasFocus)
        shown.forEach { Self.style($0.view, color: textView.insertionPointColor, isShowing: isShowing) }
    }

    /// Takes every indicator out of the view (multi-cursor turned off).
    func removeAll() {
        pool.forEach { $0.removeFromSuperview() }
        pool = []
        shown = []
    }

    /// The empty carets AppKit doesn't draw, inside `viewport`.
    static func undrawnCarets(of selection: LeoMultiSelection?, in viewport: NSRange?) -> [Int] {
        guard let selection, selection.isMulti, let viewport else { return [] }
        let appKitDrawsPrimary = selection.carets.allSatisfy(\.isEmpty)
        return selection.carets.enumerated()
            .filter { index, caret in caret.isEmpty && !(appKitDrawsPrimary && index == selection.primaryIndex) }
            .map(\.element.head)
            .filter { $0 >= viewport.location && $0 <= NSMaxRange(viewport) }
    }

    /// Whether the carets show: the view has the keyboard in the key window.
    private func isShowing(hasFocus: Bool?) -> Bool {
        guard let textView, let window = textView.window, window === keyWindow else { return false }
        return hasFocus ?? (window.firstResponder === textView)
    }

    /// The system caret (it blinks in the system's way), else a plain bar.
    private static func makeCaretView() -> NSView {
        if #available(macOS 14, *) { return NSTextInsertionIndicator(frame: .zero) }
        let bar = NSView(frame: .zero)
        bar.wantsLayer = true
        return bar
    }

    /// Shows a pooled caret view, blinking while `isShowing`, else hidden
    /// (an indicator keeps its frame and just stops drawing).
    private static func style(_ view: NSView, color: NSColor, isShowing: Bool) {
        if #available(macOS 14, *), let indicator = view as? NSTextInsertionIndicator {
            indicator.color = color
            indicator.displayMode = isShowing ? .automatic : .hidden
            indicator.isHidden = false
            return
        }
        view.layer?.backgroundColor = color.cgColor
        view.frame.size.width = max(view.frame.width, 1)
        view.isHidden = !isShowing
    }

    private func keyWindowDidChange(to window: NSWindow?, resigned: NSWindow?) {
        if let window { keyWindow = window } else if resigned === keyWindow { keyWindow = nil }
        focusDidChange()
    }

    /// Where TextKit puts a caret at `location`, in the view's coordinates;
    /// nil when it isn't laid out (hidden by a fold).
    private func caretRect(at location: Int, in textView: LeoEditorTextView) -> NSRect? {
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
              let position = content.location(layoutManager.documentRange.location, offsetBy: location) else { return nil }
        var found: CGRect?
        layoutManager.enumerateTextSegments(in: NSTextRange(location: position), type: .standard, options: [.rangeNotRequired]) { _, rect, _, _ in
            found = rect
            return false
        }
        let origin = textView.textContainerOrigin
        return found.map { NSRect(x: $0.minX + origin.x, y: $0.minY + origin.y, width: 0, height: $0.height) }
    }
}
