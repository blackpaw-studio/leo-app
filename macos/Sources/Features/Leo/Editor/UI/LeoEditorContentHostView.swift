import AppKit

/// The pane's content row (B-278): one view at a time -- the text view,
/// rendered Markdown, an image, a movie, a Quick Look preview, a loading
/// bar or Can't Preview -- swapped as the tab's `LeoEditorPaneContent`
/// changes. The text view and the rendered view live as long as the tab
/// (undo, scroll and selection survive a Raw/Rendered switch); the others
/// are made per file and let go of it (a movie's item, Quick Look) as they
/// leave, so its folder can be deleted right after.
final class LeoEditorContentHostView: NSView {
    /// Markdown longer than this (UTF-16 units) renders off the main actor.
    static let defaultSyncRenderLimit = 200_000

    /// Renders Markdown off the main actor (tests gate it).
    typealias Render = @Sendable (String) async -> LeoRenderedMarkdown

    static let render: Render = { source in LeoRenderedMarkdown(LeoMarkdownRenderer().render(source)) }

    let textScrollView: NSScrollView
    let textView: LeoEditorTextView
    /// The gutter beside the text view (line numbers, change bars); nil for
    /// a host that shows plain text without one.
    let gutter: LeoEditorGutterView?
    /// The find and replace bar over the text; nil where the system find bar
    /// stays (the rendered Markdown view and the chat file viewer).
    let findBar: LeoFindBar?
    /// What stands for the text in the row: the scroll view, or the gutter
    /// and scroll view side by side.
    private let textRow: NSView
    let renderedScrollView: NSScrollView
    let renderedTextView: LeoRenderedTextView
    private(set) var content = LeoEditorPaneContent.text
    private var current: NSView
    private var renderGeneration = 0
    private let renderOffMain: Render
    private let syncRenderLimit: Int
    /// Off-main renders thrown away because a newer one superseded them.
    private(set) var discardedRenders = 0
    /// Can't Preview's buttons.
    var onUnavailableAction: (LeoUnavailablePreviewView.Action) -> Void = { _ in }
    /// The image's zoom changed.
    var onZoomChange: () -> Void = {}

    init(
        textScrollView: NSScrollView, textView: LeoEditorTextView, showsGutter: Bool = true,
        render: @escaping Render = LeoEditorContentHostView.render, syncRenderLimit: Int = LeoEditorContentHostView.defaultSyncRenderLimit
    ) {
        self.textScrollView = textScrollView
        self.textView = textView
        renderOffMain = render
        self.syncRenderLimit = syncRenderLimit
        (renderedScrollView, renderedTextView) = LeoRenderedTextView.make()
        let gutter = showsGutter ? LeoEditorGutterView(scrollView: textScrollView, textView: textView) : nil
        self.gutter = gutter
        let findBar = showsGutter ? LeoFindBar(textView: textView) : nil
        self.findBar = findBar
        textRow = gutter.flatMap { gutter in findBar.map { Self.stack($0, over: Self.sideBySide(gutter, textScrollView)) } } ?? textScrollView
        if let findBar {
            textView.findInterface = findBar
            textView.usesFindBar = false
        }
        current = textRow
        super.init(frame: .zero)
        embed(textRow)
    }

    /// The find bar above `body`; hidden, it takes no room.
    private static func stack(_ findBar: LeoFindBar, over body: NSView) -> NSView {
        let stack = NSStackView(views: [findBar, body])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .width
        body.setContentHuggingPriority(.init(1), for: .vertical)
        return stack
    }

    /// The gutter on the leading edge of the text, sharing its top and bottom.
    private static func sideBySide(_ gutter: LeoEditorGutterView, _ scrollView: NSScrollView) -> NSView {
        let row = NSView()
        for view in [gutter, scrollView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(view)
        }
        NSLayoutConstraint.activate([
            gutter.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            gutter.topAnchor.constraint(equalTo: row.topAnchor),
            gutter.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: gutter.trailingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: row.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: row.bottomAnchor),
        ])
        return row
    }

    required init?(coder: NSCoder) { nil }

    /// The image on show, for zooming.
    var imagePreview: LeoImagePreviewView? { current as? LeoImagePreviewView }

    /// What focusing the pane focuses.
    var focusTarget: NSView {
        switch current {
        case textRow: textView
        case renderedScrollView: renderedTextView
        case let movie as LeoMoviePreviewView: movie.focusTarget
        default: current
        }
    }

    /// Shows `content`. `source` is the buffer (Markdown or SVG to draw);
    /// `rerender` redraws it even when the content is unchanged (it was
    /// edited, or reloaded). `name` labels it; `revealTitle` names Can't
    /// Preview's button.
    func show(_ content: LeoEditorPaneContent, source: () -> String, name: String, revealTitle: String, rerender: Bool = false) {
        guard content != self.content || (rerender && Self.drawsSource(content)) else { return }
        if case .loading(let fraction) = content, let loading = current as? LeoLoadingPreviewView {
            self.content = content
            loading.update(fraction: fraction)
            return
        }
        self.content = content
        swap(to: makeView(for: content, source: source, name: name, revealTitle: revealTitle))
    }

    /// Shows nothing, letting go of any previewed file now: the document
    /// is gone, and its preview folder may be deleted at any moment.
    func clear() {
        guard content != .empty else { return }
        content = .empty
        swap(to: NSView())
    }

    private static func drawsSource(_ content: LeoEditorPaneContent) -> Bool {
        content == .markdown || content == .svg
    }

    private func makeView(for content: LeoEditorPaneContent, source: () -> String, name: String, revealTitle: String) -> NSView {
        switch content {
        case .text:
            return textRow
        case .markdown:
            render(source())
            return renderedScrollView
        case .svg:
            guard let image = LeoImageDecode.image(svg: source()) else {
                return unavailable(LeoUnavailablePreviewView.title(typeName: "SVG"), "This SVG couldn’t be drawn. Show Raw (⌥⌘U) to see its source.", revealTitle)
            }
            return imageView(image, name: name)
        case .loading(let fraction):
            return LeoLoadingPreviewView(fraction: fraction)
        case .image(let url):
            guard let image = LeoImageDecode.image(contentsOf: url) else {
                return unavailable(LeoUnavailablePreviewView.title(typeName: "This Image"), "The image couldn’t be decoded.", revealTitle)
            }
            return imageView(image, name: name)
        case .movie(let url):
            return LeoMoviePreviewView(url: url, name: name)
        case .quickLook(let url):
            return LeoQuickLookPreviewView(url: url, name: name)
        case let .unavailable(typeName, message, canRetry):
            // A fetch failure Try Again can't get past needs a fresh connection.
            return unavailable(LeoUnavailablePreviewView.title(typeName: typeName), message, revealTitle, canRetry: canRetry, suggestsReopen: !canRetry)
        case .empty:
            return NSView()
        }
    }

    private func imageView(_ image: NSImage, name: String) -> LeoImagePreviewView {
        let view = LeoImagePreviewView(image: image, name: name)
        view.onZoomChange = { [weak self] in self?.onZoomChange() }
        return view
    }

    private func unavailable(_ title: String, _ message: String?, _ revealTitle: String, canRetry: Bool = false, suggestsReopen: Bool = false) -> NSView {
        let view = LeoUnavailablePreviewView(title: title, message: message, revealTitle: revealTitle, canRetry: canRetry, suggestsReopen: suggestsReopen)
        view.onAction = { [weak self] action in self?.onUnavailableAction(action) }
        return view
    }

    /// Lets go of the old view's file before anything deletes it, and keeps
    /// focus in the row if it was there.
    private func swap(to next: NSView) {
        guard next !== current else { return }
        let hadFocus = (window?.firstResponder as? NSView)?.isDescendant(of: current) == true
        (current as? LeoQuickLookPreviewView)?.close()
        (current as? LeoMoviePreviewView)?.stop()
        current.removeFromSuperview()
        current = next
        embed(next)
        if hadFocus { window?.makeFirstResponder(focusTarget) }
    }

    /// The row fills whatever the pane gives it: a view's own size (a
    /// movie's frame size) never pushes the split's panes around.
    private func embed(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        for orientation in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            view.setContentCompressionResistancePriority(.init(1), for: orientation)
            view.setContentHuggingPriority(.init(1), for: orientation)
        }
        addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    /// Small Markdown renders at once; big Markdown off the main actor,
    /// a newer render superseding it.
    private func render(_ source: String) {
        renderGeneration += 1
        let generation = renderGeneration
        let renderer = LeoMarkdownRenderer()
        guard source.utf16.count > syncRenderLimit else { return renderedTextView.show(renderer.render(source)) }
        renderedTextView.show(NSAttributedString(string: "Rendering…", attributes: [
            .font: renderer.bodyFont, .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        let render = renderOffMain
        Task.detached(priority: .userInitiated) { [weak self] in
            let rendered = await render(source)
            await self?.land(rendered, generation: generation)
        }
    }

    private func land(_ rendered: LeoRenderedMarkdown, generation: Int) {
        guard generation == renderGeneration else {
            discardedRenders += 1
            return
        }
        renderedTextView.show(rendered.value)
    }
}

/// A finished render, handed back to the main actor (never mutated).
struct LeoRenderedMarkdown: @unchecked Sendable {
    let value: NSAttributedString

    init(_ value: NSAttributedString) { self.value = value }
}
