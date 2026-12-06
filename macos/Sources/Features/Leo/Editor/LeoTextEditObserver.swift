import AppKit

/// Fans one text storage's edits out to any number of observers. A storage has
/// one delegate (and the content storage may want it), so the highlighters
/// share this instead: it listens for that storage's `didProcessEditing`
/// only, synchronously on the thread that edits (the main one).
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

    init(storage: NSTextStorage) {
        // No queue: the handlers must run inside the edit (the line index
        // is read by layout right after it), and storage edits are main-thread.
        token = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, let edited = notification.object as? NSTextStorage,
                      edited.editedMask.contains(.editedCharacters) else { return }
                let edit = Edit(range: edited.editedRange, delta: edited.changeInLength)
                for handler in self.handlers.values { handler(edit) }
            }
        }
    }

    deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
    }

    /// Calls `handler` for every character edit until the returned cancel runs.
    @discardableResult
    func observe(_ handler: @escaping Handler) -> () -> Void {
        let id = UUID()
        handlers[id] = handler
        return { [weak self] in MainActor.assumeIsolated { self?.handlers[id] = nil } }
    }
}
