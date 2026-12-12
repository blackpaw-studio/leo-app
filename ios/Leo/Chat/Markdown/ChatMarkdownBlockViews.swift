import LeoKit
import UIKit

/// Builds UIKit views for the Markdown block model: one vertical stack per
/// container, one selectable non-scrolling text view per text block. Every
/// color is a dynamic `UIColor` (no layer `CGColor`), so appearance changes
/// need no rebuild.
enum ChatMarkdownBlockViews {
    static let blockSpacing: CGFloat = 12
    static let bubbleBlockSpacing: CGFloat = 8
    static let maxColumnWidth: CGFloat = 280
    /// Block nesting (lists, quotes) rendered recursively; mirrors the parser's cap.
    static let maxNesting = 32
    private static let minColumnWidth: CGFloat = 44
    private static let cellInsets = UIEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
    /// U+FE0E keeps the small square a text glyph; iOS draws it as a black emoji tile otherwise.
    private static let bullets = ["•", "◦", "▪\u{FE0E}"]

    /// Where a block sits: list depth picks the bullet, quotes dim their text.
    private struct Context {
        let traits: UITraitCollection
        var appearance: ChatMarkdownAppearance = .standard
        /// Set in chat bubbles: code blocks get a "Copy Code" menu that calls it.
        var copyCode: ((String) -> Void)?
        var spacing: CGFloat { appearance.scale == .bubble ? ChatMarkdownBlockViews.bubbleBlockSpacing : ChatMarkdownBlockViews.blockSpacing }
        var depth = 0
        var nesting = 0
        var isQuoted = false
        var textStyle: ChatMarkdownText.Style { isQuoted ? .quote : .body }
    }

    @MainActor static func view(
        for block: LeoMarkdownBlock, traits: UITraitCollection, appearance: ChatMarkdownAppearance = .standard,
        copyCode: ((String) -> Void)? = nil
    ) -> UIView {
        view(for: block, context: Context(traits: traits, appearance: appearance, copyCode: copyCode))
    }

    /// The rendered document, or, past the rendering budget
    /// (`LeoMarkdownDocument.budget`), its raw text under a short note.
    @MainActor static func renderedView(
        for document: LeoMarkdownDocument, source: String, traits: UITraitCollection, appearance: ChatMarkdownAppearance = .standard,
        copyCode: ((String) -> Void)? = nil
    ) -> UIView {
        guard document.exceedsBudget else {
            return stack(for: document.blocks, traits: traits, appearance: appearance, copyCode: copyCode)
        }
        return fallbackView(source: source, traits: traits)
    }

    @MainActor private static func fallbackView(source: String, traits: UITraitCollection) -> UIView {
        let note = UILabel()
        note.font = .preferredFont(forTextStyle: .footnote, compatibleWith: traits)
        note.textColor = .secondaryLabel
        note.numberOfLines = 0
        note.text = String(localized: "Too large to format — showing raw text")
        let raw = textView(NSAttributedString(string: source, attributes: [
            .font: ChatMarkdownText.monospacedFont(traits: traits),
            .foregroundColor: UIColor.label,
        ]))
        raw.accessibilityIdentifier = "markdown.fallback"
        let column = UIStackView(arrangedSubviews: [note, raw])
        column.axis = .vertical
        column.spacing = blockSpacing
        return column
    }

    @MainActor static func stack(
        for blocks: [LeoMarkdownBlock], traits: UITraitCollection, appearance: ChatMarkdownAppearance = .standard,
        copyCode: ((String) -> Void)? = nil
    ) -> UIStackView {
        let context = Context(traits: traits, appearance: appearance, copyCode: copyCode)
        return stack(blocks, context: context, spacing: context.spacing)
    }

    // MARK: Dispatch

    @MainActor private static func stack(_ blocks: [LeoMarkdownBlock], context: Context, spacing: CGFloat) -> UIStackView {
        let column = UIStackView(arrangedSubviews: blocks.map { view(for: $0, context: context) })
        column.axis = .vertical
        column.spacing = spacing
        return column
    }

    @MainActor private static func view(for block: LeoMarkdownBlock, context: Context) -> UIView {
        // The parser already caps nesting; this bounds the recursion for any other caller.
        if context.nesting > maxNesting { return UIView() }
        switch block {
        case .heading(let level, let runs):
            return textView(ChatMarkdownText.attributed(runs, style: .heading(level), traits: context.traits, appearance: context.appearance), appearance: context.appearance)
        case .paragraph(let runs):
            return textView(ChatMarkdownText.attributed(runs, style: context.textStyle, traits: context.traits, appearance: context.appearance), appearance: context.appearance)
        case .list(let list):
            return listView(list, context: context)
        case .code(_, let text):
            return codeView(text, context: context)
        case .quote(let blocks):
            return quoteView(blocks, context: context)
        case .rule:
            return ruleView(context: context)
        case .table(let table):
            return tableView(table, context: context)
        }
    }

    // MARK: Text

    @MainActor private static func textView(
        _ text: NSAttributedString, insets: UIEdgeInsets = .zero, appearance: ChatMarkdownAppearance = .standard
    ) -> UITextView {
        let view = UITextView()
        if appearance.isOnAccent {
            view.linkTextAttributes = [.foregroundColor: UIColor.white, .underlineStyle: NSUnderlineStyle.single.rawValue]
        }
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.dataDetectorTypes = []
        view.backgroundColor = .clear
        view.textContainerInset = insets
        view.textContainer.lineFragmentPadding = 0
        view.attributedText = text
        return view
    }

    // MARK: Lists and quotes

    @MainActor private static func listView(_ list: LeoMarkdownList, context: Context) -> UIView {
        var inner = context
        inner.depth += 1
        inner.nesting += 1
        let rows = list.items.enumerated().map { index, item -> UIView in
            let body = stack(item, context: inner, spacing: 6)
            // A task item's checkbox glyph is its marker; no bullet beside it.
            if LeoChatMarkdown.isTaskItem(item) {
                let row = UIStackView(arrangedSubviews: [body])
                row.isLayoutMarginsRelativeArrangement = true
                row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 0)
                return row
            }
            let marker = UILabel()
            marker.font = .preferredFont(forTextStyle: .body, compatibleWith: context.traits)
            marker.textColor = context.appearance.isOnAccent ? .white : (context.isQuoted ? .secondaryLabel : .label)
            marker.text = list.isOrdered ? "\(list.start + index)." : bullets[context.depth % bullets.count]
            marker.textAlignment = .right
            marker.setContentHuggingPriority(.required, for: .horizontal)
            marker.setContentCompressionResistancePriority(.required, for: .horizontal)
            marker.widthAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
            let row = UIStackView(arrangedSubviews: [marker, body])
            row.axis = .horizontal
            row.alignment = .top
            row.spacing = 8
            return row
        }
        let column = UIStackView(arrangedSubviews: rows)
        column.axis = .vertical
        column.spacing = 6
        return column
    }

    @MainActor private static func quoteView(_ blocks: [LeoMarkdownBlock], context: Context) -> UIView {
        var inner = context
        inner.isQuoted = true
        inner.nesting += 1
        let bar = UIView()
        bar.backgroundColor = context.appearance.isOnAccent ? ChatMarkdownAppearance.dimWhite : .tertiaryLabel
        bar.widthAnchor.constraint(equalToConstant: 3).isActive = true
        let row = UIStackView(arrangedSubviews: [bar, stack(blocks, context: inner, spacing: 8)])
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .fill
        return row
    }

    @MainActor private static func ruleView(context: Context) -> UIView {
        let rule = UIView()
        rule.backgroundColor = context.appearance.isOnAccent ? ChatMarkdownAppearance.hairlineWhite : .separator
        rule.heightAnchor.constraint(equalToConstant: hairline(context.traits)).isActive = true
        return rule
    }

    private static func hairline(_ traits: UITraitCollection) -> CGFloat {
        1 / max(traits.displayScale, 1)
    }

    // MARK: Code

    /// A horizontally scrolling, unwrapped monospaced block.
    @MainActor private static func codeView(_ code: String, context: Context) -> UIView {
        let text = NSAttributedString(string: code, attributes: [
            .font: ChatMarkdownText.monospacedFont(traits: context.traits),
            .foregroundColor: context.appearance.isOnAccent ? UIColor.white : UIColor.label,
        ])
        let content = textView(text)
        content.textContainer.lineBreakMode = .byClipping
        content.textContainer.widthTracksTextView = false
        let width = naturalWidth(of: text)
        content.widthAnchor.constraint(equalToConstant: width).isActive = true

        let scroll = ChatCodeScrollView(code: code, copyCode: context.copyCode)
        scroll.accessibilityIdentifier = "markdown.code"
        scroll.backgroundColor = context.appearance.codeFill
        scroll.layer.cornerRadius = 8
        scroll.clipsToBounds = true
        scroll.alwaysBounceHorizontal = false
        pin(content, in: scroll, insets: UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12))
        constrainToNaturalWidth(scroll, in: context)
        return scroll
    }

    private static func naturalWidth(of text: NSAttributedString) -> CGFloat {
        let bounds = text.boundingRect(
            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        return ceil(bounds.width) + 1
    }

    /// In a bubble, a scroll view asks for its content's width, but only just
    /// (priority 749): the bubble's width cap wins, and then it scrolls. In
    /// the document viewer the column already fixes its width.
    private static func constrainToNaturalWidth(_ scroll: UIScrollView, in context: Context) {
        guard context.appearance.scale == .bubble else { return }
        let natural = scroll.widthAnchor.constraint(equalTo: scroll.contentLayoutGuide.widthAnchor)
        natural.priority = UILayoutPriority(749)
        natural.isActive = true
    }

    /// Pins `content` to the scroll view's content guide and sizes the frame to its height.
    @MainActor private static func pin(_ content: UIView, in scroll: UIScrollView, insets: UIEdgeInsets) {
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)
        let guide = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: guide.topAnchor, constant: insets.top),
            content.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -insets.bottom),
            content.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: insets.left),
            content.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -insets.right),
            scroll.frameLayoutGuide.heightAnchor.constraint(equalTo: guide.heightAnchor),
        ])
    }

    // MARK: Tables

    /// Cells wrap inside columns capped at `maxColumnWidth`; the grid scrolls
    /// horizontally when wider than the screen. Hairline gaps over a separator
    /// background draw the borders.
    @MainActor private static func tableView(_ table: LeoMarkdownTable, context: Context) -> UIView {
        let traits = context.traits
        let appearance = context.appearance
        let columns = table.alignments.count
        let styled = ([(table.header, true)] + table.rows.map { ($0, false) }).map { row, isHeader in
            row.map { ChatMarkdownText.attributed($0, style: isHeader ? .tableHeader : .body, traits: traits, appearance: appearance) }
        }
        let widths = (0..<columns).map { column in
            let widest = styled.map { naturalWidth(of: $0[column]) }.max() ?? 0
            return min(maxColumnWidth, max(minColumnWidth, widest + cellInsets.left + cellInsets.right))
        }
        let gap = hairline(traits)
        let rows = styled.enumerated().map { rowIndex, cells -> UIView in
            let views = cells.enumerated().map { column, text in
                cell(text, width: widths[column], alignment: table.alignments[column], isHeader: rowIndex == 0, appearance: appearance)
            }
            let row = UIStackView(arrangedSubviews: views)
            row.axis = .horizontal
            row.spacing = gap
            row.alignment = .fill
            return row
        }
        let grid = UIStackView(arrangedSubviews: rows)
        grid.axis = .vertical
        grid.spacing = gap
        let frame = UIView()
        frame.backgroundColor = appearance.isOnAccent ? ChatMarkdownAppearance.hairlineWhite : .separator
        grid.translatesAutoresizingMaskIntoConstraints = false
        frame.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: frame.topAnchor, constant: gap),
            grid.bottomAnchor.constraint(equalTo: frame.bottomAnchor, constant: -gap),
            grid.leadingAnchor.constraint(equalTo: frame.leadingAnchor, constant: gap),
            grid.trailingAnchor.constraint(equalTo: frame.trailingAnchor, constant: -gap),
        ])
        let scroll = UIScrollView()
        scroll.accessibilityIdentifier = "markdown.table"
        scroll.alwaysBounceHorizontal = false
        pin(frame, in: scroll, insets: .zero)
        constrainToNaturalWidth(scroll, in: context)
        return scroll
    }

    @MainActor private static func cell(
        _ text: NSAttributedString, width: CGFloat, alignment: LeoMarkdownTable.Alignment, isHeader: Bool, appearance: ChatMarkdownAppearance
    ) -> UIView {
        let content = textView(text, insets: cellInsets, appearance: appearance)
        content.textAlignment = switch alignment {
        case .leading: .natural
        case .center: .center
        case .trailing: .right
        }
        let container = UIView()
        container.backgroundColor = cellBackground(isHeader: isHeader, appearance: appearance)
        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: width),
            content.topAnchor.constraint(equalTo: container.topAnchor),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        return container
    }

    /// On the accent bubble, body cells show the fill through; headers tint translucent white.
    private static func cellBackground(isHeader: Bool, appearance: ChatMarkdownAppearance) -> UIColor {
        if appearance.isOnAccent { return isHeader ? appearance.tableHeaderFill : .clear }
        return isHeader ? appearance.tableHeaderFill : .systemBackground
    }
}

/// A code block's horizontal scroller. In a chat bubble a long press offers
/// "Copy Code", which copies exactly the block's text.
final class ChatCodeScrollView: UIScrollView, UIContextMenuInteractionDelegate {
    let code: String
    private let copyCode: ((String) -> Void)?

    init(code: String, copyCode: ((String) -> Void)?) {
        self.code = code
        self.copyCode = copyCode
        super.init(frame: .zero)
        if copyCode != nil { addInteraction(UIContextMenuInteraction(delegate: self)) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in self?.copyMenu() }
    }

    /// The long-press menu: one "Copy Code" action.
    func copyMenu() -> UIMenu {
        UIMenu(children: [
            UIAction(title: String(localized: "Copy Code"), image: UIImage(systemName: "doc.on.doc")) { [code, copyCode] _ in
                copyCode?(code)
            }
        ])
    }
}
