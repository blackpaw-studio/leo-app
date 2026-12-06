import Combine
import LeoKit

/// The pane's gutter bars follow the row's `LeoChangeBarsModel` for the file on screen.
extension LeoEditorPaneViewController {
    /// Starts following `document`'s bars (the model fetches `HEAD` and diffs at once).
    func bindChangeBars(for document: LeoEditorDocument) {
        changeBarsSubscription = nil
        // Past the editable limit (5 MB) a file gets no bars: the diff would only give up.
        guard let bars = model.store.changeBars, !document.isPreview, !document.isTooLarge else {
            contentHost.gutter?.setChanges([])
            return
        }
        let fileID = document.fileID
        let buffer = document.buffer
        shownDirty = document.isDirty
        bars.open(fileID) { [weak buffer] in buffer?.text ?? "" }
        contentHost.gutter?.setChanges(bars.changes(for: fileID))
        changeBarsSubscription = bars.updates
            .filter { $0.file == fileID }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] update in self?.contentHost.gutter?.setChanges(update.changes) }
    }

    func unbindChangeBars() {
        changeBarsSubscription = nil
        contentHost.gutter?.setChanges([])
    }

    /// `HEAD` may have moved or the text was replaced: a save finished (the buffer went clean),
    /// a reload landed, or the window became key.
    func refreshChangeBarsHead(for document: LeoEditorDocument) {
        model.store.changeBars?.refreshHead(document.fileID)
    }

    /// The document published a change: a save lands as dirty → clean.
    func updateChangeBars(for document: LeoEditorDocument, textReplaced: Bool) {
        let wasDirty = shownDirty
        shownDirty = document.isDirty
        if textReplaced || (wasDirty && !document.isDirty) { refreshChangeBarsHead(for: document) }
    }

    /// The user typed: re-diff after the debounce.
    func changeBarsTextDidChange() {
        guard let document = model.document else { return }
        model.store.changeBars?.textChanged(document.fileID)
    }
}
