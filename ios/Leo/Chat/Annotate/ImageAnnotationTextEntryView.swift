import LeoKit
import UIKit

/// The text mark being typed, sitting over the image where the finished mark
/// will be drawn and at the same size. The system supplies the caret,
/// dictation and input methods.
final class ImageAnnotationTextEntryView: UITextView, UITextViewDelegate {
    private static let haloRadius: CGFloat = 1.5

    var onType: (String) -> Void = { _ in }

    init() {
        super.init(frame: .zero, textContainer: nil)
        delegate = self
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        isScrollEnabled = false
        // The finished mark's outline can't be drawn around live text, so a
        // halo of the same color keeps it readable meanwhile.
        layer.shadowOffset = .zero
        layer.shadowRadius = Self.haloRadius
        layer.shadowOpacity = 1
        clipsToBounds = false
        accessibilityLabel = String(localized: "Text mark")
        accessibilityIdentifier = "chat.annotate.text"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Shows `entry` over an image at `viewport`.
    func show(_ entry: ImageAnnotationEditing.TextEntry, viewport: ImageAnnotationViewport) {
        let size = viewport.pixelSize
        guard size.width > 0, viewport.imageRect.width > 0 else { return }
        // Text composed by an input method is newer than the state's copy.
        if markedTextRange == nil, text != entry.text { text = entry.text }
        let color = UIColor(cgColor: entry.color.cgColor)
        if textColor != color { textColor = color }
        layer.shadowColor = entry.color.outlineColor

        let scale = viewport.imageRect.width / size.width
        let fontSize = ImageAnnotationRenderer.fontSize(for: size)
        let font = UIFont.systemFont(ofSize: fontSize * scale, weight: .bold)
        if self.font != font { self.font = font }

        // The renderer shifts text near an edge inward; so does this view.
        let mark = ImageMark(color: entry.color, shape: .text(entry.text.isEmpty ? " " : entry.text, at: entry.origin))
        let outlined = ImageAnnotationRenderer.bounds(of: mark, pixelSize: size)
        let outline = fontSize * Self.outlineShare
        let origin = viewport.view(CGPoint(x: outlined.minX + outline / size.width, y: outlined.minY + outline / size.height))
        let width = ImageAnnotationRenderer.textWrapWidth(for: size) * scale
        let height = sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        frame = CGRect(origin: origin, size: CGSize(width: width, height: height))
    }

    /// `ImageAnnotationRenderer.bounds` adds this share of the font size on
    /// every side of a text mark.
    private static let outlineShare: CGFloat = 0.1

    /// Keeps what an input method is still composing as ordinary text.
    func finishComposing() {
        guard markedTextRange != nil else { return }
        unmarkText()
        onType(text)
    }

    func textViewDidChange(_ textView: UITextView) { onType(text) }
}
