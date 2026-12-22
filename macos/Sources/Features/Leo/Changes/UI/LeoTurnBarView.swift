import AppKit
import LeoKit

/// What the turn bar shows for the turn under review.
struct LeoTurnBarState: Equatable {
    static let sharedWorkspaceText = "Shared workspace: other agents were active during this turn"

    var seq: Int
    var title: String
    var isUndone = false
    var canUndo = false
    var showsRedo = false
    var canRedo = false
    var isShared = false

    /// Nil outside the turn scope, which has no bar.
    @MainActor static func of(_ model: LeoChangesModel) -> LeoTurnBarState? {
        guard let seq = model.shownTurn?.seq else { return nil }
        guard let turn = model.turnList?.turn(seq: seq) else { return LeoTurnBarState(seq: seq, title: "Turn \(seq)") }
        return LeoTurnBarState(
            seq: seq, title: LeoScopeMenuModel.turnTitle(turn), isUndone: turn.undone,
            canUndo: model.turnUndo.canUndo(seq), showsRedo: turn.redoable, canRedo: model.turnUndo.canRedo(seq),
            isShared: turn.shared)
    }
}

/// The bar over a turn's diff: its prompt, Undo Turn (or "Undone" and Redo), and the shared-workspace
/// warning under them.
final class LeoTurnBarView: NSView {
    var onUndo: (Int) -> Void = { _ in }
    var onRedo: (Int) -> Void = { _ in }

    let titleLabel = NSTextField(labelWithString: "")
    let undoneLabel = NSTextField(labelWithString: "Undone")
    let undoButton = NSButton(title: "Undo Turn", target: nil, action: nil)
    let redoButton = NSButton(title: "Redo", target: nil, action: nil)
    let bannerLabel = NSTextField(wrappingLabelWithString: LeoTurnBarState.sharedWorkspaceText)
    private let banner = NSStackView()
    private var seq: Int?

    override init(frame: NSRect) {
        super.init(frame: frame)
        build()
    }

    required init?(coder: NSCoder) { nil }

    func apply(_ state: LeoTurnBarState) {
        seq = state.seq
        titleLabel.stringValue = state.title
        titleLabel.toolTip = state.title
        undoneLabel.isHidden = !state.isUndone
        undoButton.isHidden = state.isUndone
        undoButton.isEnabled = state.canUndo
        redoButton.isHidden = !state.showsRedo
        redoButton.isEnabled = state.canRedo
        banner.isHidden = !state.isShared
    }

    private func build() {
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        undoneLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        undoneLabel.textColor = .secondaryLabelColor
        for (button, label, action) in [
            (undoButton, "Undo Turn", #selector(undo)), (redoButton, "Redo Turn", #selector(redo)),
        ] {
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            button.target = self
            button.action = action
            button.setAccessibilityLabel(label)
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [titleLabel, spacer, undoneLabel, undoButton, redoButton])
        row.spacing = 8

        let icon = NSImageView(image: NSImage(systemSymbolName: "person.2.fill", accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = .systemOrange
        bannerLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        bannerLabel.textColor = .secondaryLabelColor
        bannerLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        banner.setViews([icon, bannerLabel], in: .leading)
        banner.spacing = 6

        let column = NSStackView(views: [row, banner])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        column.translatesAutoresizingMaskIntoConstraints = false
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        addSubview(separator)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            column.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -6),
            row.widthAnchor.constraint(equalTo: column.widthAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @objc private func undo() {
        if let seq { onUndo(seq) }
    }

    @objc private func redo() {
        if let seq { onRedo(seq) }
    }
}
