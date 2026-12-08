import AppKit

/// The conflict and deleted banners' actions (06b): each surfaces its
/// outcome in the banner, and Keep Mine offers the agent's version after.
extension LeoEditorPaneViewController {
    /// Keep Mine (the banner, File ▸ Keep My Version): saves yours over the
    /// agent's. On success offers "Show Agent's Version".
    func keepMine() async {
        guard let document = model.document else { return }
        let hadConflict = document.diskState == .changed
        bannerNote = nil
        let outcome = await document.keepMine()
        surface(outcome, of: document)
        guard outcome == .saved, hadConflict, model.document === document,
              let theirs = document.theirsText, theirs != (document.baseText ?? document.text) else { return }
        keepMineNotice.onShowAgentsVersion = { [weak self] in self?.showAgentsVersion() }
        keepMineNotice.isOffered = true
    }

    /// Take Agent's: yours is replaced, undoably, by the agent's text. A
    /// refusal (not editable text) says why in the banner.
    func takeAgents() async {
        guard let document = model.document else { return }
        bannerNote = nil
        let taken = await document.takeTheirs()
        guard model.document === document else { return }
        if !taken, document.diskState != .inSync {
            bannerNote = document.errorMessage ?? "Couldn\u{2019}t take the agent\u{2019}s version."
            document.dismissError()
        }
        refreshChrome()
    }

    /// Restore (a clean buffer) or Save to Recreate (a dirty one).
    func restore() async {
        guard let document = model.document else { return }
        bannerNote = nil
        surface(await document.restore(), of: document)
    }

    /// The agent's text from a conflict resolved with Keep Mine is still
    /// kept (until the tab closes) and differs from what is saved: File ▸
    /// Show Agent's Version has something to open.
    var canShowAgentsVersion: Bool {
        guard let document = model.document, document.diskState == .inSync, let theirs = document.theirsText else { return false }
        return theirs != (document.baseText ?? document.text)
    }

    /// File ▸ Save (⌘S). While the resolve view is open it writes nothing and flashes the view's header.
    func saveFromMenu(beep: () -> Void) async {
        if let merge { return merge.flashHeader() }
        guard let document = model.document else { return }
        await LeoEditorSaveCommand.run(document, flash: { [weak self] in self?.flashBanner() }, beep: beep)
    }

    /// ⌘S while the banner blocks the save.
    func flashBanner() {
        banner.flash()
    }

    /// The agent's text (old) → yours as saved (new), read-only in the tab.
    func showAgentsVersion() {
        guard canShowAgentsVersion, let document = model.document, let theirs = document.theirsText else { return }
        showTextPair(LeoTextPairDiffViewController.Content(
            title: agentEditLabel.versionTitle(fileName: document.displayName), oldText: theirs, newText: document.baseText ?? document.text,
            language: document.language, fileExtension: document.buffer.fileExtension
        ))
    }

    /// Another document is shown: nothing of the last one's outcome stays.
    func resetConflictPresentation() {
        bannerNote = nil
        keepMineNotice.isOffered = false
    }

    /// The document changed under the banner: a note belongs to the conflict
    /// it was about, and the Keep Mine notice to the buffer as it was kept.
    func trimConflictPresentation(for document: LeoEditorDocument) {
        if document.diskState == .inSync { bannerNote = nil }
        if keepMineNotice.isOffered, document.isDirty || document.diskState != .inSync { keepMineNotice.isOffered = false }
    }

    /// Says what `outcome` did. A failed write's error moves under the
    /// banner: with the conflict banner up, the error banner never shows.
    private func surface(_ outcome: LeoEditorSaveOutcome, of document: LeoEditorDocument) {
        guard model.document === document else { return }
        bannerNote = LeoEditorBanner.note(for: outcome, label: agentEditLabel)
        if case .failed = outcome, document.diskState != .inSync { document.dismissError() }
        refreshChrome()
    }
}
