import AppKit
import LeoKit

/// What the pane's inline banner says, most important first: a quit
/// waiting on the editor, a close waiting on it, a conflict with the disk,
/// then a failed save or reload, then a read-only notice (never on a
/// preview).
struct LeoEditorBanner: Equatable {
    enum Action: Equatable {
        case quitAnyway
        case compare
        case keepMine
        case takeAgents
        case close
        case restore
        case saveToRecreate
        case dismissError
    }

    let symbol: String
    let message: String
    let actions: [Action]
    /// Whether its buttons can be used now.
    var isEnabled = true
    var note: String?

    /// nil when there is nothing to say. `isQuitWaiting`: a pending quit
    /// is waiting on the document's disk or connection (a save or read
    /// that hasn't come back), and it can be left from here.
    /// `canLeave`: whether its Quit Anyway can be used now (no offer to
    /// leave is already showing). `isWaitingToClose`: a close is waiting
    /// on the document's disk or connection (or on work queued before it).
    @MainActor static func current(for document: LeoEditorDocument?, isQuitWaiting: Bool = false, canLeave: Bool = true, isWaitingToClose: Bool = false, label: LeoAgentEditLabel? = nil, canCompare: Bool = false, note: String? = nil) -> LeoEditorBanner? {
        guard let document else { return nil }
        let name = "“\(LeoSFTPServerText.isolated(document.displayName))”"
        if isQuitWaiting {
            return LeoEditorBanner(
                symbol: "hourglass",
                message: "Quitting is waiting for \(document.fileID.host.displayName) to finish with \(name).",
                actions: [.quitAnyway],
                isEnabled: canLeave
            )
        }
        if isWaitingToClose {
            return LeoEditorBanner(symbol: "hourglass", message: "Closing \(name)…", actions: [])
        }
        let label = label ?? LeoAgentEditLabel(agent: nil, host: document.fileID.host)
        switch document.diskState {
        case .changed:
            return LeoEditorBanner(
                symbol: "exclamationmark.triangle",
                message: label.conflictText,
                actions: (canCompare ? [.compare] : []) + [.keepMine, .takeAgents],
                note: note
            )
        case .deleted where document.isPreview:
            return LeoEditorBanner(symbol: "trash", message: "\(name) was deleted on disk.", actions: [])
        case .deleted:
            return LeoEditorBanner(
                symbol: "trash",
                message: label.deletedText,
                actions: document.isDirty ? [.saveToRecreate, .close] : [.close, .restore],
                note: note
            )
        case .inSync:
            break
        }
        if let error = document.errorMessage {
            return LeoEditorBanner(symbol: "xmark.octagon", message: error, actions: [.dismissError])
        }
        // A preview is read-only by nature: nothing to say (B-278).
        if let reason = document.readOnlyReason, !document.isPreview {
            return LeoEditorBanner(symbol: "lock", message: reason.notice, actions: [])
        }
        return nil
    }
}

extension LeoEditorBanner {
    /// What a banner action's outcome says under the banner, so an error, a
    /// further conflict or a save waiting on the machine is never silent.
    /// Nil when nothing needs saying (it worked, or the banner says it).
    static func note(for outcome: LeoEditorSaveOutcome, label: LeoAgentEditLabel) -> String? {
        switch outcome {
        case .saved, .unchanged, .needsResolution: nil
        case .conflict: label.changedAgainText
        case .failed(let message): "Couldn\u{2019}t save: \(message)"
        case .pending: "\(label.machine) is offline. Nothing was written; saving waits for it to reconnect."
        case .readOnly: "This file is read-only."
        }
    }
}

extension LeoEditorBanner.Action {
    var title: String {
        switch self {
        case .quitAnyway: "Quit Anyway…"
        case .keepMine: "Keep Mine"
        case .compare: "Compare\u{2026}"
        case .takeAgents: "Take Agent\u{2019}s"
        case .close: "Close"
        case .restore: "Restore"
        case .saveToRecreate: "Save to Recreate"
        case .dismissError: "OK"
        }
    }
}

/// A calm inline banner: an icon, one line of text, and small buttons.
final class LeoEditorBannerView: NSView {
    var onAction: (LeoEditorBanner.Action) -> Void = { _ in }

    private let icon = NSImageView()
    private let label = NSTextField(wrappingLabelWithString: "")
    private let buttons = NSStackView()
    private(set) var banner: LeoEditorBanner?
    /// How often ⌘S (or another blocked save) drew attention to the banner.
    private(set) var flashCount = 0
    private let flashView = LeoBannerFlashView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        build()
    }

    required init?(coder: NSCoder) { nil }

    func show(_ banner: LeoEditorBanner?) {
        guard banner != self.banner else { return }
        self.banner = banner
        isHidden = banner == nil
        guard let banner else { return }
        icon.image = NSImage(systemSymbolName: banner.symbol, accessibilityDescription: nil)
        label.attributedStringValue = Self.text(for: banner)
        buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for action in banner.actions {
            let button = NSButton(title: action.title, target: self, action: #selector(performAction(_:)))
            button.controlSize = .small
            button.bezelStyle = .push
            button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            button.tag = banner.actions.firstIndex(of: action) ?? 0
            button.isEnabled = banner.isEnabled
            buttons.addArrangedSubview(button)
        }
        setAccessibilityLabel(banner.message)
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    /// The message, and under it any note about what the last action did.
    private static func text(for banner: LeoEditorBanner) -> NSAttributedString {
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let text = NSMutableAttributedString(string: banner.message, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        if let note = banner.note {
            text.append(NSAttributedString(string: "\n\(note)", attributes: [.font: font, .foregroundColor: NSColor.systemRed]))
        }
        return text
    }

    /// A blocked save (⌘S while the file is in conflict or deleted): the
    /// banner is what blocks it, so it pulses once and VoiceOver says it.
    func flash() {
        guard let banner else { return }
        flashCount += 1
        let message = [banner.message, banner.note].compactMap { $0 }.joined(separator: " ")
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
        flashView.pulse()
    }

    private func build() {
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        isHidden = true

        icon.symbolConfiguration = .init(pointSize: NSFont.smallSystemFontSize, weight: .regular)
        icon.contentTintColor = .secondaryLabelColor
        icon.setContentHuggingPriority(.required, for: .horizontal)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .labelColor
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        buttons.orientation = .horizontal
        buttons.spacing = 6
        buttons.setContentHuggingPriority(.required, for: .horizontal)

        let stack = NSStackView(views: [icon, label, buttons])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        flashView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(flashView)
        NSLayoutConstraint.activate([
            flashView.leadingAnchor.constraint(equalTo: leadingAnchor),
            flashView.trailingAnchor.constraint(equalTo: trailingAnchor),
            flashView.topAnchor.constraint(equalTo: topAnchor),
            flashView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    /// Drawn rather than layer-backed so the dynamic colour follows the
    /// appearance. Only within its bounds: views don't clip to them (macOS
    /// 14+), so `dirtyRect` can reach past it -- filling that painted over
    /// the header above (B-045).
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
    }

    @objc private func performAction(_ sender: NSButton) {
        guard let actions = banner?.actions, actions.indices.contains(sender.tag) else { return }
        onAction(actions[sender.tag])
    }
}

/// The accent-coloured wash over the banner that fades out once; it never
/// takes a click, and with Reduce Motion it doesn't animate at all.
private final class LeoBannerFlashView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.opacity = 0
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func pulse() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let layer else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.3).cgColor
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.6
        layer.opacity = 0
        layer.add(fade, forKey: "flash")
    }
}
