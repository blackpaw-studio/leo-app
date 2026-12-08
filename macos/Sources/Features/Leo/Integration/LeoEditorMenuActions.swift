import AppKit

/// Menu bar actions for the window's editor pane (B-004). Save, Reload
/// from Disk and Keep My Version act on the window's pane wherever focus
/// is in the window; ⌘W closes the pane only while it has focus (see
/// `LeoEditorPaneViewController.close(_:)`).
/// File ▸ Save (⌘S). A save blocked by the banner (the file is in conflict
/// or deleted) flashes it instead of beeping: the banner says why.
enum LeoEditorSaveCommand {
    @MainActor static func run(_ document: LeoEditorDocument, flash: () -> Void, beep: () -> Void) async {
        switch await document.save() {
        case .needsResolution: flash()
        case .readOnly: beep()
        case .saved, .unchanged, .conflict, .failed, .pending: break
        }
    }
}

extension TerminalController {
    private var leoEditor: LeoEditorTabs? { leoSession?.editor }

    /// Agents ▸ Open File in Editor… (⇧⌘O): a path relative to the focused
    /// agent's workspace.
    @IBAction func openFileInLeoEditor(_ sender: Any?) {
        guard let leoSession, let runtime = leoRuntime, let window else { return }
        let agent = runtime.editorContext(in: self)
        Task {
            guard let text = await LeoEditorAlerts.askForPath(for: agent, on: window) else { return }
            await runtime.openInEditor(text, for: agent, in: leoSession, window: window)
        }
    }

    /// Agents ▸ Quick Open… (⌘P): go to a file in the row's workspace.
    @IBAction func showLeoQuickOpen(_ sender: Any?) {
        guard let session = leoSession else { return }
        Task { await session.quickOpen.show() }
    }

    /// Agents ▸ Go to Symbol… (⇧⌘O): Quick Open in `@` mode, on the open file's symbols.
    @IBAction func showLeoGoToSymbol(_ sender: Any?) {
        guard let session = leoSession else { return }
        Task { await session.quickOpen.show(query: "@") }
    }

    /// Agents ▸ Focus Editor / Focus Terminal (⌥⌘E).
    @IBAction func toggleLeoEditorFocus(_ sender: Any?) {
        guard let pane = leoSession?.editorPane, leoEditor?.isOpen == true else { return }
        if pane.hasFocus, let focusedSurface {
            Ghostty.moveFocus(to: focusedSurface)
        } else {
            pane.focusText()
        }
    }

    /// File ▸ Save (⌘S). A save blocked by the banner flashes it, a read-only
    /// file beeps; failures and conflicts show in the pane's banner.
    @IBAction func saveDocument(_ sender: Any?) {
        if let pane = leoEditorShownPane {
            Task { await pane.saveFromMenu(beep: { NSSound.beep() }) }
        } else if let document = leoEditor?.document {
            Task { await LeoEditorSaveCommand.run(document, flash: {}, beep: { NSSound.beep() }) }
        }
    }

    /// File ▸ Reload from Disk (⌥⌘R), while the file changed on disk.
    @IBAction func reloadLeoEditorFromDisk(_ sender: Any?) {
        guard let document = leoEditor?.document else { return }
        Task { await document.reload() }
    }

    /// File ▸ Keep My Version (⌥⌘K), while the file changed or was deleted.
    @IBAction func keepLeoEditorVersion(_ sender: Any?) {
        if let pane = leoEditorShownPane {
            Task { await pane.keepMine() }
        } else if let document = leoEditor?.document {
            Task { _ = await document.keepMine() }
        }
    }

    /// File ▸ Show Agent's Version, while the agent's text kept by Keep Mine
    /// differs from what is saved.
    @IBAction func showLeoEditorAgentsVersion(_ sender: Any?) {
        leoEditorShownPane?.showAgentsVersion()
    }

    private var leoEditorShownPane: LeoEditorPaneViewController? {
        leoEditor?.isOpen == true ? leoSession?.editorPane?.shown : nil
    }

    /// View ▸ Show Raw / Show Rendered (⌥⌘U), for Markdown and SVG (B-278).
    @IBAction func toggleLeoEditorRawPresentation(_ sender: Any?) {
        leoEditorShownPane?.toggleRawPresentation()
    }

    /// View ▸ Actual Size / Zoom to Fit (⌥⌘0), for a previewed image.
    @IBAction func toggleLeoEditorImageZoom(_ sender: Any?) {
        leoEditorShownPane?.toggleImageZoom()
    }

    /// File ▸ Show in Finder (a local file) / Download (a remote one) (⌥⇧⌘R).
    @IBAction func revealLeoEditorFile(_ sender: Any?) {
        leoEditorShownPane?.revealOrDownload()
    }

    /// Edit ▸ Code Folding ▸ Fold (⌥⌘[): the block at the caret.
    @IBAction func foldLeoEditorBlock(_ sender: Any?) {
        guard let pane = leoEditorShownPane, pane.canFold else { return }
        Task { await pane.foldAtCaret() }
    }

    /// Edit ▸ Code Folding ▸ Unfold (⌥⌘]): the fold at the caret.
    @IBAction func unfoldLeoEditorBlock(_ sender: Any?) {
        guard let pane = leoEditorShownPane, pane.canFold else { return }
        pane.unfoldAtCaret()
    }

    /// Edit ▸ Code Folding ▸ Fold All (menu only).
    @IBAction func foldAllLeoEditorBlocks(_ sender: Any?) {
        guard let pane = leoEditorShownPane, pane.canFold else { return }
        Task { await pane.foldAll() }
    }

    /// Edit ▸ Code Folding ▸ Unfold All (menu only).
    @IBAction func unfoldAllLeoEditorBlocks(_ sender: Any?) {
        guard let pane = leoEditorShownPane, pane.canFold else { return }
        pane.unfoldAll()
    }

    /// Returns nil for items that aren't the editor's.
    func validateLeoEditorMenuItem(_ item: NSMenuItem) -> Bool? {
        let document = leoEditor?.document
        switch item.action {
        case #selector(openFileInLeoEditor(_:)):
            return leoSession != nil
        case #selector(showLeoQuickOpen(_:)):
            return leoSession?.browser.root?.path != nil
        case #selector(showLeoGoToSymbol(_:)):
            return leoSession?.browser.root?.path != nil && leoEditor?.isOpen == true
        case #selector(toggleLeoEditorFocus(_:)):
            item.title = leoSession?.editorPane?.hasFocus == true ? "Focus Terminal" : "Focus Editor"
            return leoEditor?.isOpen == true
        case #selector(saveDocument(_:)):
            return document.map { !$0.isReadOnly } ?? false
        case #selector(reloadLeoEditorFromDisk(_:)):
            return document?.diskState == .changed
        case #selector(keepLeoEditorVersion(_:)):
            return document.map { $0.diskState != .inSync && !$0.isPreview } ?? false
        case #selector(showLeoEditorAgentsVersion(_:)):
            return leoEditorShownPane?.canShowAgentsVersion ?? false
        case #selector(toggleLeoEditorRawPresentation(_:)):
            let pane = leoEditorShownPane
            item.title = pane?.presentation.isRaw == true ? "Show Rendered" : "Show Raw"
            return pane?.canToggleRaw ?? false
        case #selector(toggleLeoEditorImageZoom(_:)):
            let pane = leoEditorShownPane
            item.title = pane?.canZoom == true && pane?.isFitted == false ? "Zoom to Fit" : "Actual Size"
            return pane?.canZoom ?? false
        case #selector(foldLeoEditorBlock(_:)), #selector(unfoldLeoEditorBlock(_:)),
             #selector(foldAllLeoEditorBlocks(_:)), #selector(unfoldAllLeoEditorBlocks(_:)):
            return leoEditorShownPane?.canFold ?? false
        case #selector(revealLeoEditorFile(_:)):
            item.title = LeoEditorPresentation.revealTitle(for: document?.fileID.host ?? .local)
            return document != nil
        default:
            return nil
        }
    }
}
