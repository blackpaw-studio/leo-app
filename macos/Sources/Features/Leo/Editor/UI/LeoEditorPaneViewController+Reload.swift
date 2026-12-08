import AppKit

/// 06a in the tab: the reload notice over the text's top-trailing corner,
/// and Show Change's read-only diff over the text, until Close.
extension LeoEditorPaneViewController {
    /// Who the notice and the annotation name: the row's agent, or the
    /// file's machine on a row that isn't an agent's.
    var agentEditLabel: LeoAgentEditLabel {
        LeoAgentEditLabel(agent: agentName(), host: model.document?.fileID.host ?? .local)
    }

    func makeReloadPresenter() -> LeoReloadPresenter {
        let presenter = LeoReloadPresenter(textView: textView) { [weak self] in
            self?.agentEditLabel ?? LeoAgentEditLabel(agent: nil, host: .local)
        }
        presenter.onNoticeChange = { [weak self] notice in
            guard let self else { return }
            reloadNotice.update(textPair == nil ? notice : nil)
            // Both capsules sit in the same corner, and a reload is news.
            if notice != nil { keepMineNotice.isOffered = false }
        }
        presenter.onShowChange = { [weak self] content in self?.showTextPair(content) }
        reloadNotice.onShowChange = { [weak presenter] in presenter?.showChange() }
        reloadNotice.onUndoReload = { [weak presenter] in presenter?.undoReload() }
        return presenter
    }

    /// Puts the notice over the content row's top-trailing corner (clear of
    /// the scroller), outside the row's stack. It never sets the pane's
    /// width: in a narrow pane its text truncates, and past that it overhangs.
    func installReloadNotice(in stack: NSStackView) {
        install(capsule: reloadNotice, in: stack)
        install(capsule: keepMineNotice, in: stack)
    }

    private func install(capsule: NSView, in stack: NSStackView) {
        capsule.translatesAutoresizingMaskIntoConstraints = false
        stack.addSubview(capsule)
        let inset = LeoReloadNoticeView.inset
        let fits = capsule.leadingAnchor.constraint(greaterThanOrEqualTo: contentHost.leadingAnchor, constant: inset)
        // Below the split views' holding priorities (250-260), and above the
        // notice text's compression resistance.
        fits.priority = LeoReloadNoticeView.fitPriority
        NSLayoutConstraint.activate([
            capsule.topAnchor.constraint(equalTo: contentHost.topAnchor, constant: inset),
            capsule.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor, constant: -(inset + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay))),
            fits,
        ])
    }

    /// Shows `content` over the text, in place of any shown before.
    func showTextPair(_ content: LeoTextPairDiffViewController.Content) {
        closeTextPair()
        guard let stack = view as? NSStackView else { return }
        let pair = LeoTextPairDiffViewController(content: content)
        pair.onClose = { [weak self] in self?.closeTextPair() }
        addChild(pair)
        pair.view.translatesAutoresizingMaskIntoConstraints = false
        stack.addSubview(pair.view, positioned: .above, relativeTo: contentHost)
        NSLayoutConstraint.activate([
            pair.view.topAnchor.constraint(equalTo: contentHost.topAnchor),
            pair.view.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),
            pair.view.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            pair.view.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
        ])
        textPair = pair
        reloadNotice.isHidden = true
        keepMineNotice.isSuppressed = true
        view.window?.makeFirstResponder(pair.closeButton)
    }

    /// Close: the text is back, focus with it if it was in the view.
    func closeTextPair() {
        guard let pair = textPair else { return }
        let hadFocus = hasFocus
        textPair = nil
        pair.view.removeFromSuperview()
        pair.removeFromParent()
        reloadNotice.update(reloadPresenter.notice)
        keepMineNotice.isSuppressed = false
        if hadFocus { focusText() }
    }
}
