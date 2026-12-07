import AppKit
import LeoKit

/// The resolve view's views: the header, the agent's version and yours with
/// the arrows between them, the Result, and the footer (06c).
extension LeoMergeViewController {
    /// Agent's lines purple, yours blue, in the bands and the Result.
    static let palette = LeoDiffPalette(
        removed: LeoMergeArrowButton.color(.theirs).withAlphaComponent(0.16), added: LeoMergeArrowButton.color(.mine).withAlphaComponent(0.16),
        removedName: "Agent\u{2019}s change", addedName: "Your change", showsMarkers: false)

    func makeView() -> NSView {
        let root = LeoOpaqueView()
        root.setAccessibilityLabel(headerText)
        configureButtons()
        chrome.agentHeading.subtitle = agentSubtitle
        chrome.resultHeading.addTrailing([chrome.conflictLabel, chrome.previousButton, chrome.nextButton])
        let header = row(in: chrome.header, [symbolView("arrow.triangle.merge", tint: .systemOrange), chrome.headerLabel, cancelButton])
        let changedAgain = row(in: chrome.changedAgainRow, [
            symbolView("exclamationmark.triangle.fill", tint: .systemYellow), chrome.changedAgainLabel, updateButton,
        ])
        // A narrow tab drops Keep Mine and Take Agent's (Cancel's banner
        // has both) before it would push the tab wider; Save Merge stays.
        let footer = row(in: NSView(), [chrome.hintLabel, keepMineButton, takeAgentsButton, saveMergeButton], detachable: [keepMineButton, takeAgentsButton])
        let panes = NSView()
        let footerSeparator = NSBox()
        footerSeparator.boxType = .separator
        let rows: [NSView] = [header, changedAgain, panes, footerSeparator, footer]
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .width
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: LeoMergeChrome.rowHeight),
            changedAgain.heightAnchor.constraint(equalToConstant: LeoMergeChrome.rowHeight),
            footer.heightAnchor.constraint(equalToConstant: LeoMergeChrome.rowHeight + 14),
        ] + rows.map { $0.widthAnchor.constraint(equalTo: stack.widthAnchor) })
        panes.setContentHuggingPriority(.defaultLow, for: .vertical)
        panes.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        panesHost = panes
        return root
    }

    /// "on <machine> · saved 40 s ago": where the agent's version is, and
    /// how old the file was when the conflict was found.
    var agentSubtitle: String {
        let place = "on \(label.machine)"
        guard let modified = document.observedVersion?.modified else { return place }
        return "\(place) \u{00B7} saved \(Self.age(dependencies.now().timeIntervalSince(modified)))"
    }

    static func age(_ seconds: TimeInterval) -> String {
        let seconds = Int(max(seconds, 0))
        switch seconds {
        case ..<5: return "just now"
        case ..<60: return "\(seconds) s ago"
        case ..<3600: return "\(seconds / 60) min ago"
        case ..<86_400: return "\(seconds / 3600) h ago"
        default: return "\(seconds / 86_400) d ago"
        }
    }

    private func configureButtons() {
        let actions: [(NSButton, Selector)] = [
            (cancelButton, #selector(cancelClicked)), (updateButton, #selector(updateClicked)),
            (keepMineButton, #selector(keepMineClicked)), (takeAgentsButton, #selector(takeAgentsClicked)),
            (saveMergeButton, #selector(saveMergeClicked)),
            (chrome.previousButton, #selector(previousConflictClicked)), (chrome.nextButton, #selector(nextConflictClicked)),
        ]
        for (button, action) in actions {
            button.target = self
            button.action = action
        }
        cancelButton.bezelStyle = .push
        cancelButton.controlSize = .small
        updateButton.bezelStyle = .push
        updateButton.controlSize = .small
        // Its title is long; in a narrow tab it truncates after the row's label.
        updateButton.lineBreakMode = .byTruncatingTail
        updateButton.setContentCompressionResistancePriority(LeoMergeChrome.givesWaySecond, for: .horizontal)
        for button in [keepMineButton, takeAgentsButton, saveMergeButton] { button.bezelStyle = .push }
        // The primary action, but no Return key equivalent: Return is a
        // newline in the Result.
        saveMergeButton.bezelColor = .controlAccentColor
        saveMergeButton.image = NSImage(systemSymbolName: "arrow.triangle.merge", accessibilityDescription: nil)
        saveMergeButton.imagePosition = .imageLeading
        gutter.onChoose = { [weak self] id, side in self?.choose(side, for: id) }
        gutter.contentTop = LeoMergeChrome.headingHeight
    }

    private func row(in band: NSView, _ views: [NSView], detachable: [NSView] = []) -> NSView {
        let stack = NSStackView(views: views)
        if !detachable.isEmpty {
            // Short of room, the stack detaches these rather than widen the tab.
            for view in detachable { stack.setVisibilityPriority(.detachOnlyIfNecessary, for: view) }
            stack.setClippingResistancePriority(LeoMergeChrome.givesWaySecond, for: .horizontal)
        }
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        band.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: band.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: band.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: band.centerYAnchor),
        ])
        return band
    }

    private func symbolView(_ name: String, tint: NSColor) -> NSImageView {
        let view = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage())
        view.contentTintColor = tint
        return view
    }

    // MARK: - Panes

    /// The three engine views, laid out under their headings: agent's and
    /// yours side by side with the arrows between, the Result below, all
    /// three the same height so they scroll the same distance. Nil when
    /// they're already made.
    func makePanes() -> (agent: LeoDiffSide, yours: LeoDiffSide, result: LeoDiffSide)? {
        guard agentPane == nil, let host = panesHost else { return nil }
        let palette = Self.palette
        let agent = LeoDiffSide(side: .old, buffer: agentBuffer, isEditable: false, palette: palette)
        let yours = LeoDiffSide(side: .new, buffer: yoursBuffer, isEditable: false, palette: palette)
        let result = LeoDiffSide(side: .new, buffer: resultBuffer, isEditable: true, palette: palette)
        agent.textView.setAccessibilityLabel("Agent\u{2019}s version")
        yours.textView.setAccessibilityLabel("Your version")
        result.textView.setAccessibilityLabel("Result")
        let headings = [chrome.agentHeading, chrome.yoursHeading, chrome.resultHeading]
        let views: [NSView] = headings + [agent.container, yours.container, result.container, gutter]
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(view)
        }
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(separator)
        let height = LeoMergeChrome.headingHeight
        NSLayoutConstraint.activate([
            gutter.topAnchor.constraint(equalTo: host.topAnchor),
            gutter.bottomAnchor.constraint(equalTo: agent.container.bottomAnchor),
            gutter.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            gutter.widthAnchor.constraint(equalToConstant: LeoMergeArrowGutter.width),
            chrome.agentHeading.topAnchor.constraint(equalTo: host.topAnchor),
            chrome.agentHeading.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            chrome.agentHeading.trailingAnchor.constraint(equalTo: gutter.leadingAnchor),
            chrome.agentHeading.heightAnchor.constraint(equalToConstant: height),
            chrome.yoursHeading.topAnchor.constraint(equalTo: host.topAnchor),
            chrome.yoursHeading.leadingAnchor.constraint(equalTo: gutter.trailingAnchor),
            chrome.yoursHeading.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            chrome.yoursHeading.heightAnchor.constraint(equalToConstant: height),
            agent.container.topAnchor.constraint(equalTo: chrome.agentHeading.bottomAnchor),
            agent.container.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            agent.container.trailingAnchor.constraint(equalTo: gutter.leadingAnchor),
            yours.container.topAnchor.constraint(equalTo: chrome.yoursHeading.bottomAnchor),
            yours.container.leadingAnchor.constraint(equalTo: gutter.trailingAnchor),
            yours.container.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            yours.container.bottomAnchor.constraint(equalTo: agent.container.bottomAnchor),
            separator.topAnchor.constraint(equalTo: agent.container.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            chrome.resultHeading.topAnchor.constraint(equalTo: separator.bottomAnchor),
            chrome.resultHeading.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            chrome.resultHeading.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            chrome.resultHeading.heightAnchor.constraint(equalToConstant: height),
            result.container.topAnchor.constraint(equalTo: chrome.resultHeading.bottomAnchor),
            result.container.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            result.container.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            result.container.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            // Equal heights: the three scroll the same distance.
            result.container.heightAnchor.constraint(equalTo: agent.container.heightAnchor),
        ])
        for pane in [agent, yours, result] {
            pane.stack.onOverlaysLaidOut = { [weak self] in
                self?.placeOverlays()
                self?.scrollSync?.scheduleLevel()
            }
        }
        scrollSync = LeoMergeScrollSync.make(
            agent: agent, yours: yours, result: result, extents: { [weak self] in self?.session?.extents ?? [] },
            didScroll: { [weak self] in self?.placeOverlays() })
        host.layoutSubtreeIfNeeded()
        return (agent, yours, result)
    }
}
