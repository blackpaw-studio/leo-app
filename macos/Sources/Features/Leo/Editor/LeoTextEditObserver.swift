import AppKit

/// Fans character edits out to any number of observers: those `emit`ted (a
/// text view relays its buffer's), or a text storage's own `didProcessEditing`
/// (`init(storage:)`), synchronously on the thread that edits (the main one).
@MainActor
final class LeoTextEditObserver {
    struct Edit: Equatable {
        /// The edited range, in the text after the edit.
        let range: NSRange
        /// The change in length the edit made.
        let delta: Int
    }

    typealias Handler = @MainActor (Edit) -> Void

    private var handlers: [UUID: Handler] = [:]
    /// Written once in `init`; `deinit` only removes it (thread-safe).
    private nonisolated(unsafe) var token: NSObjectProtocol?

    /// Edits come from `emit`.
    init() {}

    init(storage: NSTextStorage) {
        // No queue: the handlers must run inside the edit (the line index
        // is read by layout right after it), and storage edits are main-thread.
        token = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, let edited = notification.object as? NSTextStorage,
                      edited.editedMask.contains(.editedCharacters) else { return }
                self.emit(Edit(range: edited.editedRange, delta: edited.changeInLength))
            }
        }
    }

    deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
    }

    /// Tells every handler about `edit`.
    func emit(_ edit: Edit) {
        for handler in handlers.values { handler(edit) }
    }

    /// Calls `handler` for every character edit until the returned cancel runs.
    @discardableResult
    func observe(_ handler: @escaping Handler) -> () -> Void {
        let id = UUID()
        handlers[id] = handler
        return { [weak self] in MainActor.assumeIsolated { self?.handlers[id] = nil } }
    }
}
