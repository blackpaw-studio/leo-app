import AppKit

/// Compare… (06c): the tab turns into the resolve view, over the jump bar,
/// banner, text and status bar, until it exits. Its Keep Mine and Take
/// Agent's run the banner's own; every exit shows the tab's text again.
extension LeoEditorPaneViewController {
    /// Whether the conflict has the agent's text to merge with.
    var canCompare: Bool {
        guard let document = model.document else { return false }
        return document.diskState == .changed && document.theirsText != nil && !document.isReadOnly
    }

    /// Opens the resolve view for the shown document's conflict.
    func showMerge(dependencies: LeoMergeViewController.Dependencies = .live) {
        guard merge == nil, canCompare, let document = model.document, let stack = view as? NSStackView else { return NSSound.beep() }
        closeTextPair()
        let merge = LeoMergeViewController(document: document, label: agentEditLabel, dependencies: dependencies)
        merge.onExit = { [weak self, weak merge] exit in
            guard let self, let merge, self.merge === merge else { return }
            closeMerge()
            switch exit {
            case .keepMine: Task { await self.keepMine() }
            case .takeAgents: Task { await self.takeAgents() }
            case .cancelled, .merged: refreshChrome()
            }
        }
        addChild(merge)
        merge.view.translatesAutoresizingMaskIntoConstraints = false
        stack.addSubview(merge.view, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            merge.view.topAnchor.constraint(equalTo: jumpBar.topAnchor),
            merge.view.bottomAnchor.constraint(equalTo: stack.bottomAnchor),
            merge.view.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            merge.view.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])
        self.merge = merge
        reloadNotice.isHidden = true
        keepMineNotice.isSuppressed = true
        merge.focusResult()
    }

    /// The resolve view goes; the tab's text is back, focus with it if it was in the view.
    func closeMerge() {
        guard let merge else { return }
        let hadFocus = hasFocus
        self.merge = nil
        merge.close()
        merge.view.removeFromSuperview()
        merge.removeFromParent()
        reloadNotice.update(reloadPresenter.notice)
        keepMineNotice.isSuppressed = false
        refreshChrome()
        if hadFocus { focusText() }
    }
}
