import LeoKit
import UIKit

/// A chat message's text: one `ChatBodyTextView` for plain messages (same
/// look, same cost as before block rendering), or a stack of Markdown block
/// views for headings, lists, code, quotes and tables. Parsed once per text
/// (`LeoChatTextCache`). Showing the same text for the same bubble side and
/// text size rebuilds nothing, so a cell reconfigured by an unrelated update
/// keeps its views (and any selection).
final class ChatMessageBodyView: UIView {
    /// What the built views depend on; an unchanged key means no rebuild.
    private struct Key: Equatable {
        let text: String
        let isMine: Bool
        let isSystem: Bool
        let sizeCategory: UIContentSizeCategory
    }

    private static let contents = LeoChatTextCache<LeoChatMarkdownContent>(countLimit: 500, totalCostLimit: 4_000_000) {
        LeoChatMarkdown.content($0)
    }

    private let inline = ChatBodyTextView()
    private var blocks: UIView?
    private var key: Key?

    /// Where "Copy Code" puts a code block's text.
    var copyCode: (String) -> Void = { UIPasteboard.general.string = $0 }

    /// The built block stack (nil while showing plain text), for tests.
    var blockStack: UIView? { blocks }
    var plainTextView: ChatBodyTextView? { inline.superview === self ? inline : nil }

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _) in view.rebuildForNewSize() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ text: String, isMine: Bool, isSystem: Bool) {
        let next = Key(text: text, isMine: isMine, isSystem: isSystem, sizeCategory: traitCollection.preferredContentSizeCategory)
        guard next != key else { return }
        build(next)
    }

    private func rebuildForNewSize() {
        guard let key, key.sizeCategory != traitCollection.preferredContentSizeCategory else { return }
        build(Key(text: key.text, isMine: key.isMine, isSystem: key.isSystem, sizeCategory: traitCollection.preferredContentSizeCategory))
    }

    private func build(_ next: Key) {
        key = next
        // System notes are one centred line of plain text, never blocks.
        let content = next.isSystem ? .inline(LeoChatText.attributed(next.text)) : Self.contents.value(next.text)
        switch content {
        case .inline(let attributed): showInline(attributed, key: next)
        case .blocks(let document): showBlocks(document, key: next)
        }
    }

    private func showInline(_ attributed: AttributedString, key: Key) {
        blocks?.removeFromSuperview()
        blocks = nil
        inline.show(
            attributed,
            font: .preferredFont(forTextStyle: key.isSystem ? .footnote : .body, compatibleWith: traitCollection),
            color: key.isSystem ? .secondaryLabel : (key.isMine ? .white : .label),
            alignment: key.isSystem ? .center : .natural,
            isMine: key.isMine)
        if inline.superview !== self { pin(inline) }
    }

    private func showBlocks(_ document: LeoMarkdownDocument, key: Key) {
        inline.removeFromSuperview()
        blocks?.removeFromSuperview()
        let stack = ChatMarkdownBlockViews.stack(
            for: document.blocks, traits: traitCollection, appearance: .bubble(isMine: key.isMine),
            copyCode: { [weak self] in self?.copyCode($0) })
        pin(stack)
        blocks = stack
    }

    private func pin(_ view: UIView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }
}
