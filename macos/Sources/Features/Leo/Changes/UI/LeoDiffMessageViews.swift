import AppKit
import LeoKit

/// 08c: what the diff shows while a file's diff hasn't arrived: a progress strip over skeleton
/// hunks. The strip says where the diff is coming from and how many files are in.
final class LeoDiffLoadingView: NSView {
    private let spinner = NSProgressIndicator()
    private let titleLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()
    private let skeleton = LeoDiffSkeletonView()

    /// "Fetching the diff from Dionysus over ssh…" (or "Reading the diff…" on this Mac).
    var titleText: String { titleLabel.stringValue }
    /// "2 of 6 files"; empty without a count.
    var countText: String { countLabel.stringValue }
    /// The bar's fraction, 0...1.
    var fraction: Double { bar.doubleValue / max(bar.maxValue, 1) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.startAnimation(nil)
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        countLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        countLabel.textColor = .secondaryLabelColor
        bar.style = .bar
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 1
        bar.controlSize = .small
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.widthAnchor.constraint(equalToConstant: 160).isActive = true
        let strip = NSStackView(views: [spinner, titleLabel, NSView(), bar, countLabel])
        strip.orientation = .horizontal
        strip.alignment = .centerY
        strip.spacing = 8
        strip.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        strip.translatesAutoresizingMaskIntoConstraints = false
        skeleton.translatesAutoresizingMaskIntoConstraints = false
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(strip)
        addSubview(separator)
        addSubview(skeleton)
        NSLayoutConstraint.activate([
            strip.topAnchor.constraint(equalTo: topAnchor),
            strip.leadingAnchor.constraint(equalTo: leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: trailingAnchor),
            strip.heightAnchor.constraint(equalToConstant: 38),
            separator.topAnchor.constraint(equalTo: strip.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            skeleton.topAnchor.constraint(equalTo: separator.bottomAnchor),
            skeleton.leadingAnchor.constraint(equalTo: leadingAnchor),
            skeleton.trailingAnchor.constraint(equalTo: trailingAnchor),
            skeleton.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
    }

    required init?(coder: NSCoder) { nil }

    func show(machine: String?, progress: LeoChangesLoadProgress?) {
        titleLabel.stringValue = machine.map { "Fetching the diff from \($0) over ssh\u{2026}" } ?? "Reading the diff\u{2026}"
        countLabel.stringValue = progress.map { "\($0.done) of \($0.total) files" } ?? ""
        bar.isHidden = progress == nil
        if let progress, progress.total > 0 { bar.doubleValue = Double(progress.done) / Double(progress.total) }
        setAccessibilityLabel([titleLabel.stringValue, countLabel.stringValue].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// Grey bars where the two sides' lines will be: a line-number lane and a code bar per row.
final class LeoDiffSkeletonView: NSView {
    private static let rowHeight: CGFloat = 20
    /// Bar widths, as a share of the side's width; cycled down the page so it reads as code.
    private static let shares: [CGFloat] = [0.55, 0.78, 0.42, 0.3, 0.64, 0.7, 0.36, 0.52, 0.2, 0.74, 0.46, 0.6]
    private static let indents: [CGFloat] = [0, 0.08, 0.04, 0, 0, 0.08, 0.04, 0.12, 0, 0.04, 0.08, 0]

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        let half = bounds.width / 2
        for side in 0..<2 {
            let originX = CGFloat(side) * half
            var row = 0
            var y: CGFloat = 12
            while y < bounds.height {
                let lane = NSRect(x: originX + 12, y: y + 5, width: 18, height: 8)
                NSBezierPath(roundedRect: lane, xRadius: 4, yRadius: 4).fill()
                let shift = (row + side * 3) % Self.shares.count
                let width = max(24, (half - 76) * Self.shares[shift])
                let code = NSRect(x: originX + 44 + (half - 76) * Self.indents[shift], y: y + 5, width: width, height: 8)
                NSBezierPath(roundedRect: code, xRadius: 4, yRadius: 4).fill()
                y += Self.rowHeight
                row += 1
            }
        }
        NSColor.separatorColor.setFill()
        NSRect(x: half, y: 0, width: 1, height: bounds.height).fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// The buttons under a file's one-line message: Open, and Load anyway for a large diff.
final class LeoDiffMessageActionsView: NSStackView {
    let openButton = NSButton(title: "Open", target: nil, action: nil)
    let loadAnywayButton = NSButton(title: "Load anyway", target: nil, action: nil)
    var onOpen: () -> Void = {}
    var onLoadAnyway: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        orientation = .horizontal
        spacing = 8
        for button in [loadAnywayButton, openButton] {
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.target = self
            addArrangedSubview(button)
        }
        openButton.image = NSImage(systemSymbolName: "arrow.up.forward.square", accessibilityDescription: nil)
        openButton.imagePosition = .imageLeading
        openButton.action = #selector(open)
        loadAnywayButton.action = #selector(loadAnyway)
        isHidden = true
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The actions a note offers; the view hides with none.
    func show(_ actions: [LeoFileNote.Action]) {
        openButton.isHidden = !actions.contains(.open)
        loadAnywayButton.isHidden = !actions.contains(.loadAnyway)
        isHidden = actions.isEmpty
    }

    @objc private func open() { onOpen() }
    @objc private func loadAnyway() { onLoadAnyway() }
}

/// 08b: the strip over the Changes tab while the machine can't be reached.
final class LeoChangesOfflineBannerView: NSView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    let retryButton = NSButton(title: "Retry Now", target: nil, action: nil)
    var onRetry: () -> Void = {}

    /// The banner's words: the bold title, then the detail.
    var text: String { label.stringValue }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        icon.image = NSImage(systemSymbolName: "wifi.slash", accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        retryButton.bezelStyle = .rounded
        retryButton.controlSize = .small
        retryButton.target = self
        retryButton.action = #selector(retry)
        let row = NSStackView(views: [icon, label, NSView(), retryButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(equalToConstant: 40),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ banner: (title: String, detail: String)?) {
        isHidden = banner == nil
        guard let banner else { return }
        let text = NSMutableAttributedString(
            string: banner.title + " ", attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold), .foregroundColor: NSColor.labelColor])
        text.append(NSAttributedString(
            string: banner.detail, attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.secondaryLabelColor]))
        label.attributedStringValue = text
        setAccessibilityLabel("\(banner.title) \(banner.detail)")
    }

    @objc private func retry() { onRetry() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
    }
}
