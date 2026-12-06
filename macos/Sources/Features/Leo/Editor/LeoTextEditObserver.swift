import AppKit

/// Fans a text storage's edits out to any number of observers. A storage has
/// one delegate (and the content storage may want it), so the highlighters
/// share this instead: it listens for `didProcessEditing` and filters to the
/// storage the view shows right now, which follows a buffer swap.
final class LeoTextEditObserver {
    struct Edit: Equatable {
        /// The edited range, in the text after the edit.
        let range: NSRange
        /// The change in length the edit made.
        let delta: Int
    }

    typealias Handler = (Edit) -> Void

    private var handlers: [UUID: Handler] = [:]
    private var token: NSObjectProtocol?

    init(storage: @escaping () -> NSTextStorage?) {
        token = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: nil, queue: nil
        ) { [weak self] notification in
            guard let self, let edited = notification.object as? NSTextStorage, edited === storage(),
                  edited.editedMask.contains(.editedCharacters) else { return }
            let edit = Edit(range: edited.editedRange, delta: edited.changeInLength)
            for handler in handlers.values { handler(edit) }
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
        return { [weak self] in self?.handlers[id] = nil }
    }
}
